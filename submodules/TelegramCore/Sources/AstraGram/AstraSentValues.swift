import Foundation
import Postbox

/// AstraGram: what this device last told the server of the account's rating, drawn profile and Local Premium look. The
/// server keeps one of each for all devices of the account, so a device tells only what was changed on it: sent again and
/// again, the old values of one device took the place of the new ones of another.
public enum AstraSentValues {
    public enum Kind: String, CaseIterable {
        case rating
        case profile
        case look
    }

    /// Not a value of any kind: nothing is equal to it.
    private static let unknown = "?"

    private static func takenKey(_ kind: Kind, _ accountPeerId: PeerId) -> String {
        return "astragram.serverValue.\(kind.rawValue).\(accountPeerId.toInt64())"
    }

    private static func checkKey(_ kind: Kind, _ accountPeerId: PeerId) -> String {
        return "astragram.serverValueCheck.\(kind.rawValue).\(accountPeerId.toInt64())"
    }

    /// Before the first change on this version: what there is counts as sent, and is sent once more only if the server
    /// has nothing. An empty `value` is none.
    static func prepare(_ kind: Kind, value: String, accountPeerId: PeerId) {
        guard UserDefaults.standard.string(forKey: AstraSentValues.takenKey(kind, accountPeerId)) == nil else {
            return
        }
        UserDefaults.standard.set(value, forKey: AstraSentValues.takenKey(kind, accountPeerId))
        if !value.isEmpty {
            UserDefaults.standard.set(true, forKey: AstraSentValues.checkKey(kind, accountPeerId))
        }
    }

    /// The same when what there is was not taken by the server yet.
    static func prepareUnknown(_ kind: Kind, accountPeerId: PeerId) {
        if UserDefaults.standard.string(forKey: AstraSentValues.takenKey(kind, accountPeerId)) == nil {
            UserDefaults.standard.set(AstraSentValues.unknown, forKey: AstraSentValues.takenKey(kind, accountPeerId))
        }
    }

    /// Whether `value` was changed on this device since the server took one from it. Asked right before sending: from then
    /// on, until an answer, what the server has is not known (an answer may be lost), so a value put back is sent too.
    static func isChanged(_ kind: Kind, value: String, accountPeerId: PeerId) -> Bool {
        AstraSentValues.prepare(kind, value: value, accountPeerId: accountPeerId)
        guard UserDefaults.standard.string(forKey: AstraSentValues.takenKey(kind, accountPeerId)) != value else {
            return false
        }
        UserDefaults.standard.set(AstraSentValues.unknown, forKey: AstraSentValues.takenKey(kind, accountPeerId))
        return true
    }

    static func noteTaken(_ kind: Kind, value: String, accountPeerId: PeerId) {
        UserDefaults.standard.set(value, forKey: AstraSentValues.takenKey(kind, accountPeerId))
        UserDefaults.standard.removeObject(forKey: AstraSentValues.checkKey(kind, accountPeerId))
    }

    /// A new connection of the account: the server may have deleted everything on the last disconnect.
    public static func noteConnected(accountPeerId: PeerId) {
        for kind in Kind.allCases {
            UserDefaults.standard.set(true, forKey: AstraSentValues.checkKey(kind, accountPeerId))
        }
    }

    /// The server's first answer after a new connection (or an update from 1.0.137). True when it has none of the account's
    /// and this device does: then this one's is to be sent.
    static func isLost(_ kind: Kind, value: String, isOnServer: Bool, accountPeerId: PeerId) -> Bool {
        AstraSentValues.prepare(kind, value: value, accountPeerId: accountPeerId)
        guard UserDefaults.standard.bool(forKey: AstraSentValues.checkKey(kind, accountPeerId)) else {
            return false
        }
        UserDefaults.standard.removeObject(forKey: AstraSentValues.checkKey(kind, accountPeerId))
        guard !isOnServer, !value.isEmpty else {
            return false
        }
        // Until the server takes it.
        UserDefaults.standard.set(AstraSentValues.unknown, forKey: AstraSentValues.takenKey(kind, accountPeerId))
        return true
    }
}
