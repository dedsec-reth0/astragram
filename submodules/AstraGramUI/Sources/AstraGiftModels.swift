import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext
import GZip

/// AstraGram: the models of a gift Telegram has no unique versions of. An upgrade of a unique gift changes the gift
/// itself, not only what is behind it; these are the gift's own animation in other colours, made on the device and kept
/// in its caches. Every device makes the same ones, so the model's name is enough for all of them to draw one look.
enum AstraGiftModels {
    struct Variant {
        let name: String
        let permille: Int32
        let hue: Double
        let saturation: Double
        /// Above 1 darker, below 1 lighter.
        let gamma: Double
        /// Colours the greys (the outlines, the white fur) too.
        let includesGreys: Bool
    }

    /// The gift as it is.
    static let ownName = "Classic"
    static let ownPermille: Int32 = 200

    /// The names are stored with upgraded gifts: a changed name or colour changes the gifts people already have.
    static let variants: [Variant] = [
        Variant(name: "Rose", permille: 120, hue: 0.92, saturation: 0.7, gamma: 0.8, includesGreys: false),
        Variant(name: "Aqua", permille: 120, hue: 0.50, saturation: 0.7, gamma: 0.9, includesGreys: false),
        Variant(name: "Lime", permille: 110, hue: 0.25, saturation: 0.75, gamma: 0.9, includesGreys: false),
        Variant(name: "Sunset", permille: 100, hue: 0.05, saturation: 0.9, gamma: 0.95, includesGreys: false),
        Variant(name: "Sapphire", permille: 90, hue: 0.60, saturation: 0.8, gamma: 1.0, includesGreys: false),
        Variant(name: "Emerald", permille: 80, hue: 0.40, saturation: 0.75, gamma: 1.0, includesGreys: false),
        Variant(name: "Ruby", permille: 70, hue: 0.98, saturation: 0.85, gamma: 1.0, includesGreys: false),
        Variant(name: "Amethyst", permille: 50, hue: 0.76, saturation: 0.65, gamma: 1.0, includesGreys: false),
        Variant(name: "Silver", permille: 30, hue: 0.60, saturation: 0.08, gamma: 0.8, includesGreys: true),
        Variant(name: "Gold", permille: 20, hue: 0.125, saturation: 0.9, gamma: 0.75, includesGreys: true),
        Variant(name: "Onyx", permille: 10, hue: 0.70, saturation: 0.12, gamma: 1.9, includesGreys: true)
    ]

    private static let queue = Queue(name: "AstraGiftModels", qos: .userInitiated)

    /// The models of `gift`, its own first. Those not made yet have the gift's own animation until they are; with
    /// `waits` nothing comes before they are made, or have failed to be.
    static func models(context: AccountContext, gift: StarGift.Gift, waits: Bool) -> Signal<[StarGift.UniqueGift.Attribute], NoError> {
        func attributes(_ files: [String: TelegramMediaFile]) -> [StarGift.UniqueGift.Attribute] {
            return [.model(name: AstraGiftModels.ownName, file: gift.file, rarity: .permille(AstraGiftModels.ownPermille), crafted: false)] + AstraGiftModels.variants.map { variant in
                return .model(name: variant.name, file: files[variant.name] ?? gift.file, rarity: .permille(variant.permille), crafted: false)
            }
        }
        return Signal { subscriber in
            let stored = AstraGiftModels.stored(gift: gift)
            if stored.count == AstraGiftModels.variants.count {
                subscriber.putNext(attributes(stored))
                subscriber.putCompletion()
                return EmptyDisposable
            }
            if !waits {
                subscriber.putNext(attributes([:]))
            }
            let made = AstraGiftModels.animation(context: context, file: gift.file)
            |> deliverOn(AstraGiftModels.queue)
            |> map { data -> [String: TelegramMediaFile] in
                // Another request may have made them meanwhile.
                let stored = AstraGiftModels.stored(gift: gift)
                if stored.count == AstraGiftModels.variants.count {
                    return stored
                }
                if let data {
                    AstraGiftModels.make(gift: gift, data: data)
                }
                return AstraGiftModels.stored(gift: gift)
            }
            return made.start(next: { files in
                if waits || !files.isEmpty {
                    subscriber.putNext(attributes(files))
                }
                subscriber.putCompletion()
            })
        }
    }

    /// The gift's animation, unpacked by the caller; nil when it could not be loaded.
    private static func animation(context: AccountContext, file: TelegramMediaFile) -> Signal<Data?, NoError> {
        if let resource = file.resource as? LocalFileReferenceMediaResource {
            return .single(try? Data(contentsOf: URL(fileURLWithPath: resource.localFilePath)))
        }
        return Signal { subscriber in
            let fetch = freeMediaFileResourceInteractiveFetched(account: context.account, userLocation: .other, fileReference: stickerPackFileReference(file), resource: file.resource).start()
            let data = (context.engine.resources.data(resource: EngineMediaResource(file.resource))
            |> filter { $0.isComplete }
            |> take(1)
            |> map { $0.read() }
            |> timeout(20.0, queue: AstraGiftModels.queue, alternate: .single(nil))).start(next: { data in
                subscriber.putNext(data)
                subscriber.putCompletion()
            })
            return ActionDisposable {
                fetch.dispose()
                data.dispose()
            }
        }
    }

    // MARK: Files

    private static let directory: String? = {
        guard let caches = NSSearchPathForDirectoriesInDomains(.cachesDirectory, .userDomainMask, true).first else {
            return nil
        }
        let path = caches + "/astra-gift-models"
        try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return path
    }()

    private static func path(gift: StarGift.Gift, variant: Variant) -> String? {
        return AstraGiftModels.directory.map { "\($0)/\(gift.id)-\(variant.name).tgs" }
    }

    private static func stored(gift: StarGift.Gift) -> [String: TelegramMediaFile] {
        var result: [String: TelegramMediaFile] = [:]
        for (index, variant) in AstraGiftModels.variants.enumerated() {
            guard let path = AstraGiftModels.path(gift: gift, variant: variant), let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber, size.int64Value > 0 else {
                continue
            }
            // An ID of the file's own, the same at every launch.
            let id = gift.id &* 31 &+ Int64(index + 1)
            result[variant.name] = TelegramMediaFile(
                fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: id),
                partialReference: nil,
                resource: LocalFileReferenceMediaResource(localFilePath: path, randomId: id, size: size.int64Value),
                previewRepresentations: [],
                videoThumbnails: [],
                immediateThumbnailData: nil,
                mimeType: "application/x-tgsticker",
                size: size.int64Value,
                attributes: [
                    .FileName(fileName: "sticker.tgs"),
                    .Sticker(displayText: "\u{1F381}", packReference: nil, maskData: nil),
                    .ImageSize(size: PixelDimensions(width: 512, height: 512))
                ],
                alternativeRepresentations: []
            )
        }
        return result
    }

    private static func make(gift: StarGift.Gift, data: Data) {
        let bytes = [UInt8](TGGUnzipData(data, 8 * 1024 * 1024) ?? data)
        var parser = AstraLottieColors(bytes: bytes)
        guard let colors = parser.colors(), !colors.isEmpty else {
            return
        }
        for variant in AstraGiftModels.variants {
            guard let path = AstraGiftModels.path(gift: gift, variant: variant) else {
                continue
            }
            var result: [UInt8] = []
            result.reserveCapacity(bytes.count + colors.count * 8)
            var position = 0
            for color in colors {
                let (red, green, blue) = AstraGiftModels.recolored(color, variant: variant)
                result.append(contentsOf: bytes[position ..< color.range.lowerBound])
                result.append(contentsOf: "\(AstraGiftModels.number(red)),\(AstraGiftModels.number(green)),\(AstraGiftModels.number(blue))".utf8)
                position = color.range.upperBound
            }
            result.append(contentsOf: bytes[position...])
            try? TGGZipData(Data(result), -1.0).write(to: URL(fileURLWithPath: path), options: .atomic)
        }
    }

    /// Never in the exponent form or with a comma for the decimal point.
    private static func number(_ value: Double) -> String {
        let thousandths = Int((min(1.0, max(0.0, value)) * 1000.0).rounded())
        if thousandths >= 1000 {
            return "1"
        }
        let digits = "\(thousandths)"
        return "0." + String(repeating: "0", count: 3 - digits.count) + digits
    }

    private static func recolored(_ color: AstraLottieColors.Color, variant: Variant) -> (Double, Double, Double) {
        let high = max(color.red, color.green, color.blue)
        let low = min(color.red, color.green, color.blue)
        let chroma = high - low
        if !variant.includesGreys && chroma < 0.1 {
            return (color.red, color.green, color.blue)
        }
        let lightness = pow(min(1.0, max(0.0, (high + low) / 2.0)), variant.gamma)
        let saturation = variant.includesGreys ? variant.saturation : variant.saturation * min(1.0, chroma / 0.35)
        let c = (1.0 - abs(2.0 * lightness - 1.0)) * saturation
        func channel(_ shift: Double) -> Double {
            // The usual HSL ramp: full for a third of the circle, none for a third, a slope between them.
            var position = (variant.hue + shift).truncatingRemainder(dividingBy: 1.0)
            if position < 0.0 {
                position += 1.0
            }
            let ramp = min(1.0, max(0.0, 2.0 - abs(position * 6.0 - 2.0)))
            return lightness - c / 2.0 + c * ramp
        }
        return (channel(1.0 / 3.0), channel(0.0), channel(-1.0 / 3.0))
    }
}

/// The colours of a Lottie animation and where they stand in its text. The text around them is kept as it is: the
/// player reads an object's type before the rest of it, so the order of the keys matters, and Foundation's JSON does
/// not keep it.
private struct AstraLottieColors {
    struct Color {
        /// The three numbers with the commas between them.
        let range: Range<Int>
        let red: Double
        let green: Double
        let blue: Double
    }

    private indirect enum Value {
        case number(Double, Range<Int>)
        case string(String)
        case array([Value])
        case object([(key: String, value: Value)])
        case other

        subscript(_ key: String) -> Value? {
            if case let .object(items) = self {
                return items.first(where: { $0.key == key })?.value
            }
            return nil
        }
    }

    private struct Malformed: Error {
    }

    private let bytes: [UInt8]
    private var position = 0
    private var found: [Color] = []

    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    /// In the order of the text; nil when it is not JSON.
    mutating func colors() -> [Color]? {
        guard let root = try? self.value(depth: 0) else {
            return nil
        }
        self.collect(root)
        return self.found.sorted(by: { $0.range.lowerBound < $1.range.lowerBound })
    }

    private mutating func collect(_ value: Value) {
        switch value {
        case let .array(items):
            for item in items {
                self.collect(item)
            }
        case let .object(items):
            if case let .string(type)? = value["ty"] {
                if type == "fl" || type == "st" {
                    self.collectColors(value["c"]?["k"], count: 1, stops: false)
                } else if type == "gf" || type == "gs", let gradient = value["g"], case let .number(count, _)? = gradient["p"], count > 0.0, count < 1000.0 {
                    self.collectColors(gradient["k"]?["k"], count: Int(count), stops: true)
                }
            }
            for item in items {
                self.collect(item.value)
            }
        case .number, .string, .other:
            break
        }
    }

    /// `value` is the numbers themselves, or keyframes with the numbers under "s" (and "e" in older files). A gradient's
    /// are stops: a place and a colour each, with the opacity after all of them.
    private mutating func collectColors(_ value: Value?, count: Int, stops: Bool) {
        guard case let .array(items)? = value, let first = items.first else {
            return
        }
        guard case .number = first else {
            for item in items {
                self.collectColors(item["s"], count: count, stops: stops)
                self.collectColors(item["e"], count: count, stops: stops)
            }
            return
        }
        for index in 0 ..< count {
            let start = stops ? index * 4 + 1 : 0
            guard start + 2 < items.count, case let .number(red, redRange) = items[start], case let .number(green, _) = items[start + 1], case let .number(blue, blueRange) = items[start + 2] else {
                return
            }
            self.found.append(Color(range: redRange.lowerBound ..< blueRange.upperBound, red: red, green: green, blue: blue))
        }
    }

    // MARK: JSON

    private mutating func skipSpace() {
        while self.position < self.bytes.count, [0x20, 0x09, 0x0a, 0x0d].contains(self.bytes[self.position]) {
            self.position += 1
        }
    }

    private mutating func next() throws -> UInt8 {
        self.skipSpace()
        guard self.position < self.bytes.count else {
            throw Malformed()
        }
        return self.bytes[self.position]
    }

    private mutating func value(depth: Int) throws -> Value {
        guard depth < 200 else {
            throw Malformed()
        }
        switch try self.next() {
        case UInt8(ascii: "{"):
            self.position += 1
            var items: [(key: String, value: Value)] = []
            if try self.next() == UInt8(ascii: "}") {
                self.position += 1
                return .object(items)
            }
            while true {
                guard try self.next() == UInt8(ascii: "\"") else {
                    throw Malformed()
                }
                let key = try self.string()
                guard try self.next() == UInt8(ascii: ":") else {
                    throw Malformed()
                }
                self.position += 1
                items.append((key, try self.value(depth: depth + 1)))
                let separator = try self.next()
                self.position += 1
                if separator == UInt8(ascii: "}") {
                    return .object(items)
                }
                guard separator == UInt8(ascii: ",") else {
                    throw Malformed()
                }
            }
        case UInt8(ascii: "["):
            self.position += 1
            var items: [Value] = []
            if try self.next() == UInt8(ascii: "]") {
                self.position += 1
                return .array(items)
            }
            while true {
                items.append(try self.value(depth: depth + 1))
                let separator = try self.next()
                self.position += 1
                if separator == UInt8(ascii: "]") {
                    return .array(items)
                }
                guard separator == UInt8(ascii: ",") else {
                    throw Malformed()
                }
            }
        case UInt8(ascii: "\""):
            return .string(try self.string())
        default:
            // A number, true, false or null: up to what ends it.
            let start = self.position
            scan: while self.position < self.bytes.count {
                switch self.bytes[self.position] {
                case UInt8(ascii: ","), UInt8(ascii: "]"), UInt8(ascii: "}"), 0x20, 0x09, 0x0a, 0x0d:
                    break scan
                default:
                    self.position += 1
                }
            }
            guard self.position > start else {
                throw Malformed()
            }
            if let number = Double(String(decoding: self.bytes[start ..< self.position], as: UTF8.self)) {
                return .number(number, start ..< self.position)
            }
            return .other
        }
    }

    /// Escapes are left as they are: only plain keys and types are looked at.
    private mutating func string() throws -> String {
        self.position += 1
        let start = self.position
        while self.position < self.bytes.count {
            let byte = self.bytes[self.position]
            if byte == UInt8(ascii: "\\") {
                self.position += 2
            } else if byte == UInt8(ascii: "\"") {
                let result = String(decoding: self.bytes[start ..< self.position], as: UTF8.self)
                self.position += 1
                return result
            } else {
                self.position += 1
            }
        }
        throw Malformed()
    }
}
