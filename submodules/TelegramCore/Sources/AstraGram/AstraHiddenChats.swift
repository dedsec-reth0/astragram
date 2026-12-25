import Foundation
import SwiftSignalKit

/// AstraGram: chats that leave the chat list entirely (no row, no search result, no notification) until Face ID
/// opens the list of them. Kept apart from `AstraGramSettings` so that the settings struct stays as it is.
///
/// Each account has its own list (a peer id means a different chat in another account). The calls without an
/// account act on the active one, which `SharedAccountContextImpl` sets through `setActiveAccount`. The lists are
/// mirrored into the app group's defaults so the notification service extension can hide pushes of hidden chats.
public enum AstraHiddenChats {
    /// The single list kept by 1.0.62, before the lists were per account.
    private static let legacyKey = "astragram.hiddenChats"
    private static let key = "astragram.hiddenChatsByAccount"

    private struct State: Equatable {
        var activeAccount: Int64?
        var lists: [Int64: [Int64]]

        var active: [Int64] {
            guard let activeAccount = self.activeAccount else { return [] }
            return self.lists[activeAccount] ?? []
        }
    }

    private static let state = Atomic<State>(value: State(activeAccount: nil, lists: readStored()))
    private static let membership = Atomic<Set<Int64>>(value: Set())
    private static let promise = ValuePromise<[Int64]>([], ignoreRepeated: true)
    private static let listsPromise = ValuePromise<[Int64: [Int64]]>(state.with { $0.lists }, ignoreRepeated: true)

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

    private static func readStored() -> [Int64: [Int64]] {
        // An extension's own defaults are another, empty container: it reads the mirror the app keeps in the group.
        if Bundle.main.bundlePath.hasSuffix(".appex") {
            return decode(groupDefaults?.object(forKey: AstraHiddenChats.key))
        }
        let lists = decode(UserDefaults.standard.object(forKey: AstraHiddenChats.key))
        // Builds before the mirror existed left the group copy empty: fill it once.
        if !lists.isEmpty, let groupDefaults = AstraHiddenChats.groupDefaults, decode(groupDefaults.object(forKey: AstraHiddenChats.key)) != lists {
            groupDefaults.set(encode(lists), forKey: AstraHiddenChats.key)
        }
        return lists
    }

    private static func persist(_ lists: [Int64: [Int64]]) {
        let encoded = encode(lists)
        UserDefaults.standard.set(encoded, forKey: AstraHiddenChats.key)
        AstraHiddenChats.groupDefaults?.set(encoded, forKey: AstraHiddenChats.key)
    }

    private static func publish(_ updated: State) {
        let active = updated.active
        let _ = membership.swap(Set(active))
        AstraHiddenChats.promise.set(active)
        AstraHiddenChats.listsPromise.set(updated.lists)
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
            persist(updated.lists)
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
        return state.with { $0.lists[accountPeerId] ?? [] }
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
        return state.with { $0.lists[accountPeerId]?.contains(peerId) ?? false }
    }

    /// For the app extensions: read fresh from the app group's defaults, since the app changes them meanwhile.
    public static func isHiddenInAppGroup(_ peerId: Int64, accountPeerId: Int64) -> Bool {
        guard let groupDefaults = AstraHiddenChats.groupDefaults else { return false }
        return decode(groupDefaults.object(forKey: AstraHiddenChats.key))[accountPeerId]?.contains(peerId) ?? false
    }

    /// For Siri: whether a chat is hidden or locked, so that nothing of it may be read out without Face ID.
    public static func isProtectedInAppGroup(_ peerId: Int64, accountPeerId: Int64) -> Bool {
        return isHiddenInAppGroup(peerId, accountPeerId: accountPeerId) || AstraGramSettings.current.lockedChats.contains(peerId)
    }

    /// A basic group that became a supergroup has a new peer id: the new chat joins the old one in this account's list,
    /// so an upgrade does not bring a hidden chat back. The old one stays, for its messages from before the upgrade.
    public static func migrate(from oldPeerId: Int64, to newPeerId: Int64, accountPeerId: Int64) {
        var changed = false
        let updated = state.modify { current -> State in
            guard var list = current.lists[accountPeerId], list.contains(oldPeerId), !list.contains(newPeerId) else {
                return current
            }
            changed = true
            list.append(newPeerId)
            var value = current
            value.lists[accountPeerId] = list
            return value
        }
        guard changed else { return }
        persist(updated.lists)
        publish(updated)
    }

    /// Replaces the active account's list. Ignored while no account is active.
    public static func set(_ peerIds: [Int64]) {
        var seen = Set<Int64>()
        let unique = peerIds.filter { seen.insert($0).inserted }
        var changed = false
        let updated = state.modify { current -> State in
            guard let activeAccount = current.activeAccount, (current.lists[activeAccount] ?? []) != unique else {
                return current
            }
            changed = true
            var value = current
            value.lists[activeAccount] = unique.isEmpty ? nil : unique
            return value
        }
        guard changed else { return }
        persist(updated.lists)
        publish(updated)
    }
}
