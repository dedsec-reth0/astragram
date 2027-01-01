import Foundation
import Postbox
import SwiftSignalKit

/// AstraGram ghost mode: how far ahead "Send via schedule" schedules a message, in seconds.
private let astraSendViaScheduleDelay: Int32 = 12

/// AstraGram ghost mode: how far ahead "Send via schedule" schedules these messages, in seconds. As in AyuGram: 12 for
/// text, 17 for a voice or video message, and for media that is uploaded the more the larger it is. The time must not
/// have passed when the upload ends: a message scheduled less than 10 seconds ahead is sent at once, and sending it
/// shows the account online.
public func astraScheduleDelay(for messages: [EnqueueMessage]) -> Int32 {
    var uploadsMedia = false
    var isVoice = false
    var totalSize: Int64 = 0
    for message in messages {
        guard case let .message(_, _, _, mediaReference, _, _, _, _, _, _) = message, let media = mediaReference?.media else {
            continue
        }
        if let file = media as? TelegramMediaFile {
            // A sticker or a GIF that is already on the server is not uploaded.
            if file.resource is CloudDocumentMediaResource {
                continue
            }
            uploadsMedia = true
            if file.isVoice || file.isInstantVideo {
                isVoice = true
            }
            totalSize += file.size ?? 0
        } else if media is TelegramMediaImage {
            uploadsMedia = true
        }
    }
    if !uploadsMedia {
        return astraSendViaScheduleDelay
    }
    let megabytes = Double(totalSize) / 1024.0 / 1024.0
    if isVoice && megabytes < 5.0 {
        return 17
    }
    return astraSendViaScheduleDelay + Int32(max(6.0, ceil(megabytes * 0.7))) + 1
}

/// Whether one of the messages is media with a timer (view-once or self-destructing). Telegram does not accept such media
/// for a later time, its own app offers no scheduling for them either: scheduled, they fail to send. The timer of a
/// message that is not sent yet is an `AutoremoveTimeoutMessageAttribute` in a cloud chat too.
public func astraHasMediaTimer(_ messages: [EnqueueMessage]) -> Bool {
    return messages.contains(where: { message in
        guard case let .message(_, attributes, _, mediaReference, _, _, _, _, _, _) = message, mediaReference != nil else {
            return false
        }
        return attributes.contains(where: { $0 is AutoremoveTimeoutMessageAttribute })
    })
}

/// The messages "Send via schedule" scheduled by itself. Once the server sends one it arrives like any scheduled
/// message, which is announced with a sound and a banner; the user has just sent it and needs neither. A message the
/// user scheduled for later is not here and is announced as always.
public enum AstraAutoScheduledMessages {
    struct Entry: Equatable {
        let accountPeerId: PeerId
        let peerId: PeerId
        let time: Int32
    }

    private static let entries = Atomic<[Entry]>(value: [])
    private static let limit = 200

    /// `time` is the schedule time given to the messages.
    public static func note(accountPeerId: PeerId, peerId: PeerId, time: Int32) {
        let _ = AstraAutoScheduledMessages.entries.modify { current in
            return Array((current + [Entry(accountPeerId: accountPeerId, peerId: peerId, time: time)]).suffix(AstraAutoScheduledMessages.limit))
        }
    }

    /// A forward that became a copy (`AstraForward`) was given its time before its media was downloaded, and the copy is
    /// uploaded after that: a time set by "Send via schedule" is set again, a time the user picked stays.
    static func rescheduleCopies(account: Account, peerId: PeerId, original: [EnqueueMessage], prepared: [EnqueueMessage]) -> [EnqueueMessage] {
        let entries = AstraAutoScheduledMessages.entries.with { $0 }
        let scheduleTime = Int32(account.network.globalTime) + astraScheduleDelay(for: prepared)
        guard let result = AstraAutoScheduledMessages.rescheduledCopies(original: original, prepared: prepared, scheduleTime: scheduleTime, isAutomatic: { time in
            return entries.contains(Entry(accountPeerId: account.peerId, peerId: peerId, time: time))
        }) else {
            return prepared
        }
        AstraAutoScheduledMessages.note(accountPeerId: account.peerId, peerId: peerId, time: scheduleTime)
        return result
    }

    /// `prepared` with `scheduleTime` in place of automatic times, or nil when there is nothing to change.
    static func rescheduledCopies(original: [EnqueueMessage], prepared: [EnqueueMessage], scheduleTime: Int32, isAutomatic: (Int32) -> Bool) -> [EnqueueMessage]? {
        func forwardCount(_ messages: [EnqueueMessage]) -> Int {
            return messages.reduce(0, { count, message in
                if case .forward = message {
                    return count + 1
                }
                return count
            })
        }
        guard forwardCount(prepared) < forwardCount(original) else {
            return nil
        }
        var changed = false
        let result = prepared.map { message -> EnqueueMessage in
            guard let current = message.attributes.first(where: { $0 is OutgoingScheduleInfoMessageAttribute }) as? OutgoingScheduleInfoMessageAttribute, current.scheduleTime < scheduleTime, isAutomatic(current.scheduleTime) else {
                return message
            }
            changed = true
            return message.withUpdatedAttributes { attributes in
                return attributes.map { attribute -> MessageAttribute in
                    if let attribute = attribute as? OutgoingScheduleInfoMessageAttribute {
                        return attribute.withUpdatedScheduleTime(scheduleTime)
                    }
                    return attribute
                }
            }
        }
        return changed ? result : nil
    }

    static func contains(accountPeerId: PeerId, peerId: PeerId, timestamp: Int32) -> Bool {
        return AstraAutoScheduledMessages.entries.with { entries in
            return AstraAutoScheduledMessages.matches(entries, accountPeerId: accountPeerId, peerId: peerId, timestamp: timestamp)
        }
    }

    /// The server may send a scheduled message some seconds after its time.
    static func matches(_ entries: [Entry], accountPeerId: PeerId, peerId: PeerId, timestamp: Int32) -> Bool {
        return entries.contains(where: { entry in
            let delay = Int64(timestamp) - Int64(entry.time)
            return entry.accountPeerId == accountPeerId && entry.peerId == peerId && delay >= -2 && delay <= 30
        })
    }
}

/// `enqueueMessages` for the sends that do not go through an open chat (the share screen, a reply from a notification,
/// forwards from a search, a profile or to several chats): with "Send via schedule" on, the messages are scheduled a few
/// seconds ahead, so sending them does not show the account online.
///
/// Sent at once, as before: secret chats and Saved Messages; paid messages, monoforums and groups the account is not in,
/// where Telegram offers no scheduling; view-once and self-destructing media (`astraHasMediaTimer`). A message that already has a time keeps it.
public func astraEnqueueMessagesViaSchedule(account: Account, peerId: PeerId, messages: [EnqueueMessage]) -> Signal<[MessageId?], NoError> {
    let settings = AstraGramSettings.current
    guard settings.sendViaSchedule, settings.hideOnlineStatus, peerId.namespace != Namespaces.Peer.SecretChat, peerId != account.peerId else {
        return enqueueMessages(account: account, peerId: peerId, messages: messages)
    }
    if messages.contains(where: { message in message.attributes.contains(where: { $0 is PaidStarsMessageAttribute }) }) {
        return enqueueMessages(account: account, peerId: peerId, messages: messages)
    }
    if astraHasMediaTimer(messages) {
        return enqueueMessages(account: account, peerId: peerId, messages: messages)
    }
    return account.postbox.transaction { transaction -> Bool in
        return astraCanSchedule(transaction: transaction, peerId: peerId)
    }
    |> mapToSignal { canSchedule -> Signal<[MessageId?], NoError> in
        guard canSchedule else {
            return enqueueMessages(account: account, peerId: peerId, messages: messages)
        }
        // By the server's clock: a device clock that is behind would put the time less than 10 seconds ahead.
        let scheduleTime = Int32(account.network.globalTime) + astraScheduleDelay(for: messages)
        var didSchedule = false
        let scheduled = messages.map { message -> EnqueueMessage in
            if message.attributes.contains(where: { $0 is OutgoingScheduleInfoMessageAttribute }) {
                return message
            }
            didSchedule = true
            return message.withUpdatedAttributes { attributes in
                return attributes + [OutgoingScheduleInfoMessageAttribute(scheduleTime: scheduleTime, repeatPeriod: nil)]
            }
        }
        if didSchedule {
            AstraAutoScheduledMessages.note(accountPeerId: account.peerId, peerId: peerId, time: scheduleTime)
        }
        return enqueueMessages(account: account, peerId: peerId, messages: scheduled)
    }
}

private func astraCanSchedule(transaction: Transaction, peerId: PeerId) -> Bool {
    guard let peer = transaction.getPeer(peerId) else {
        return false
    }
    if let user = peer as? TelegramUser {
        if user.flags.contains(.requireStars) {
            // The price is known only from the full profile; without it the chat is taken for a paid one.
            guard let cachedData = transaction.getPeerCachedData(peerId: peerId) as? CachedUserData else {
                return false
            }
            return cachedData.sendPaidMessageStars == nil
        }
        return true
    }
    if let channel = peer as? TelegramChannel {
        if channel.isMonoForum || channel.participationStatus != .member {
            return false
        }
        if channel.flags.contains(.isCreator) || channel.adminRights != nil {
            return true
        }
        return channel.sendPaidMessageStars == nil
    }
    return true
}
