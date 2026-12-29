import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import AccountContext
import ProfileModel
import AstraGramUI

/// The gifts on orbits around a peer's avatar (slice 8a, P §0, §1.1): its pinned collectibles, without the one it wears
/// as its emoji status, up to `stargifts_pinned_to_top_limit` (6), as its gifts context and its status change. Shared by
/// the profile (`ProfileScreen`) and Settings v2 (`SettingsScreen`); a move out of the profile's subscription.
func profileOrbitGiftsSignal(context: AccountContext, giftsContext: ProfileGiftsContext, peerId: EnginePeer.Id) -> Signal<[ProfileGiftOrbitsView.Gift], NoError> {
    let limit = (context.currentAppConfiguration.with({ $0 }).data?["stargifts_pinned_to_top_limit"] as? Double).map { Int($0) } ?? 6
    // The gift the peer wears as its emoji status leaves the orbits (a user's or a channel's, P §5 #6).
    let worn = context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
    |> map { peer -> Int64? in
        if case let .starGift(id, _, _, _, _, _, _, _, _) = peer?.emojiStatus?.content {
            return id
        }
        return nil
    }
    |> distinctUntilChanged
    return combineLatest(queue: Queue.mainQueue(), astraVisualGiftsState(context: context, peerId: peerId, state: giftsContext.state), worn)
    |> map { state, wornId -> [ProfileGiftOrbitsView.Gift] in
        var details: [String: ProfileGiftOrbitsView.Gift] = [:]
        var candidates: [ProfileOrbitGiftCandidate] = []
        // AstraGram: the AstraGram gifts the profile shows orbit too, pinned or not, as on the usual profile: the pinned
        // ones (Telegram's as well) come first.
        let items = state.gifts.filter { $0.pinnedToTop } + state.gifts.filter { !$0.pinnedToTop }
        for item in items {
            let isShownAstraGift = item.astraIsVisual && item.savedToProfile
            if isShownAstraGift, case let .generic(gift) = item.gift {
                let id = profileAstraOrbitGiftId(item)
                candidates.append(ProfileOrbitGiftCandidate(id: id, isPinned: true, uniqueId: 0))
                details[id] = ProfileGiftOrbitsView.Gift(id: id, title: gift.title ?? "", number: 0, model: gift.file, pattern: nil, color: gift.background.map { UIColor(rgb: UInt32(bitPattern: $0.centerColor)) } ?? UIColor.white)
                continue
            }
            guard case let .unique(gift) = item.gift else {
                candidates.append(ProfileOrbitGiftCandidate(id: "", isPinned: item.pinnedToTop, uniqueId: nil))
                continue
            }
            var model: TelegramMediaFile?
            var pattern: TelegramMediaFile?
            var color = UIColor.white
            for attribute in gift.attributes {
                switch attribute {
                case let .model(_, file, _, _):
                    model = file
                case let .pattern(_, file, _):
                    pattern = file
                case let .backdrop(_, _, innerColor, _, _, _, _):
                    color = UIColor(rgb: UInt32(bitPattern: innerColor))
                default:
                    break
                }
            }
            guard let model else {
                continue
            }
            // AstraGram: an AstraGram gift has no slug.
            let id = item.astraIsVisual ? profileAstraOrbitGiftId(item) : gift.slug
            candidates.append(ProfileOrbitGiftCandidate(id: id, isPinned: item.astraIsVisual ? isShownAstraGift : item.pinnedToTop, uniqueId: gift.id))
            details[id] = ProfileGiftOrbitsView.Gift(id: id, title: gift.title, number: gift.number, model: model, pattern: pattern, color: color)
        }
        return profileOrbitGifts(candidates, wornGiftId: wornId, limit: limit).compactMap { details[$0] }
    }
}

/// AstraGram: how an orbit names an AstraGram gift, which has no slug; a colon is in no slug of Telegram's.
func profileAstraOrbitGiftId(_ item: ProfileGiftsContext.State.StarGift) -> String {
    return "astra:" + item.astraItemId
}

/// AstraGram: the AstraGram gift an orbit's name stands for.
func profileAstraOrbitGift(context: AccountContext, giftsContext: ProfileGiftsContext, peerId: EnginePeer.Id, id: String) -> Signal<ProfileGiftsContext.State.StarGift, NoError> {
    return astraVisualGiftsState(context: context, peerId: peerId, state: giftsContext.state)
    |> mapToSignal { state -> Signal<ProfileGiftsContext.State.StarGift, NoError> in
        if let item = state.gifts.first(where: { $0.astraIsVisual && profileAstraOrbitGiftId($0) == id }) {
            return .single(item)
        }
        return .never()
    }
    |> take(1)
}
