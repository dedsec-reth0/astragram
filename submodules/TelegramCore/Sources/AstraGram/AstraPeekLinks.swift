import Foundation
import Postbox
import SwiftSignalKit

/// AstraGram: the invite link a chat was opened from in read-only preview (Telegram's "peek": the server lets a
/// non-member read a private channel or group for a while after checking its invite link). The Join button at the bottom
/// of that chat joins through the link: a private chat can't be joined by its id.
public enum AstraPeekLinks {
    private static let hashes = Atomic<[PeerId: String]>(value: [:])

    public static func set(_ hash: String, for peerId: PeerId) {
        let _ = AstraPeekLinks.hashes.modify { current in
            var current = current
            current[peerId] = hash
            return current
        }
    }

    public static func hash(for peerId: PeerId) -> String? {
        return AstraPeekLinks.hashes.with { $0[peerId] }
    }

    public static func remove(_ peerId: PeerId) {
        let _ = AstraPeekLinks.hashes.modify { current in
            var current = current
            current.removeValue(forKey: peerId)
            return current
        }
    }
}
