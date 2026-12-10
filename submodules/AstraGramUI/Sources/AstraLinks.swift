import Foundation

/// AstraGram's public addresses, in one place.
public enum AstraLinks {
    public static let newsChannel = "https://t.me/astragram_news"

    public static func installPage(russian: Bool) -> String {
        return "https://dedsec-reth0.github.io/astragram/install/?lang=\(russian ? "ru" : "en")"
    }
}
