import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext
import AppBundle

/// AstraGram: Telegram's gift catalog as AstraGram shows it. Telegram drops the seasonal gifts it sold for a few days
/// (the Christmas tree, the holiday bears) from its catalog and leaves many gifts without a name; here the dropped ones
/// are back, with their own numbers and the animations shipped with the app (`AstraGift<number>.tgs`), and every gift
/// has a name. Only visual gifts use it: Telegram's own screens keep Telegram's catalog.
enum AstraGiftCatalog {
    /// The gifts Telegram no longer lists, newest first; each cost 50 stars and was not limited.
    private static let dropped: [(id: Int64, title: String)] = [
        (5992502615223568003, "Bear Zombie"),
        (6046178578163303744, "Bear Terrorist"),
        (5974210632977745012, "Football Bear"),
        (6026193266406327981, "May Bear"),
        (5969796561943660080, "Easter Bear"),
        (5935895822435615975, "Clown Bear"),
        (5893356958802511476, "Irish Bear"),
        (5866352046986232958, "Pink Bear"),
        (5800655655995968830, "Polar Bear"),
        (5801108895304779062, "I love you"),
        (5956217000635139069, "New Year's Bear"),
        (5922558454332916696, "Christmas Tree")
    ]

    /// The limited gifts Telegram has given neither a name nor unique versions yet.
    private static let unnamed: [Int64: String] = [
        5933770397739647689: "Roses",
        5834918435477259676: "Sandcastle",
        5773791997064119815: "Easter Cake",
        5807641025165919973: "1 May",
        5830323722413671504: "Red Star",
        5832325860073407546: "Dove of Peace",
        5897607679345427347: "Ice Cream Scoops",
        5832371318007268701: "Coconut",
        5776227780391864916: "Coffin",
        5884080014126745057: "Case",
        5775955135867913556: "Gravestone",
        6003477390536213997: "Durov's Figurine",
        6001229799790478558: "Durov's Boots",
        6001425315291727333: "Durov's Coat"
    ]

    /// The gifts Telegram always sells have no name either: by the emoji of their sticker.
    private static let namesByEmoji: [Character: String] = ["\u{1F9F8}": "Teddy Bear", "\u{1F49D}": "Love Heart", "\u{1F381}": "Gift Box", "\u{1F339}": "Red Rose", "\u{1F382}": "Birthday Cake", "\u{1F490}": "Bouquet", "\u{1F680}": "Rocket", "\u{1F37E}": "Champagne", "\u{1F3C6}": "Trophy", "\u{1F48D}": "Diamond Ring", "\u{1F48E}": "Gem"]

    private static let droppedGifts: [StarGift.Gift] = AstraGiftCatalog.dropped.compactMap { id, title -> StarGift.Gift? in
        guard let path = getAppBundle().path(forResource: "AstraGift\(id)", ofType: "tgs") else {
            return nil
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int64
        let file = TelegramMediaFile(
            fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: id),
            partialReference: nil,
            resource: LocalFileReferenceMediaResource(localFilePath: path, randomId: id, size: size),
            previewRepresentations: [],
            videoThumbnails: [],
            immediateThumbnailData: nil,
            mimeType: "application/x-tgsticker",
            size: size,
            attributes: [
                .FileName(fileName: "sticker.tgs"),
                .Sticker(displayText: "\u{1F381}", packReference: nil, maskData: nil),
                .ImageSize(size: PixelDimensions(width: 512, height: 512))
            ],
            alternativeRepresentations: []
        )
        return StarGift.Gift(id: id, title: title, file: file, price: 50, convertStars: 0, availability: nil, soldOut: nil, flags: [], upgradeStars: nil, releasedBy: nil, perUserLimit: nil, lockedUntilDate: nil, auctionSlug: nil, auctionGiftsPerRound: nil, auctionStartDate: nil, upgradeVariantsCount: nil, background: nil)
    }

    /// Whether Telegram is known to have no unique versions of the gift: it always sells it, has dropped it, or has
    /// not even named it.
    static func hasNoUniqueVersions(_ gift: StarGift.Gift) -> Bool {
        return gift.upgradeStars == nil && (gift.availability == nil || gift.title == nil || AstraGiftCatalog.unnamed[gift.id] != nil)
    }

    private static func name(_ gift: StarGift.Gift) -> String? {
        if let name = AstraGiftCatalog.unnamed[gift.id] {
            return name
        }
        for attribute in gift.file.attributes {
            if case let .Sticker(displayText, _, _) = attribute, let name = displayText.first.flatMap({ AstraGiftCatalog.namesByEmoji[$0] }) {
                return name
            } else if case let .CustomEmoji(_, _, alt, _) = attribute, let name = alt.first.flatMap({ AstraGiftCatalog.namesByEmoji[$0] }) {
                return name
            }
        }
        return nil
    }

    private static func named(_ gift: StarGift.Gift) -> StarGift.Gift {
        guard gift.title == nil, let name = AstraGiftCatalog.name(gift) else {
            return gift
        }
        return StarGift.Gift(id: gift.id, title: name, file: gift.file, price: gift.price, convertStars: gift.convertStars, availability: gift.availability, soldOut: gift.soldOut, flags: gift.flags, upgradeStars: gift.upgradeStars, releasedBy: gift.releasedBy, perUserLimit: gift.perUserLimit, lockedUntilDate: gift.lockedUntilDate, auctionSlug: gift.auctionSlug, auctionGiftsPerRound: gift.auctionGiftsPerRound, auctionStartDate: gift.auctionStartDate, upgradeVariantsCount: gift.upgradeVariantsCount, background: gift.background)
    }

    /// Telegram's catalog with names, then the gifts missing from it; nil until Telegram's has loaded.
    static func gifts(context: AccountContext) -> Signal<[StarGift]?, NoError> {
        return context.engine.payments.cachedStarGifts()
        |> map { gifts -> [StarGift]? in
            guard let gifts else {
                return nil
            }
            var ids = Set<Int64>()
            var result: [StarGift] = []
            for item in gifts {
                if case let .generic(gift) = item {
                    ids.insert(gift.id)
                    result.append(.generic(AstraGiftCatalog.named(gift)))
                } else {
                    result.append(item)
                }
            }
            // An empty catalog is one that has not loaded.
            if !ids.isEmpty {
                result.append(contentsOf: AstraGiftCatalog.droppedGifts.filter { !ids.contains($0.id) }.map { .generic($0) })
            }
            return result
        }
    }
}
