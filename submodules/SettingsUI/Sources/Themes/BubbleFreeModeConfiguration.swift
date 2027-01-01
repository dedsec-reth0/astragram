import Foundation

/// Whether the bubble-free mode's settings (Appearance's message style switch, Text Size's New York choice) are offered.
/// Telegram turns the mode on for accounts gradually, from its server; it is complete in this version, so AstraGram
/// offers it to everybody, whatever the server's `ios_bubble_free_mode` says.
let isBubbleFreeModeAvailable: Bool = true

/// Whether one of the bubble-free mode's settings is shown: where the mode is available, and wherever the setting is
/// already in use (bubbles off, New York chosen), so that it can be turned back.
func showsBubbleFreeModeSetting(isBubbleFreeModeAvailable: Bool, isInUse: Bool) -> Bool {
    return isBubbleFreeModeAvailable || isInUse
}
