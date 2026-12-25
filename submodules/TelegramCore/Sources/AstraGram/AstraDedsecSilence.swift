import Foundation
import Postbox
import SwiftSignalKit

/// DEDSEC silence: one switch that turns off notifications and sounds of every group and channel.
///
/// It uses Telegram's own notification categories (Settings → Notifications → Groups / Channels), synchronized with the
/// server, so new groups and channels are silent too, and a chat with its own exception (notifications turned on in its
/// profile) keeps notifying.
///
/// What the two categories were before is kept per account while the silence is on: that also tells which accounts were
/// silenced already, so an account added later is silenced once, and turning the silence off puts back the user's own
/// choice.
public enum AstraDedsecSilence {
    private static let migratedKey = "astragram.dedsecSilence.remembersPrevious"

    private static func previousKey(_ accountPeerId: PeerId) -> String {
        return "astragram.dedsecSilence.previous.\(accountPeerId.toInt64())"
    }

    /// Whether the two categories (groups, channels) notify after the switch is `silent`, and what is to be remembered.
    /// `isLegacy`: the silence was turned on by a build that remembered nothing and turned both on again afterwards.
    static func update(current: [Bool], previous: [Bool]?, silent: Bool, isLegacy: Bool) -> (current: [Bool], previous: [Bool]?) {
        if silent {
            if previous != nil {
                return (current, previous)
            }
            return ([false, false], isLegacy && current == [false, false] ? [true, true] : current)
        }
        return (previous ?? current, nil)
    }

    /// Brings every account in line with the switch. Called on the main queue whenever the accounts or the switch change;
    /// an account that is in line already is left alone.
    public static func sync(accounts: [Account], silent: Bool) {
        if accounts.isEmpty {
            return
        }
        let isLegacy = silent && !UserDefaults.standard.bool(forKey: AstraDedsecSilence.migratedKey)
        UserDefaults.standard.set(true, forKey: AstraDedsecSilence.migratedKey)
        for account in accounts {
            let _ = AstraDedsecSilence.apply(account: account, silent: silent, isLegacy: isLegacy).start()
        }
    }

    private static func apply(account: Account, silent: Bool, isLegacy: Bool) -> Signal<Void, NoError> {
        // An account that has just logged in has no settings yet: changing the defaults would send those to the server
        // in place of the user's.
        return account.postbox.preferencesView(keys: [PreferencesKeys.globalNotifications])
        |> filter { view in
            return view.values[PreferencesKeys.globalNotifications]?.get(GlobalNotificationSettings.self) != nil
        }
        |> take(1)
        |> mapToSignal { _ -> Signal<Void, NoError> in
            return account.postbox.transaction { transaction -> Void in
                // The switch may have been changed again while this waited; that change does its own update.
                guard AstraGramSettings.current.dedsecSilence == silent, let stored = transaction.getPreferencesEntry(key: PreferencesKeys.globalNotifications)?.get(GlobalNotificationSettings.self) else {
                    return
                }
                let key = AstraDedsecSilence.previousKey(account.peerId)
                var settings = stored.effective
                let current = [settings.groupChats.enabled, settings.channels.enabled]
                var previous = UserDefaults.standard.array(forKey: key) as? [Bool]
                if previous?.count != 2 {
                    previous = nil
                }
                let updated = AstraDedsecSilence.update(current: current, previous: previous, silent: silent, isLegacy: isLegacy)
                if updated.previous != previous {
                    if let value = updated.previous {
                        UserDefaults.standard.set(value, forKey: key)
                    } else {
                        UserDefaults.standard.removeObject(forKey: key)
                    }
                }
                if updated.current != current {
                    settings.groupChats.enabled = updated.current[0]
                    settings.channels.enabled = updated.current[1]
                    transaction.updatePreferencesEntry(key: PreferencesKeys.globalNotifications, { _ in
                        return PreferencesEntry(GlobalNotificationSettings(toBeSynchronized: settings, remote: stored.remote))
                    })
                    transaction.globalNotificationSettingsUpdated()
                }
            }
        }
    }
}
