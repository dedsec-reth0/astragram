import Foundation
import TelegramCore

/// That a voice or video message's transcription was made on the device, kept on the message beside its text (derived
/// data "tinyasr.local", `LocalMessageTranscription`): the on-device path leaves it at its first store or failure, and
/// the server path clears it (with the device's failure reason and word times) when it is asked. The guide of
/// 2026-11-24, §8.3: switching the setting makes a transcription of the other way anew when it is opened, and the
/// device's reason and word times never show on a server's transcription.
public struct LocalTranscriptionMark: Codable, Equatable {
    /// AstraGram: what the device's transcriber writes now. 2: the speech left out is heard again (`MessageGapFiller`), and
    /// the person's languages count.
    public static let currentVersion: Int32 = 2

    public var onDevice: Bool
    /// The transcriber's version that wrote the text; none before 2. Postbox's coder keeps no plain `Int`.
    public var version: Int32?

    /// Written by an older transcriber: opening the message writes it anew.
    public var isOutdated: Bool {
        return self.onDevice && (self.version ?? 1) < LocalTranscriptionMark.currentVersion
    }

    public init(onDevice: Bool = true, version: Int32? = LocalTranscriptionMark.currentVersion) {
        self.onDevice = onDevice
        self.version = version
    }
}

/// How a transcription made one way meets the switch saying another (the guide of 2026-11-24, §8.3).
public enum LocalTranscriptionWay {
    /// Whether opening a finished transcription transcribes it anew, the other way than it was made:
    /// - made on the device, and the switch now says the server (`switchSaysDevice` false: off, and no secret chat), where
    ///   Premium, a trial or a boost allows it (`serverAllowed`, asked only then: asking shows Premium's tooltip when it
    ///   doesn't, the review of phase 4). The device's path off for another reason (the killswitch, the `speech_to_text`
    ///   gate, models no longer listed) keeps the device's text and asks nothing (the re-review: a free user saw
    ///   Premium's offer at every open);
    /// - made by the server, and the device's path runs now (`deviceRuns`: the switch or a secret chat, and all it
    ///   needs), for a message within the limit (`fitsOnDevice`), unless a remake on the device failed for it before
    ///   (`failedOnDeviceBefore`: this launch; it ran silently at every open and never settled).
    /// - AstraGram: made on the device by an older transcriber (`isOutdated`), under the same conditions as the server's.
    /// None yet, pending or failed transcribe anew as before (the bubbles). `forcedOnDevice` (Debug Settings ▸ "Speech:
    /// Re-transcribe Every Time", for timing the device's path): every open transcribes anew on the device wherever its
    /// path runs for the message, whoever made the text; never the server.
    public static func remakes(madeOnDevice: Bool, switchSaysDevice: Bool, deviceRuns: Bool, fitsOnDevice: Bool, failedOnDeviceBefore: Bool, isOutdated: Bool = false, forcedOnDevice: Bool = false, serverAllowed: @autoclosure () -> Bool) -> Bool {
        if forcedOnDevice && deviceRuns && fitsOnDevice {
            return true
        }
        if madeOnDevice && !switchSaysDevice {
            return serverAllowed()
        } else if madeOnDevice {
            return isOutdated && deviceRuns && fitsOnDevice && !failedOnDeviceBefore
        } else {
            return deviceRuns && fitsOnDevice && !failedOnDeviceBefore
        }
    }

    /// Whether the device's failure replaces what the message shows: not a finished transcription made the other way (a
    /// remake that failed would have put the device's reason over the server's text, which then cost a trial to get
    /// back: the review of phase 4), nor the device's older text (`isOutdated`).
    public static func failureReplaces(hasFinishedText: Bool, madeOnDevice: Bool, isOutdated: Bool = false) -> Bool {
        return !hasFinishedText || (madeOnDevice && !isOutdated)
    }

    /// AstraGram: whether the device writes a message Telegram's server couldn't. With real Premium only: without it a
    /// refusal is the trial's end, which the bubble says.
    public static func deviceIsSpare(isPremiumOnServer: Bool, switchSaysDevice: Bool, deviceCanRun: Bool, fitsOnDevice: Bool) -> Bool {
        return isPremiumOnServer && !switchSaysDevice && deviceCanRun && fitsOnDevice
    }

    /// Whether the device's partial text replaces what the message shows while it transcribes: not a finished
    /// transcription, which a remake replaces only with its final text (its first partial showed the opening words in
    /// place of the whole text for a moment: the user, 2026-12-03).
    /// `showsAsNew`: a remake Debug Settings ▸ "Speech: Re-transcribe Every Time" asked for, to time the device's path,
    /// shows as a first transcription does, its text as it comes (the bubble hides the old one meanwhile, `shownText`).
    public static func partialReplaces(hasFinishedText: Bool, showsAsNew: Bool) -> Bool {
        return showsAsNew || !hasFinishedText
    }

    /// What the bubble shows of the message's stored transcription while a timed remake runs: nothing while it is still
    /// the one stored before the remake (`hidden`), so the remake's own text is what appears, when it comes.
    public static func shownText<Text: Equatable>(stored: Text?, hidden: Text?) -> Text? {
        if let hidden, stored == hidden {
            return nil
        }
        return stored
    }

    /// Whether a message can be transcribed: one in the cloud, or any of a secret chat's (they never are in the cloud:
    /// incoming ones are `SecretIncoming`, sent ones stay `Local`; the round video's Transcribe did nothing there).
    public static func isTranscribable(messageNamespace: Int32, isSecretChat: Bool) -> Bool {
        return messageNamespace == Namespaces.Message.Cloud || isSecretChat
    }
}
