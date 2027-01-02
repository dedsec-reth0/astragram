import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramUIPreferences
import CallScreen
import CallVideoFilter

/// The video layer's log lines (the upscaler's sessions, a screen share's `screen share timing`) go to the app log as
/// `[CallVideoSR] …`.
func installCallVideoFilterLog() {
    if PrivateCallVideoLayer.log == nil {
        PrivateCallVideoLayer.log = { line in
            Logger.shared.log("CallVideoSR", line)
        }
    }
}

/// Call video's filter from the server's keys (`ios_call_video_sharpening`, `ios_call_video_super_resolution`) and
/// Debug Settings' overrides. Design: docs/superpowers/specs/2026-12-08-call-video-adaptive-sharpening-design.md.
/// AstraGram: `isSharperVideoOn` is the switch in AstraGram's settings; off, the upscaler is never used.
func callVideoFilterSettings(appConfigurationData: JSON?, experimental: ExperimentalUISettings, isEnergySaving: Bool, isSharperVideoOn: Bool = AstraGramSettings.current.sharperCallVideo) -> CallVideoFilterSettings {
    var settings = CallVideoFilterSettings.resolve(
        serverSharpening: appConfigurationData?["ios_call_video_sharpening"] as? Double,
        serverSuperResolution: appConfigurationData?["ios_call_video_super_resolution"] as? Double,
        sharpeningOverride: experimental.callVideoSharpeningOverride,
        superResolutionOverride: experimental.callVideoSuperResolutionOverride,
        strengthMultiplier: experimental.callVideoSharpeningStrength,
        isEnergySaving: isEnergySaving
    )
    if !isSharperVideoOn {
        settings.superResolution = false
    }
    return settings
}

/// The filter, following Debug Settings live (the server's keys are read once, by the caller).
func callVideoFilterSettingsSignal(sharedContext: SharedAccountContext, appConfigurationData: JSON?, isEnergySaving: Bool) -> Signal<CallVideoFilterSettings, NoError> {
    return combineLatest(
        sharedContext.accountManager.sharedData(keys: [ApplicationSpecificSharedDataKeys.experimentalUISettings]),
        AstraGramSettings.signal |> map { $0.sharperCallVideo } |> distinctUntilChanged
    )
    |> map { sharedData, isSharperVideoOn -> CallVideoFilterSettings in
        let experimental = sharedData.entries[ApplicationSpecificSharedDataKeys.experimentalUISettings]?.get(ExperimentalUISettings.self) ?? ExperimentalUISettings.defaultSettings
        return callVideoFilterSettings(appConfigurationData: appConfigurationData, experimental: experimental, isEnergySaving: isEnergySaving, isSharperVideoOn: isSharperVideoOn)
    }
    |> distinctUntilChanged
}
