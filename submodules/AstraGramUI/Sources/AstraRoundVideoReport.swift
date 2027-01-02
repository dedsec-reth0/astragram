import Foundation

/// What the last round video's recording cost the device, one line of numbers that the recorder leaves when a take ends
/// (`DualRoundVideoPipeline.logStats`), so that it can be sent without the log and the chats in it.
enum AstraRoundVideoReport {
    static var text: String? {
        guard let text = UserDefaults.standard.string(forKey: "astraRoundVideoReport"), !text.isEmpty else {
            return nil
        }
        return text
    }
}
