import Foundation
import SwiftSignalKit

/// AstraGram: chats that leave the chat list entirely (no row, no search result, no notification) until Face ID
/// opens the list of them. Kept apart from `AstraGramSettings` so that the settings struct stays as it is.
///
/// Each account has its own list (a peer id means a different chat in another account). The calls without an
/// account act on the active one, which `SharedAccountContextImpl` sets through `setActiveAccount`. The lists are
/// mirrored into the app group's defaults so the notification service extension can hide pushes of hidden chats.
///
/// The second passcode adds a second list per account. Its chats are ordinary ones until the app is opened with the
/// second passcode: from then on, until the main passcode is entered, they count as hidden everywhere this type is
/// asked, and `isConcealed` tells that Face ID must not open them (or the chats hidden for good) either.
public enum AstraHiddenChats {
    /// The single list kept by 1.0.62, before the lists were per account.
    private static let legacyKey = "astragram.hiddenChats"
    private static let key = "astragram.hiddenChatsByAccount"
    /// The chats the second passcode hides.
    private static let secondKey = "astragram.secondPasscodeChatsByAccount"
    /// What was hidden through the Hidden Chats screen while the second passcode was in use.
    private static let secondAddedKey = "astragram.secondPasscodeAddedByAccount"
    /// Whether the app was last opened with the second passcode. Kept over launches: the app may start unlocked.
    private static let secondActiveKey = "astragram.secondPasscodeActive"

    /// Posted on the main thread, before anything is shown, when the app is opened with the other passcode than before.
    public static let passcodeChangedNotification = Notification.Name("AstraHiddenChatsPasscodeChanged")

    private static let isAppExtension = Bundle.main.bundlePath.hasSuffix(".appex")

    private struct State: Equatable {
        var activeAccount: Int64?
        var lists: [Int64: [Int64]]
        var second: [Int64: [Int64]] = [:]
        var added: [Int64: [Int64]] = [:]
        var isSecondActive = false

        /// What is hidden in this account right now.
        func hidden(_ account: Int64) -> [Int64] {
            let list = self.lists[account] ?? []
            guard self.isSecondActive, let second = self.second[account] else { return list }
            let known = Set(list)
            return list + second.filter { !known.contains($0) }
        }

        /// What is hidden so that not even Face ID may show it.
        func concealed(_ account: Int64) -> [Int64] {
            guard self.isSecondActive else { return [] }
            let added = Set(self.added[account] ?? [])
            return self.hidden(account).filter { !added.contains($0) }
        }

        /// What the Hidden Chats screen names.
        func listed(_ account: Int64) -> [Int64] {
            return (self.isSecondActive ? self.added[account] : self.lists[account]) ?? []
        }

        var hiddenByAccount: [Int64: [Int64]] {
            guard self.isSecondActive else { return self.lists }
            var result = self.lists
            for account in self.second.keys {
                result[account] = self.hidden(account)
            }
            return result
        }

        var active: [Int64] {
            return self.activeAccount.map { self.hidden($0) } ?? []
        }
    }

    private static let state = Atomic<State>(value: readStoredState())
    private static let membership = Atomic<Set<Int64>>(value: Set())
    private static let promise = ValuePromise<[Int64]>([], ignoreRepeated: true)
    private static let listedPromise = ValuePromise<[Int64]>([], ignoreRepeated: true)
    /// Per account, what is hidden now or would be with the second passcode.
    private static let anyPasscodePromise = ValuePromise<[Int64: [Int64]]>(state.with { union($0.lists, $0.second) }, ignoreRepeated: true)
    private static let listsPromise = ValuePromise<[Int64: [Int64]]>(state.with { $0.hiddenByAccount }, ignoreRepeated: true)

    /// The app group's defaults, shared with the app extensions. Resolved as in `AstraGramSettings`.
    private static let groupDefaults: UserDefaults? = {
        guard let bundleId = Bundle.main.bundleIdentifier else { return nil }
        var baseAppBundleId = bundleId
        if Bundle.main.bundlePath.hasSuffix(".appex"), let lastDotRange = bundleId.range(of: ".", options: [.backwards]) {
            baseAppBundleId = String(bundleId[..<lastDotRange.lowerBound])
        }
        return UserDefaults(suiteName: "group.\(baseAppBundleId)")
    }()

    private static func decode(_ value: Any?) -> [Int64: [Int64]] {
        guard let dictionary = value as? [String: [NSNumber]] else { return [:] }
        var result: [Int64: [Int64]] = [:]
        for (account, peerIds) in dictionary {
            guard let accountId = Int64(account), !peerIds.isEmpty else { continue }
            result[accountId] = peerIds.map { $0.int64Value }
        }
        return result
    }

    private static func encode(_ lists: [Int64: [Int64]]) -> [String: [NSNumber]] {
        var result: [String: [NSNumber]] = [:]
        for (account, peerIds) in lists where !peerIds.isEmpty {
            result["\(account)"] = peerIds.map { NSNumber(value: $0) }
        }
        return result
    }

    private static func union(_ lhs: [Int64: [Int64]], _ rhs: [Int64: [Int64]]) -> [Int64: [Int64]] {
        return lhs.merging(rhs, uniquingKeysWith: { first, second in
            let known = Set(first)
            return first + second.filter { !known.contains($0) }
        })
    }

    private static func readStoredState() -> State {
        // An extension's own defaults are another, empty container: it reads the mirror the app keeps in the group. Its
        // list is what is hidden now, the second passcode's chats included while that passcode is in use.
        if isAppExtension {
            return State(activeAccount: nil, lists: decode(groupDefaults?.object(forKey: key)), second: decode(groupDefaults?.object(forKey: secondKey)), isSecondActive: groupDefaults?.bool(forKey: secondActiveKey) ?? false)
        }
        let defaults = UserDefaults.standard
        let value = State(activeAccount: nil, lists: decode(defaults.object(forKey: key)), second: decode(defaults.object(forKey: secondKey)), added: decode(defaults.object(forKey: secondAddedKey)), isSecondActive: defaults.bool(forKey: secondActiveKey))
        // Builds before the mirror existed left the group copy empty: fill it once.
        if let groupDefaults = AstraHiddenChats.groupDefaults, decode(groupDefaults.object(forKey: AstraHiddenChats.key)) != value.hiddenByAccount {
            persistMirror(value, in: groupDefaults)
        }
        return value
    }

    private static func persistMirror(_ value: State, in groupDefaults: UserDefaults) {
        groupDefaults.set(encode(value.hiddenByAccount), forKey: AstraHiddenChats.key)
        groupDefaults.set(encode(value.second), forKey: AstraHiddenChats.secondKey)
        groupDefaults.set(value.isSecondActive, forKey: AstraHiddenChats.secondActiveKey)
    }

    private static func persist(_ value: State) {
        // Only the app writes: an extension knows the lists merged, and its passcode is asked for that one use.
        guard !isAppExtension else { return }
        let defaults = UserDefaults.standard
        defaults.set(encode(value.lists), forKey: AstraHiddenChats.key)
        defaults.set(encode(value.second), forKey: AstraHiddenChats.secondKey)
        defaults.set(encode(value.added), forKey: AstraHiddenChats.secondAddedKey)
        defaults.set(value.isSecondActive, forKey: AstraHiddenChats.secondActiveKey)
        if let groupDefaults = AstraHiddenChats.groupDefaults {
            persistMirror(value, in: groupDefaults)
        }
    }

    private static func publish(_ updated: State) {
        let active = updated.active
        let _ = membership.swap(Set(active))
        AstraHiddenChats.promise.set(active)
        AstraHiddenChats.listedPromise.set(updated.activeAccount.map { updated.listed($0) } ?? [])
        AstraHiddenChats.anyPasscodePromise.set(union(updated.lists, updated.second))
        AstraHiddenChats.listsPromise.set(updated.hiddenByAccount)
        // The postbox didn't change, but the list must update before the user returns to it.
        AstraMarks.changed()
    }

    /// Makes the calls without an account act on this account's list. The first account set adopts the list
    /// kept before the lists were per account.
    public static func setActiveAccount(_ accountPeerId: Int64?) {
        let legacy = (UserDefaults.standard.array(forKey: AstraHiddenChats.legacyKey) as? [NSNumber])?.map { $0.int64Value } ?? []
        var migrated = false
        var previous: State?
        let updated = state.modify { current -> State in
            previous = current
            var value = current
            value.activeAccount = accountPeerId
            if let accountPeerId, !legacy.isEmpty {
                var seen = Set<Int64>()
                value.lists[accountPeerId] = ((value.lists[accountPeerId] ?? []) + legacy).filter { seen.insert($0).inserted }
                migrated = true
            }
            return value
        }
        if migrated {
            persist(updated)
            UserDefaults.standard.removeObject(forKey: AstraHiddenChats.legacyKey)
        }
        guard previous != updated else { return }
        publish(updated)
    }

    /// The peer ids of the active account's hidden chats.
    public static var all: [Int64] {
        return state.with { $0.active }
    }

    /// The peer ids of this account's hidden chats.
    public static func all(accountPeerId: Int64) -> [Int64] {
        return state.with { $0.hidden(accountPeerId) }
    }

    /// The active account's hidden chats, again whenever they change or another account becomes active.
    public static var changes: Signal<[Int64], NoError> {
        return AstraHiddenChats.promise.get()
    }

    /// This account's hidden chats, again whenever they change.
    public static func changes(accountPeerId: Int64) -> Signal<[Int64], NoError> {
        return AstraHiddenChats.listsPromise.get()
        |> map { $0[accountPeerId] ?? [] }
        |> distinctUntilChanged
    }

    public static func isHidden(_ peerId: Int64) -> Bool {
        return membership.with { $0.contains(peerId) }
    }

    public static func isHidden(_ peerId: Int64, accountPeerId: Int64) -> Bool {
        return state.with { $0.hidden(accountPeerId).contains(peerId) }
    }

    /// For the widget and Siri: read fresh from the app group's defaults, since the app changes them meanwhile. They
    /// answer without any passcode, so the chats of the second one are left out whichever was entered last.
    public static func isHiddenInAppGroup(_ peerId: Int64, accountPeerId: Int64) -> Bool {
        guard let groupDefaults = AstraHiddenChats.groupDefaults else { return false }
        return [AstraHiddenChats.key, AstraHiddenChats.secondKey].contains(where: { key in
            return decode(groupDefaults.object(forKey: key))[accountPeerId]?.contains(peerId) ?? false
        })
    }

    /// For the notification service: whether a push of this chat may name neither the chat nor the text now.
    public static func hidesNotificationInAppGroup(_ peerId: Int64, accountPeerId: Int64) -> Bool {
        return namelessNotificationPeersInAppGroup(accountPeerId: accountPeerId).contains(peerId)
    }

    /// The chats `hidesNotificationInAppGroup` is true for.
    public static func namelessNotificationPeersInAppGroup(accountPeerId: Int64) -> [Int64] {
        let hidden = decode(AstraHiddenChats.groupDefaults?.object(forKey: AstraHiddenChats.key))
        return (hidden[accountPeerId] ?? []) + AstraGramSettings.current.lockedChats
    }

    /// For the notification service: whether a push of the supergroup `peerId` comes from one of these basic groups,
    /// upgraded while the app was closed (the app adds the new id to the lists, `migrate`). The upgrade itself may not
    /// be known on the phone yet; the supergroup keeps the name, which is then all there is to go by.
    public static func isUpgrade(of groups: [(title: String, migratedTo: Int64?)], peerId: Int64, title: String?) -> Bool {
        return groups.contains(where: { group in
            if let migratedTo = group.migratedTo {
                return migratedTo == peerId
            }
            return !group.title.isEmpty && group.title == title
        })
    }

    /// For Siri: whether a chat is hidden or locked, so that nothing of it may be read out without Face ID.
    public static func isProtectedInAppGroup(_ peerId: Int64, accountPeerId: Int64) -> Bool {
        return isHiddenInAppGroup(peerId, accountPeerId: accountPeerId) || AstraGramSettings.current.lockedChats.contains(peerId)
    }

    /// A basic group that became a supergroup has a new peer id: the new chat joins the old one in this account's lists,
    /// so an upgrade does not bring a hidden chat back. The old one stays, for its messages from before the upgrade.
    public static func migrate(from oldPeerId: Int64, to newPeerId: Int64, accountPeerId: Int64) {
        func migrated(_ lists: [Int64: [Int64]]) -> [Int64: [Int64]] {
            guard let list = lists[accountPeerId], list.contains(oldPeerId), !list.contains(newPeerId) else { return lists }
            var result = lists
            result[accountPeerId] = list + [newPeerId]
            return result
        }
        update { value in
            value.lists = migrated(value.lists)
            value.second = migrated(value.second)
            value.added = migrated(value.added)
        }
    }

    private static func update(_ f: (inout State) -> Void) {
        var changed = false
        let updated = state.modify { current -> State in
            var value = current
            f(&value)
            changed = value != current
            return value
        }
        guard changed else { return }
        persist(updated)
        publish(updated)
    }

    private static func unique(_ peerIds: [Int64]) -> [Int64] {
        var seen = Set<Int64>()
        return peerIds.filter { seen.insert($0).inserted }
    }

    /// The chats the Hidden Chats screen names for the active account. With the second passcode in use these are only the
    /// ones hidden since, so the screen does not tell that there are more.
    public static var listed: [Int64] {
        return state.with { value in value.activeAccount.map { value.listed($0) } ?? [] }
    }

    public static var listedChanges: Signal<[Int64], NoError> {
        return AstraHiddenChats.listedPromise.get()
    }

    /// Replaces what `listed` returns for the active account. Ignored while no account is active.
    public static func set(_ peerIds: [Int64]) {
        let peerIds = unique(peerIds)
        update { value in
            guard let account = value.activeAccount else { return }
            if value.isSecondActive {
                let known = Set(value.concealed(account))
                let added = peerIds.filter { !known.contains($0) }
                let removed = Set(value.added[account] ?? []).subtracting(added)
                let list = unique((value.lists[account] ?? []).filter { !removed.contains($0) } + added)
                value.lists[account] = list.isEmpty ? nil : list
                value.added[account] = added.isEmpty ? nil : added
            } else {
                value.lists[account] = peerIds.isEmpty ? nil : peerIds
            }
        }
    }

    // MARK: The second passcode

    /// Whether the app was opened with the second passcode.
    public static var isSecondPasscodeActive: Bool {
        return state.with { $0.isSecondActive }
    }

    /// To be called on the main thread, before the screen behind the passcode shows. In an extension it lasts as long
    /// as the process.
    public static func setSecondPasscodeActive(_ isActive: Bool) {
        guard isSecondPasscodeActive != isActive else { return }
        update { value in
            value.isSecondActive = isActive
            // What was hidden meanwhile is in the ordinary list too, which is shown in full again.
            value.added = [:]
        }
        NotificationCenter.default.post(name: passcodeChangedNotification, object: nil)
    }

    /// The chats of the active account that the second passcode hides.
    public static var secondPasscodeChats: [Int64] {
        return state.with { value in value.activeAccount.flatMap { value.second[$0] } ?? [] }
    }

    public static func setSecondPasscodeChats(_ peerIds: [Int64]) {
        let peerIds = unique(peerIds)
        update { value in
            guard let account = value.activeAccount else { return }
            value.second[account] = peerIds.isEmpty ? nil : peerIds
        }
    }

    /// Forgets the chats of the second passcode in every account, when it is turned off.
    public static func removeSecondPasscodeChats() {
        update { value in
            value.second = [:]
        }
    }

    /// The active account's chats that nothing in the app may name now, not even after Face ID.
    public static var concealed: Set<Int64> {
        return state.with { value in Set(value.activeAccount.map { value.concealed($0) } ?? []) }
    }

    public static func concealed(accountPeerId: Int64) -> Set<Int64> {
        return state.with { Set($0.concealed(accountPeerId)) }
    }

    public static func isConcealed(_ peerId: Int64) -> Bool {
        guard isHidden(peerId) else { return false }
        return concealed.contains(peerId)
    }

    /// For what the system shows outside the app (its search, Siri's suggestions): hidden now or with the second passcode.
    public static func isHiddenByAnyPasscode(_ peerId: Int64, accountPeerId: Int64) -> Bool {
        return state.with { value in
            return value.lists[accountPeerId]?.contains(peerId) ?? false || value.second[accountPeerId]?.contains(peerId) ?? false
        }
    }

    /// The same in any account, for lists that do not tell whose chat it is (the settings', the bookmarks).
    public static func isHiddenByAnyPasscode(_ peerId: Int64) -> Bool {
        return state.with { value in
            return value.lists.values.contains(where: { $0.contains(peerId) }) || value.second.values.contains(where: { $0.contains(peerId) })
        }
    }

    public static func changesByAnyPasscode(accountPeerId: Int64) -> Signal<[Int64], NoError> {
        return AstraHiddenChats.anyPasscodePromise.get()
        |> map { $0[accountPeerId] ?? [] }
        |> distinctUntilChanged
    }
}
