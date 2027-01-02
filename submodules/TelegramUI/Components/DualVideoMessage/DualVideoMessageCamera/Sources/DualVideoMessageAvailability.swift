import Foundation
import AccountContext
import TelegramCore
import TelegramUIPreferences

/// Whether the video message button records a dual round video: Debug Settings ▸ "Video Messages v2 (Dual)" on, no
/// server killswitch (any value turns it off), and iOS 17 or later (the recording screen's APIs).
public enum DualVideoMessageAvailability {
    public static let killswitchKey = "ios_killswitch_disable_dual_video_messages"

    public static func isRecordingEnabled(isSwitchOn: Bool, killswitchValue: Any?, isIOS17OrLater: Bool) -> Bool {
        return isSwitchOn && killswitchValue == nil && isIOS17OrLater
    }

    public static func isRecordingEnabled(context: AccountContext) -> Bool {
        var isIOS17OrLater = false
        if #available(iOS 17.0, *) {
            isIOS17OrLater = true
        }
        return self.isRecordingEnabled(
            // AstraGram: the settings' switch, and not after a take that the phone could not show (`DualRoundVideoHealth`):
            // Telegram's recorder before this one records then, until the app is opened anew.
            isSwitchOn: context.sharedContext.immediateExperimentalUISettings.dualVideoMessages && AstraGramSettings.current.newRoundVideoRecorder && !DualRoundVideoHealth.hasFailed,
            killswitchValue: context.getAppConfigValue(self.killswitchKey),
            isIOS17OrLater: isIOS17OrLater
        )
    }
}
