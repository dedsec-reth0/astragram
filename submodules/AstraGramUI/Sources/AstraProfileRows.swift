import Foundation
import UIKit
import TelegramCore
import TelegramPresentationData
import TelegramStringFormatting
import AccountContext

/// A row AstraGram adds to a profile: both profile screens (the old one and Telegram's Profile v2) draw these.
public struct AstraProfileRow {
    public let id: String
    public let label: String
    public let text: String
    public let action: (() -> Void)?
}

/// The streak, the awards, the Plus number, the ID, the data center and the registration month, in the order they stand.
public func astraProfileRows(context: AccountContext, presentationData: PresentationData, peer: EnginePeer, cachedData: CachedUserData?, isMyProfile: Bool) -> [AstraProfileRow] {
    var result: [AstraProfileRow] = []
    let strings = AstraStrings(presentationData.strings)
    let accountPeerId = context.account.peerId

    if case let .user(user) = peer, user.botInfo == nil {
        let isOwn = user.id == accountPeerId
        if !isOwn, !isMyProfile, user.id.namespace == Namespaces.Peer.CloudUser {
            let isRussian = presentationData.strings.baseLanguageCode.astraUsesRussianTexts
            let userId = user.id
            result.append(AstraProfileRow(id: "astragram.streak", label: isRussian ? "Огонёк" : "Streak", text: astraStreakSummary(AstraStreak.cached(accountPeerId: accountPeerId, peerId: userId), isRussian: isRussian), action: {
                astraOpenStreak(context: context, peerId: userId)
            }))
        }

        // The awards and the member tag the person drew on their profile, labelled visual where the settings ask for the mark.
        if !user.isScam, !user.isFake, isMyProfile || !isOwn {
            let drawn = AstraOwnProfile.drawn(peerId: user.id, accountPeerId: accountPeerId)
            if drawn.isChecked, !user.isVerified, let style = drawn.checkStyle.flatMap(AstraCheckStyle.init(rawValue:)) {
                // Who gave the badge, as Telegram says under a profile an organization verified.
                result.append(AstraProfileRow(id: "astragram.checkStyle", label: strings.visualBadgeLabel, text: strings.visualBadgeText(style, isOwn: isOwn), action: {
                    astraShowCheckCard(context: context, style: style, isOwn: isOwn)
                }))
            }
            // AstraGram Plus's personal number, and the mark of those who were here before Plus.
            if let plus = AstraPlus.look(peerId: user.id, accountPeerId: accountPeerId) {
                if let number = plus.number {
                    result.append(AstraProfileRow(id: "astragram.plus.number", label: strings.plusNumber, text: "№\(number)", action: {
                        UIPasteboard.general.string = "\(number)"
                        astraToast(context: context, strings.plusNumberCopied)
                    }))
                }
                if plus.isFirst == true {
                    result.append(AstraProfileRow(id: "astragram.plus.first", label: strings.plusFirstLabel, text: strings.plusFirst, action: {
                        astraToast(context: context, strings.plusFirstText)
                    }))
                }
            }
            var awards: [(award: AstraVisualAward?, name: String, text: String)] = []
            for award in AstraVisualAward.allCases {
                if let value = drawn.awards?[award.rawValue] {
                    awards.append((award, strings.awardName(award), strings.awardValue(award, value)))
                }
            }
            if let tag = drawn.tag {
                awards.append((nil, strings.ownProfileTag, tag))
            }
            for row in awards {
                result.append(AstraProfileRow(id: "astragram.award.\(row.award?.rawValue ?? "tag")", label: AstraOwnProfile.showsMark(isOwn: isOwn) ? strings.visualAwardLabel(row.name) : row.name, text: "\(row.text)\(AstraOwnProfile.markSuffix(isOwn: isOwn))", action: {
                    astraShowAwardCard(context: context, award: row.award, value: row.text, isOwn: isOwn)
                }))
            }
        }
    }

    if !isMyProfile {
        let rawId = peer.id.id._internalGetInt64Value()
        // The numeric ID (in the Bot API form), tap to copy.
        if AstraGramSettings.current.showPeerId {
            let apiId: Int64
            if peer.id.namespace == Namespaces.Peer.CloudChannel {
                apiId = -(1000000000000 + rawId)
            } else if peer.id.namespace == Namespaces.Peer.CloudGroup {
                apiId = -rawId
            } else {
                apiId = rawId
            }
            let idText = "\(apiId)"
            result.append(AstraProfileRow(id: "astragram.peerId", label: "ID", text: idText, action: {
                UIPasteboard.general.string = idText
                AstraHaptics.success()
            }))
        }
        // The data center that keeps the account (from the profile photo's location).
        if AstraGramSettings.current.showDataCenter, let resource = peer.largeProfileImage?.resource as? CloudPeerPhotoSizeMediaResource {
            let dc = resource.datacenterId
            let place: String
            switch dc {
            case 1, 3:
                place = " · Miami"
            case 2, 4:
                place = " · Amsterdam"
            case 5:
                place = " · Singapore"
            default:
                place = ""
            }
            result.append(AstraProfileRow(id: "astragram.dc", label: "DC", text: "DC\(dc)\(place)", action: nil))
        }
        // The registration month Telegram sent for this user, else an approximate one, derived from the user ID.
        if AstraGramSettings.current.showRegistrationDate, peer.id.namespace == Namespaces.Peer.CloudUser {
            let telegramText = AstraRegistrationMonth(cachedData?.peerStatusSettings?.registrationDate).map { value in
                return stringForMonth(strings: presentationData.strings, month: value.month - 1, ofYear: value.year - 1900)
            }
            if let text = telegramText ?? astraApproximateRegistrationDate(userId: rawId) {
                result.append(AstraProfileRow(id: "astragram.registration", label: strings.registrationDate, text: text, action: nil))
            }
        }
    }
    return result
}
