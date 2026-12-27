import Foundation
import SwiftSignalKit
import TelegramCore
import TextFormat
import TelegramPresentationData

/// AstraGram: somebody started a message in the open chat and did not send it. Known only from the "typing…" and
/// "recording…" statuses: Telegram never sends what was typed, so neither is there anything of it to show. Kept in
/// memory for the open chat only.
struct AstraUnsentEpisode: Equatable {
    enum Kind: Int {
        case text = 0
        case voice = 1
        case videoMessage = 2
    }

    let kind: Kind
    let timestamp: Int32
}

/// AstraGram: what the chat hides, while it is shown ("the reverse side of the chat").
struct AstraChatReveal: Equatable {
    let content: AstraHiddenChatContent
    let unsent: AstraUnsentEpisode?

    var count: Int {
        return self.content.count + (self.unsent != nil ? 1 : 0)
    }
}

/// A line drawn like a service message at the time its event happened.
struct AstraRevealRow {
    let id: Int32
    let stableId: UInt32
    let timestamp: Int32
    let text: String
}

/// The rows are not messages: nothing is read, counted or sent for them.
func isAstraRevealRow(_ id: EngineMessage.Id) -> Bool {
    return id.namespace == Namespaces.Message.Local && id.id <= -1000
}

func astraRevealRows(reveal: AstraChatReveal, isGroup: Bool, languageCode: String, dateTimeFormat: PresentationDateTimeFormat) -> [AstraRevealRow] {
    let isRussian = languageCode.astraUsesRussianTexts
    let showsServiceTime = AstraGramSettings.current.showServiceMessageTime
    var rows: [AstraRevealRow] = []

    func add(rowId: Int32, timestamp: Int32, text: String) {
        // With "Service Message Time" on, the bubble writes the time itself.
        let text = showsServiceTime ? text : "\(text) · \(stringForMessageTimestamp(timestamp: timestamp, dateTimeFormat: dateTimeFormat))"
        rows.append(AstraRevealRow(id: -1000 - rowId, stableId: UInt32.max - 2_000_000 - UInt32(rowId), timestamp: timestamp, text: text))
    }
    func quoted(_ text: String) -> String {
        return isRussian ? "«\(text)»" : "“\(text)”"
    }
    func identity(name: String, username: String) -> String {
        return [name.isEmpty ? nil : quoted(name), username.isEmpty ? nil : "@\(username)"].compactMap { $0 }.joined(separator: ", ")
    }

    for event in reveal.content.events {
        let text: String
        switch event.kind {
        case .reactionRemoved:
            var value: String
            if event.newValue.isEmpty {
                value = isRussian ? "Реакция \(event.oldValue) убрана" : "Reaction \(event.oldValue) taken back"
            } else {
                value = isRussian ? "Реакция \(event.oldValue) сменилась на \(event.newValue)" : "Reaction \(event.oldValue) changed to \(event.newValue)"
            }
            if isGroup && !event.authorName.isEmpty {
                value = "\(event.authorName): \(value)"
            }
            if !event.detail.isEmpty {
                value += "\n\(quoted(event.detail))"
            }
            text = value
        case .profileChanged:
            if event.oldValue.isEmpty {
                text = isRussian ? "Раньше юзернейм был @\(event.detail)" : "The username used to be @\(event.detail)"
            } else {
                text = (isRussian ? "Раньше имя было " : "The name used to be ") + identity(name: event.oldValue, username: event.detail)
            }
        case .accountDeleted:
            let former = identity(name: event.oldValue, username: event.detail)
            if former.isEmpty {
                text = isRussian ? "Аккаунт удалён" : "The account was deleted"
            } else {
                text = isRussian ? "Аккаунт удалён. Раньше это был \(former)" : "The account was deleted. It used to be \(former)"
            }
        case .chatDeleted:
            text = isRussian ? "Переписка удалена" : "The chat was deleted"
        }
        add(rowId: Int32(event.rowId % 1_000_000) + 1, timestamp: event.timestamp, text: text)
    }
    if let unsent = reveal.unsent {
        let text: String
        switch unsent.kind {
        case .text:
            text = isRussian ? "Начали писать и не отправили" : "Started typing and did not send"
        case .voice:
            text = isRussian ? "Начали записывать голосовое и не отправили" : "Started a voice message and did not send it"
        case .videoMessage:
            text = isRussian ? "Начали записывать кружок и не отправили" : "Started a video message and did not send it"
        }
        add(rowId: 0, timestamp: unsent.timestamp, text: text)
    }
    return rows.sorted(by: { ($0.timestamp, $1.id) < ($1.timestamp, $0.id) })
}

/// Turns the "typing…" status of a private chat into `AstraUnsentEpisode`s. A status outlives the typing by up to eight
/// seconds, and people pause, so an episode counts only when it lasted a while and no message followed for some time.
final class AstraUnsentTracker {
    static let minTypingDuration: Double = 16.0
    static let minRecordingDuration: Double = 10.0
    /// A status older than this ran on while the app was suspended and says nothing.
    static let maxDuration: Double = 300.0
    static let silence: Double = 75.0

    private(set) var episode: AstraUnsentEpisode?
    var updated: (() -> Void)?

    private let now: () -> Double
    private var start: Double?
    private var end: Double?
    private var kind: AstraUnsentEpisode.Kind = .text
    private var timer: SwiftSignalKit.Timer?

    init(now: @escaping () -> Double = { Date().timeIntervalSince1970 }) {
        self.now = now
    }

    deinit {
        self.timer?.invalidate()
    }

    func update(activities: [PeerInputActivity]) {
        var current: AstraUnsentEpisode.Kind?
        for activity in activities {
            switch activity {
            case .typingText:
                current = current ?? .text
            case .recordingVoice:
                current = .voice
            case .recordingInstantVideo:
                current = .videoMessage
            case .uploadingFile, .uploadingPhoto, .uploadingVideo, .uploadingInstantVideo:
                // Something is on its way.
                self.reset()
                return
            default:
                break
            }
        }
        if let current = current {
            self.timer?.invalidate()
            self.timer = nil
            self.end = nil
            if self.start == nil {
                self.start = self.now()
                self.kind = current
            } else if current != .text {
                self.kind = current
            }
        } else if self.start != nil && self.end == nil {
            self.end = self.now()
            let timer = SwiftSignalKit.Timer(timeout: AstraUnsentTracker.silence, repeat: false, completion: { [weak self] in
                self?.finish()
            }, queue: Queue.mainQueue())
            self.timer = timer
            timer.start()
        }
    }

    /// A message of the same person arrived: it is what they were writing.
    func messageReceived() {
        self.reset()
    }

    func finish() {
        guard let start = self.start, let end = self.end else {
            return
        }
        let kind = self.kind
        self.reset()
        let duration = end - start
        if duration > AstraUnsentTracker.maxDuration || duration < (kind == .text ? AstraUnsentTracker.minTypingDuration : AstraUnsentTracker.minRecordingDuration) {
            return
        }
        self.episode = AstraUnsentEpisode(kind: kind, timestamp: Int32(end))
        self.updated?()
    }

    private func reset() {
        self.timer?.invalidate()
        self.timer = nil
        self.start = nil
        self.end = nil
        self.kind = .text
    }
}
