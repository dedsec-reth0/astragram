import Foundation
import AVFoundation
import CoreMedia
import SwiftSignalKit
import AppBundle
import TelegramAudio
import UniversalMediaPlayer
import AstraVoice

/// A button of the soundpad: a sound the user plays into a call.
public struct AstraSound: Equatable {
    enum Source: Equatable {
        /// The name of its file in the app, without the extension.
        case builtIn(String)
        case own(String)
    }

    let source: Source
    let name: String
    let emoji: String
    let duration: Double

    var isOwn: Bool {
        if case .own = self.source {
            return true
        }
        return false
    }
}

public enum AstraSoundpadAddResult {
    case added
    case full
    case failed
}

/// The sounds of the soundpad and their playback into the running call (AstraVoice mixes them). The user's own sounds are
/// kept on this device only: an index and one file of raw mono 16-bit samples at 48 kHz each. Main queue only.
public enum AstraSoundpad {
    static let maxOwnSounds = 24
    /// Longer recordings are cut.
    public static let maxDuration = 10.0

    private static let sampleRate = Double(ASTRA_SOUNDPAD_SAMPLE_RATE)
    private static let volumeKey = "astragram.soundpad.volume"
    private static let queue = Queue(name: "AstraSoundpad", qos: .userInitiated)

    private struct Entry: Codable {
        var id: String
        var name: String
        var duration: Double
    }

    private static let folder: URL? = {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let folder = support.appendingPathComponent("AstraSoundpad", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    private static var entries: [Entry] = {
        guard let url = folder?.appendingPathComponent("sounds.json"), let data = try? Data(contentsOf: url) else {
            return []
        }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }()

    /// Built-in sounds already read, by file.
    private static var builtInData: [String: Data] = [:]
    /// Grows with every tap: a sound still being read when another one is tapped (or Stop) is not played.
    private static var playGeneration = 0

    private static func save(_ updated: [Entry]) -> Bool {
        guard let url = folder?.appendingPathComponent("sounds.json"), let data = try? JSONEncoder().encode(updated) else {
            return false
        }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            return false
        }
        entries = updated
        return true
    }

    private static func fileUrl(_ id: String) -> URL? {
        return folder?.appendingPathComponent(id + ".pcm")
    }

    static func sounds(isRussian: Bool) -> [AstraSound] {
        // Recordings in the public domain (CC0), made by astragram/soundpad/build.py; their authors are in sources.tsv there.
        let items: [(file: String, emoji: String, ru: String, en: String, duration: Double)] = [
            ("fart", "💩", "Пук", "Fart", 1.55),
            ("applause", "👏", "Аплодисменты", "Applause", 4.8),
            ("laugh", "😂", "Смех", "Laughter", 3.75),
            ("party", "🎉", "Праздник", "Party", 4.4),
            ("trombone", "😢", "Тромбон", "Trombone", 4.73),
            ("drums", "🥁", "Ба-дум-тсс", "Ba Dum Tss", 2.81),
            ("horn", "📯", "Гудок", "Air Horn", 2.01),
            ("crickets", "🦗", "Сверчки", "Crickets", 3.68),
            ("bell", "🔔", "Динь", "Ding", 2.96)
        ]
        let builtIn = items.map { item in
            return AstraSound(source: .builtIn("astra_sound_" + item.file), name: isRussian ? item.ru : item.en, emoji: item.emoji, duration: item.duration)
        }
        let own = entries.map { entry -> AstraSound in
            let (emoji, name) = splitName(entry.name)
            return AstraSound(source: .own(entry.id), name: name, emoji: emoji ?? "🎙", duration: entry.duration)
        }
        // The user's own first: they are why the panel is opened again.
        return own + builtIn
    }

    /// An emoji at the start of a name becomes the picture of the button (digits and # count as emoji, so not those).
    private static func splitName(_ name: String) -> (emoji: String?, name: String) {
        guard let first = name.first, let scalar = first.unicodeScalars.first, scalar.properties.isEmoji, scalar.value >= 0x2000 else {
            return (nil, name)
        }
        return (String(first), name.dropFirst().trimmingCharacters(in: .whitespaces))
    }

    // MARK: Playback

    static var volume: Float {
        get {
            return (UserDefaults.standard.object(forKey: volumeKey) as? NSNumber)?.floatValue ?? 0.7
        }
        set {
            UserDefaults.standard.set(NSNumber(value: newValue), forKey: volumeKey)
            AstraSoundpadSetVolume(newValue)
        }
    }

    /// `started` is false when the sound could not be read, and is not called when another tap came first. With `preview`
    /// only the user hears the sound, and no call is needed.
    static func play(_ sound: AstraSound, preview: AstraSoundpadPreview? = nil, started: @escaping (Bool) -> Void) {
        playGeneration += 1
        let generation = playGeneration
        let finish: (Data?) -> Void = { data in
            guard generation == playGeneration else {
                return
            }
            guard let data, data.count >= 2 else {
                started(false)
                return
            }
            if let preview {
                started(preview.play(samples: data, sampleRate: sampleRate, volume: volume))
                return
            }
            started(data.withUnsafeBytes { buffer -> Bool in
                let samples = buffer.bindMemory(to: Int16.self)
                return AstraSoundpadPlay(samples.baseAddress, samples.count, sampleRate, volume)
            })
        }
        switch sound.source {
        case let .builtIn(file):
            if let data = builtInData[file] {
                finish(data)
                return
            }
            let path = getAppBundle().path(forResource: file, ofType: "mp3")
            queue.async {
                let data = path.flatMap { decode(path: $0) }.map { samples in
                    return samples.withUnsafeBufferPointer { Data(buffer: $0) }
                }
                Queue.mainQueue().async {
                    if let data {
                        builtInData[file] = data
                    }
                    finish(data)
                }
            }
        case let .own(id):
            let url = fileUrl(id)
            queue.async {
                let data = url.flatMap { try? Data(contentsOf: $0) }
                Queue.mainQueue().async {
                    finish(data)
                }
            }
        }
    }

    static func stop() {
        playGeneration += 1
        AstraSoundpadStop()
    }

    // MARK: The user's own sounds

    /// Makes a button of the audio in the file at `path` (a voice message, a round video, music).
    public static func add(path: String, name: String, completion: @escaping (AstraSoundpadAddResult) -> Void) {
        guard entries.count < maxOwnSounds else {
            completion(.full)
            return
        }
        let id = UUID().uuidString
        guard let url = fileUrl(id) else {
            completion(.failed)
            return
        }
        queue.async {
            var duration = 0.0
            if let samples = decode(path: path) {
                let data = samples.withUnsafeBufferPointer { Data(buffer: $0) }
                if (try? data.write(to: url, options: .atomic)) != nil {
                    duration = Double(samples.count) / sampleRate
                }
            }
            Queue.mainQueue().async {
                guard duration > 0.0 else {
                    completion(.failed)
                    return
                }
                guard entries.count < maxOwnSounds, save(entries + [Entry(id: id, name: name, duration: duration)]) else {
                    try? FileManager.default.removeItem(at: url)
                    completion(entries.count < maxOwnSounds ? .failed : .full)
                    return
                }
                completion(.added)
            }
        }
    }

    static func rename(_ sound: AstraSound, name: String) {
        guard case let .own(id) = sound.source else {
            return
        }
        let _ = save(entries.map { entry in
            var entry = entry
            if entry.id == id {
                entry.name = name
            }
            return entry
        })
    }

    static func delete(_ sound: AstraSound) {
        guard case let .own(id) = sound.source, save(entries.filter { $0.id != id }) else {
            return
        }
        if let url = fileUrl(id) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// The first `maxDuration` seconds after the silence at the start, as loud as the built-in sounds.
    private static func decode(path: String) -> [Int16]? {
        let source = SoftwareAudioSource(path: path)
        let limit = Int(maxDuration * sampleRate)
        // Where the sound starts (a little before the first sample over the threshold), once it has.
        let threshold: Int16 = 500
        let lead = Int(0.03 * sampleRate)
        var samples: [Int16] = []
        var hasStarted = false
        while samples.count < limit, let sampleBuffer = source.readSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else {
                continue
            }
            let count = CMBlockBufferGetDataLength(block) / 2
            var chunk = [Int16](repeating: 0, count: count)
            let status = chunk.withUnsafeMutableBytes { buffer -> OSStatus in
                guard let address = buffer.baseAddress else {
                    return -1
                }
                return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * 2, destination: address)
            }
            guard status == kCMBlockBufferNoErr else {
                continue
            }
            samples.append(contentsOf: chunk)
            if !hasStarted {
                if let start = samples.firstIndex(where: { $0 > threshold || $0 < -threshold }) {
                    hasStarted = true
                    samples.removeFirst(max(0, start - lead))
                } else if samples.count > lead {
                    samples.removeFirst(samples.count - lead)
                }
            }
        }
        // Silence only, or nothing that could be decoded.
        guard hasStarted else {
            return nil
        }
        if samples.count > limit {
            samples.removeLast(samples.count - limit)
        }

        var peak = 1.0
        var sum = 0.0
        var loudCount = 0
        for sample in samples {
            let value = abs(Double(sample))
            peak = max(peak, value)
            if value > Double(threshold) {
                sum += value * value
                loudCount += 1
            }
        }
        let level = (sum / Double(max(1, loudCount))).squareRoot()
        // Up to 4 times louder: more would lift the noise of a quiet recording.
        let gain = min(4.0, min(5000.0 / max(1.0, level), 30000.0 / peak))
        let fade = min(samples.count, Int(0.02 * sampleRate))
        for i in 0 ..< samples.count {
            let fadeOut = min(1.0, Double(samples.count - i) / Double(max(1, fade)))
            samples[i] = Int16(clamping: Int(Double(samples[i]) * gain * fadeOut))
        }
        return samples
    }
}

/// Plays the sounds to the user alone, for the soundpad opened outside a call. Main queue only.
final class AstraSoundpadPreview {
    private let audioSession: ManagedAudioSession
    private let sessionDisposable = MetaDisposable()
    private var player: AVAudioPlayer?

    init(audioSession: ManagedAudioSession) {
        self.audioSession = audioSession
    }

    deinit {
        self.player?.stop()
        self.sessionDisposable.dispose()
    }

    func play(samples: Data, sampleRate: Double, volume: Float) -> Bool {
        self.stop()
        guard let player = try? AVAudioPlayer(data: AstraSoundpadPreview.wave(samples: samples, sampleRate: sampleRate)) else {
            return false
        }
        player.volume = volume
        self.player = player
        self.sessionDisposable.set(self.audioSession.push(audioSessionType: .play(mixWithOthers: true), activate: { [weak self] _ in
            Queue.mainQueue().async {
                if let self, self.player === player {
                    player.play()
                }
            }
        }, deactivate: { _ in
            return Signal<Void, NoError> { subscriber in
                Queue.mainQueue().async {
                    player.stop()
                    subscriber.putCompletion()
                }
                return EmptyDisposable
            }
        }))
        Queue.mainQueue().after(player.duration + 1.0, { [weak self] in
            if let self, self.player === player {
                self.stop()
            }
        })
        return true
    }

    func setVolume(_ volume: Float) {
        self.player?.volume = volume
    }

    func stop() {
        self.player?.stop()
        self.player = nil
        self.sessionDisposable.set(nil)
    }

    /// Mono 16-bit samples as a WAV file.
    private static func wave(samples: Data, sampleRate: Double) -> Data {
        func bytes(_ value: UInt32, count: Int = 4) -> [UInt8] {
            return (0 ..< count).map { UInt8(truncatingIfNeeded: value >> UInt32($0 * 8)) }
        }
        let rate = UInt32(sampleRate)
        var result = Data("RIFF".utf8)
        result.append(contentsOf: bytes(UInt32(36 + samples.count)))
        result.append(contentsOf: Array("WAVEfmt ".utf8))
        result.append(contentsOf: bytes(16))
        // PCM, one channel.
        result.append(contentsOf: bytes(1, count: 2))
        result.append(contentsOf: bytes(1, count: 2))
        result.append(contentsOf: bytes(rate))
        result.append(contentsOf: bytes(rate * 2))
        result.append(contentsOf: bytes(2, count: 2))
        result.append(contentsOf: bytes(16, count: 2))
        result.append(contentsOf: Array("data".utf8))
        result.append(contentsOf: bytes(UInt32(samples.count)))
        result.append(samples)
        return result
    }
}
