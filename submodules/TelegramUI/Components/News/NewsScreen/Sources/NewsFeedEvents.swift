import Foundation
import TelegramCore

/// An action on a News post, for `messages.reportFeedEvents`.
struct NewsFeedAction {
    let peerId: EnginePeer.Id
    let messageId: Int32
    let action: EngineFeedAction
    let surface: EngineFeedSurface
    let attribution: EngineFeedAttribution?
    /// When it happened, by the device's clock.
    let eventTime: Int32
}

/// AstraGram: News is built on the device from the user's own subscriptions, so what is opened in it is not reported to
/// the server (`messages.reportFeedEvents`): the actions end here.
final class NewsFeedEvents {
    func report(_ action: NewsFeedAction) {
    }

    func beginTimed(_ action: NewsFeedAction) {
    }

    func cover() {
    }

    func uncover() {
    }

    func end() {
    }
}
