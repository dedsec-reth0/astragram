import Foundation

/// The month a user registered in, as Telegram sends it with a new chat (`PeerStatusSettings.registrationDate`,
/// "MM.YYYY"); nil when it was not sent or reads as something else.
public struct AstraRegistrationMonth: Equatable {
    /// 1...12
    public let month: Int32
    public let year: Int32

    public init?(_ value: String?) {
        let components = (value ?? "").components(separatedBy: ".")
        guard components.count == 2, let month = Int32(components[0]), let year = Int32(components[1]), (1 ... 12).contains(month), year >= 2013 else {
            return nil
        }
        self.month = month
        self.year = year
    }
}
