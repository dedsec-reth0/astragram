import Foundation
import SwiftSignalKit

/// AstraGram: chats that leave the chat list entirely (no row, no search result, no notification) until Face ID
/// opens the list of them. Kept apart from `AstraGramSettings` so that the settings struct stays as it is.
public enum AstraHiddenChats {
    private static let key = "astragram.hiddenChats"
    private static let stored = Atomic<[Int64]>(value: readStored())
    private static let membership = Atomic<Set<Int64>>(value: Set(all))
    private static let promise = ValuePromise<[Int64]>(all, ignoreRepeated: true)

    private static func readStored() -> [Int64] {
        return (UserDefaults.standard.array(forKey: AstraHiddenChats.key) as? [NSNumber])?.map { $0.int64Value } ?? []
    }

    /// The peer ids of the hidden chats.
    public static var all: [Int64] {
        return stored.with { $0 }
    }

    /// The hidden chats, again whenever they change.
    public static var changes: Signal<[Int64], NoError> {
        return AstraHiddenChats.promise.get()
    }

    public static func isHidden(_ peerId: Int64) -> Bool {
        return membership.with { $0.contains(peerId) }
    }

    public static func set(_ peerIds: [Int64]) {
        var seen = Set<Int64>()
        let unique = peerIds.filter { seen.insert($0).inserted }
        guard stored.swap(unique) != unique else { return }
        let _ = membership.swap(seen)
        UserDefaults.standard.set(unique.map { NSNumber(value: $0) }, forKey: AstraHiddenChats.key)
        AstraHiddenChats.promise.set(unique)
        // The postbox didn't change, but the list must update before the user returns to it.
        AstraMarks.changed()
    }
}
