import Foundation

/// AstraGram: the username a link to a person or a chat names, so that a pasted link finds them where people are picked;
/// nil when `query` is no such link (a link to a message, an invitation or a sticker set is left as it is).
public func astraUsernameInLink(_ query: String) -> String? {
    var text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let lowercased = text.lowercased()
    if lowercased.hasPrefix("tg://resolve?") {
        guard let domain = URLComponents(string: text)?.queryItems?.first(where: { $0.name.lowercased() == "domain" })?.value else {
            return nil
        }
        return astraValidUsername(domain)
    }
    for scheme in ["https://", "http://"] where lowercased.hasPrefix(scheme) {
        text = String(text.dropFirst(scheme.count))
    }
    if let end = text.firstIndex(where: { $0 == "?" || $0 == "#" }) {
        text = String(text[..<end])
    }
    let parts = text.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    guard let host = parts.first?.lowercased() else {
        return nil
    }
    if ["t.me", "www.t.me", "telegram.me", "telegram.dog"].contains(host) {
        return parts.count == 2 ? astraValidUsername(parts[1]) : nil
    }
    if parts.count == 1, host.hasSuffix(".t.me") {
        return astraValidUsername(String(parts[0].dropLast(".t.me".count)))
    }
    return nil
}

private func astraValidUsername(_ value: String) -> String? {
    let isAllowed = value.unicodeScalars.allSatisfy { scalar in
        return scalar.isASCII && (scalar.properties.isAlphabetic || (scalar.value >= 48 && scalar.value <= 57) || scalar == "_")
    }
    guard isAllowed, (4 ... 32).contains(value.count), let first = value.unicodeScalars.first, first.properties.isAlphabetic else {
        return nil
    }
    return value
}
