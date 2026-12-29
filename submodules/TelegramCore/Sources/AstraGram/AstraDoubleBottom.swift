import Foundation

/// AstraGram: a message with a second bottom. The text everybody sees stays as written, and another one rides at its end
/// in characters that no app draws (variation selectors, as those that follow an emoji). AstraGram reads it back when
/// the message is held.
///
/// This hides a text from whoever looks at the screen or uses the regular Telegram app. It is no encryption: anybody who
/// knows the format, Telegram's servers included, can read it, and the app's own texts must not say otherwise.
///
/// A byte is one character, U+E0100...U+E01EF; the 17 values those do not reach take two (the last one, then the rest).
/// The bytes: format, a random byte the others are scrambled with, two of a checksum, then the text.
public enum AstraDoubleBottom {
    /// Telegram's limit of a message, in UTF-16 units.
    private static let maxMessageLength = 4096
    private static let firstCarrier: UInt32 = 0xE0100
    private static let lastValue: UInt8 = 0xEF

    private enum Format: UInt8 {
        case utf8 = 1
        /// One byte per Cyrillic letter instead of two, so twice as much Russian fits.
        case cyrillic = 2
    }

    /// `secret` as the invisible end of a message; nil for an empty text.
    public static func tail(secret: String, salt: UInt8 = UInt8.random(in: 0 ... UInt8.max)) -> String? {
        let secret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !secret.isEmpty else {
            return nil
        }
        let format: Format
        let text: [UInt8]
        // Only when it comes back the same: some of the characters are replaced by ones that look alike.
        if let data = secret.data(using: .windowsCP1251, allowLossyConversion: false), String(data: data, encoding: .windowsCP1251) == secret {
            format = .cyrillic
            text = Array(data)
        } else {
            format = .utf8
            text = Array(secret.utf8)
        }
        let sum = checksum(text)
        let body = scrambled([UInt8(sum >> 8), UInt8(sum & 0xFF)] + text, salt: salt)

        var scalars = String.UnicodeScalarView()
        for byte in [format.rawValue, salt] + body {
            if byte >= lastValue {
                scalars.append(carrier(lastValue))
                scalars.append(carrier(byte - lastValue))
            } else {
                scalars.append(carrier(byte))
            }
        }
        return String(scalars)
    }

    /// Whether a message of `cover` can carry `tail` too.
    public static func fits(cover: String, tail: String) -> Bool {
        return cover.utf16.count + tail.utf16.count <= maxMessageLength
    }

    /// The text under the second bottom of a message; nil for one without it.
    public static func secret(in text: String) -> String? {
        guard mayCarry(text) else {
            return nil
        }
        for run in runs(text) {
            if let secret = decoded(run) {
                return secret
            }
        }
        return nil
    }

    /// `text` as it looks, for copying: without the second bottom.
    public static func visible(_ text: String) -> String {
        guard self.secret(in: text) != nil else {
            return text
        }
        return String(String.UnicodeScalarView(text.unicodeScalars.filter { value(of: $0) == nil }))
    }

    /// Every message on screen is asked, so most are turned down by a look at the UTF-16 units alone.
    private static func mayCarry(_ text: String) -> Bool {
        return text.utf16.contains(0xDB40)
    }

    private static func carrier(_ value: UInt8) -> UnicodeScalar {
        return UnicodeScalar(firstCarrier + UInt32(value)) ?? " "
    }

    private static func value(of scalar: UnicodeScalar) -> UInt8? {
        guard scalar.value >= firstCarrier, scalar.value <= firstCarrier + UInt32(lastValue) else {
            return nil
        }
        return UInt8(scalar.value - firstCarrier)
    }

    /// The invisible characters that stand together. An edited message may have them in the middle.
    private static func runs(_ text: String) -> [[UInt8]] {
        var result: [[UInt8]] = []
        var current: [UInt8] = []
        for scalar in text.unicodeScalars {
            if let value = value(of: scalar) {
                current.append(value)
            } else if !current.isEmpty {
                result.append(current)
                current = []
            }
        }
        if !current.isEmpty {
            result.append(current)
        }
        return result
    }

    private static func decoded(_ values: [UInt8]) -> String? {
        var bytes: [UInt8] = []
        var index = 0
        while index < values.count {
            if values[index] == lastValue {
                index += 1
                guard index < values.count, values[index] <= UInt8.max - lastValue else {
                    return nil
                }
                bytes.append(lastValue + values[index])
            } else {
                bytes.append(values[index])
            }
            index += 1
        }
        guard bytes.count > 4, let format = Format(rawValue: bytes[0]) else {
            return nil
        }
        let body = scrambled(Array(bytes[2...]), salt: bytes[1])
        let text = Array(body[2...])
        guard checksum(text) == UInt16(body[0]) << 8 | UInt16(body[1]) else {
            return nil
        }
        switch format {
        case .utf8:
            return String(bytes: text, encoding: .utf8)
        case .cyrillic:
            return String(bytes: text, encoding: .windowsCP1251)
        }
    }

    /// Its own inverse. Keeps equal texts from looking equal; no protection (see above).
    private static func scrambled(_ bytes: [UInt8], salt: UInt8) -> [UInt8] {
        var state = UInt32(salt) &* 0x01000193 ^ 0x811C9DC5
        return bytes.map { byte in
            state ^= state << 13
            state ^= state >> 17
            state ^= state << 5
            return byte ^ UInt8(truncatingIfNeeded: state >> 11)
        }
    }

    /// CRC-16/CCITT.
    private static func checksum(_ bytes: [UInt8]) -> UInt16 {
        var result: UInt16 = 0xFFFF
        for byte in bytes {
            result ^= UInt16(byte) << 8
            for _ in 0 ..< 8 {
                result = result & 0x8000 != 0 ? (result << 1) ^ 0x1021 : result << 1
            }
        }
        return result
    }
}
