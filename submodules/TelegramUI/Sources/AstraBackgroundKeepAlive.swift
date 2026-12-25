import Foundation
import UIKit
import AVFoundation

/// AstraGram: keeps the app running in the background, so it stays connected and new messages arrive (and are notified)
/// while it is closed. Without push notifications, iOS suspends a backgrounded app within seconds; an app playing audio
/// is not suspended, so this plays silence, mixed with other audio, while the app is in the background.
///
/// Every audio call waits for the system's audio service, which can take up to a minute to answer, so they all run on
/// `audioQueue`: on the main queue they froze the app when it came back from the background. Everything else here is
/// used on the main queue only.
final class AstraBackgroundKeepAlive {
    /// The player and what the main queue wants from it. The player is touched on `audioQueue` only.
    private final class Playback {
        private let lock = NSLock()
        private var isWantedValue = false
        var player: AVAudioPlayer?

        /// Read between the audio calls, so that a slow start does not touch the audio session after it was called off.
        var isWanted: Bool {
            get {
                self.lock.lock()
                defer { self.lock.unlock() }
                return self.isWantedValue
            }
            set {
                self.lock.lock()
                self.isWantedValue = newValue
                self.lock.unlock()
            }
        }

        /// Makes sure that the silence plays, and tells whether it does.
        func start() -> Bool {
            if !self.isWanted {
                return false
            }
            if self.player?.isPlaying == true {
                return true
            }
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                if !self.isWanted {
                    return false
                }
                try session.setActive(true)
            } catch {
                return false
            }
            if !self.isWanted {
                return false
            }
            if self.player == nil {
                self.player = try? AVAudioPlayer(data: AstraBackgroundKeepAlive.silenceWav())
                self.player?.numberOfLoops = -1
                self.player?.volume = 0.01
            }
            self.player?.play()
            return self.player?.isPlaying == true
        }

        func stop() {
            self.player?.stop()
            self.player = nil
        }
    }

    private let audioQueue = DispatchQueue(label: "astragram.background-keep-alive", qos: .userInitiated)
    private let playback = Playback()
    private let beginBackgroundTask: (String, @escaping () -> Void) -> UIBackgroundTaskIdentifier?
    private let endBackgroundTask: (UIBackgroundTaskIdentifier) -> Void
    private var interruptionObserver: NSObjectProtocol?
    private var resetObserver: NSObjectProtocol?

    /// Whether keeping alive is wanted now (the app is in the background and nothing else uses the audio session).
    private var isRequested = false
    /// Whether the silence played when it was last checked.
    private var isPlaying = false
    /// The start (or check) that runs on `audioQueue` now; the answer of an older one is not used.
    private var currentStartId: Int?
    private var nextStartId = 0
    /// Set while a failed start is reported, so that the report does not start it again at once, forever.
    private var isReportingFailure = false
    /// Keeps the app running until the start is over: only the playing silence does that afterwards.
    private var startBackgroundTask: UIBackgroundTaskIdentifier?

    /// Whether the silence plays or is being started. Only then does iOS keep the app running: when the audio session
    /// could not be started or is interrupted, the app is suspended as usual and must be treated so.
    var isActive: Bool {
        return self.isRequested && (self.isPlaying || self.startBackgroundTask != nil)
    }

    /// Called on the main queue when `isActive` may have changed by itself: a start ended, an interruption of the audio
    /// session began or ended, or media services were reset.
    var activeUpdated: (() -> Void)?

    init(beginBackgroundTask: @escaping (String, @escaping () -> Void) -> UIBackgroundTaskIdentifier?, endBackgroundTask: @escaping (UIBackgroundTaskIdentifier) -> Void) {
        self.beginBackgroundTask = beginBackgroundTask
        self.endBackgroundTask = endBackgroundTask

        self.interruptionObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main, using: { [weak self] notification in
            guard let self, self.isRequested else {
                return
            }
            // The system has stopped the player; a start under way may have ended before that.
            self.isPlaying = false
            self.currentStartId = nil
            if let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, AVAudioSession.InterruptionType(rawValue: rawType) == .ended {
                self.startPlaying()
            }
            self.activeUpdated?()
        })
        // After a media services reset every AVAudioPlayer is invalid and has stopped, and nothing else would restart
        // the silence while the app sits in the background: the player is recreated at once.
        self.resetObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main, using: { [weak self] _ in
            guard let self else {
                return
            }
            let playback = self.playback
            self.audioQueue.async {
                playback.player = nil
            }
            self.isPlaying = false
            self.currentStartId = nil
            if self.isRequested {
                self.startPlaying()
            }
            self.activeUpdated?()
        })
    }

    deinit {
        if let interruptionObserver = self.interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
        if let resetObserver = self.resetObserver {
            NotificationCenter.default.removeObserver(resetObserver)
        }
        self.playback.isWanted = false
        let playback = self.playback
        self.audioQueue.async {
            playback.stop()
        }
        if let startBackgroundTask = self.startBackgroundTask {
            self.endBackgroundTask(startBackgroundTask)
        }
    }

    func setActive(_ active: Bool) {
        if active {
            self.isRequested = true
            self.playback.isWanted = true
            if !self.isReportingFailure {
                self.startPlaying()
            }
        } else if self.isRequested {
            self.isRequested = false
            self.isPlaying = false
            self.currentStartId = nil
            self.playback.isWanted = false
            self.endStartBackgroundTask()
            let playback = self.playback
            self.audioQueue.async {
                // Wanted again meanwhile: the start queued after this one finds the player as it is.
                if !playback.isWanted {
                    playback.stop()
                }
            }
        }
    }

    /// Starts the silence, or checks that it still plays; one at a time.
    private func startPlaying() {
        if self.currentStartId != nil {
            return
        }
        let startId = self.nextStartId
        self.nextStartId += 1
        self.currentStartId = startId

        if !self.isPlaying && self.startBackgroundTask == nil {
            var taskId: UIBackgroundTaskIdentifier?
            taskId = self.beginBackgroundTask("keep-alive-start", { [weak self] in
                // The audio service has not answered in time: the app is suspended as usual.
                guard let self, let taskId, self.startBackgroundTask == taskId else {
                    return
                }
                self.reportFailure()
            })
            // Without background time left the app may be suspended at any moment, so it is not active yet.
            self.startBackgroundTask = taskId == .invalid ? nil : taskId
        }

        let playback = self.playback
        self.audioQueue.async { [weak self] in
            let isPlaying = playback.start()
            DispatchQueue.main.async {
                self?.startEnded(startId: startId, isPlaying: isPlaying)
            }
        }
    }

    private func startEnded(startId: Int, isPlaying: Bool) {
        if self.currentStartId != startId {
            return
        }
        self.currentStartId = nil
        let wasActive = self.isActive
        self.isPlaying = isPlaying
        if isPlaying {
            self.endStartBackgroundTask()
            if !wasActive {
                self.activeUpdated?()
            }
        } else {
            self.reportFailure()
        }
    }

    /// The background task ends after the report: without the silence the app may be suspended right after it, and the
    /// database has to be told first.
    private func reportFailure() {
        let startBackgroundTask = self.startBackgroundTask
        self.startBackgroundTask = nil
        self.isReportingFailure = true
        self.activeUpdated?()
        self.isReportingFailure = false
        if let startBackgroundTask {
            self.endBackgroundTask(startBackgroundTask)
        }
    }

    private func endStartBackgroundTask() {
        if let startBackgroundTask = self.startBackgroundTask {
            self.startBackgroundTask = nil
            self.endBackgroundTask(startBackgroundTask)
        }
    }

    /// One second of silence as a WAV file (8 kHz, 16-bit mono).
    fileprivate static func silenceWav() -> Data {
        let sampleRate: UInt32 = 8000
        let sampleCount = Int(sampleRate)
        let dataSize = UInt32(sampleCount * 2)
        var data = Data()
        func append32(_ value: UInt32) {
            var littleEndian = value.littleEndian
            data.append(Data(bytes: &littleEndian, count: 4))
        }
        func append16(_ value: UInt16) {
            var littleEndian = value.littleEndian
            data.append(Data(bytes: &littleEndian, count: 2))
        }
        data.append(contentsOf: Array("RIFF".utf8))
        append32(36 + dataSize)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        append32(16)
        append16(1)
        append16(1)
        append32(sampleRate)
        append32(sampleRate * 2)
        append16(2)
        append16(16)
        data.append(contentsOf: Array("data".utf8))
        append32(dataSize)
        data.append(Data(count: Int(dataSize)))
        return data
    }
}
