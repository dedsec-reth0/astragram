import CoreGraphics
import XCTest
@testable import ProfileModel

/// AstraGram's additions to the profile: the owner's places for the avatar and the texts, and the More menu's items.
final class ProfileAstraTests: XCTestCase {
    private let places = ProfileAstraPlaces(avatarShift: CGPoint(x: -120.0, y: 4.0), avatarSize: 104.0, isAvatarHidden: false, nameShift: CGPoint(x: 60.0, y: -90.0), nameScale: 0.9, statusShift: CGPoint(x: 55.0, y: -92.0), statusScale: 0.8)

    private func layout(_ places: ProfileAstraPlaces?) -> ProfileHeaderLayout {
        var input = ProfileHeaderLayoutInput(width: 402.0, rowCenterY: 86.0, sideInsetLeft: 0.0, sideInsetRight: 0.0, nameLineCount: 1, hasLevel: true, buttonCount: 4, cardRowHeights: [64.0], statusWidth: 150.0)
        input.astraPlaces = places
        return profileHeaderLayout(input)
    }

    private func collapse(_ places: ProfileAstraPlaces?, scroll: CGFloat, placement: CGFloat = 1.0) -> ProfileCollapse {
        let header = self.layout(places)
        var input = ProfileCollapseInput(scroll: scroll, rowCenterY: 86.0, header: header, bandMinX: 0.0, bandWidth: 402.0, nameLineCount: 1, nameRestCenter: CGPoint(x: 201.0, y: header.nameCenterY), island: CGRect(x: 153.7, y: 14.0, width: 94.7, height: 36.7), nameWidth: 200.0, titleNameWidth: 120.0, statusWidth: 150.0, titleStatusWidth: 97.0, titleMaxWidth: 180.0, titleRoomWidth: 266.0)
        input.astraPlacement = placement
        return profileCollapse(input)
    }

    func test_placesMoveOnlyTheAvatar_inTheLayout() {
        let usual = self.layout(nil)
        let placed = self.layout(self.places)
        XCTAssertEqual(placed.avatarFrame, CGRect(x: 29.0, y: 88.0, width: 104.0, height: 104.0))
        XCTAssertEqual(placed.nameCenterY, usual.nameCenterY)
        XCTAssertEqual(placed.buttonFrames, usual.buttonFrames)
        XCTAssertEqual(placed.cardFrame, usual.cardFrame)
        XCTAssertEqual(placed.contentBottom, usual.contentBottom)
    }

    func test_atRest_textsStandWhereTheOwnerPutThem() {
        let usual = self.collapse(nil, scroll: 0.0)
        let placed = self.collapse(self.places, scroll: 0.0)
        XCTAssertEqual(placed.nameCenter.x - usual.nameCenter.x, 60.0, accuracy: 0.01)
        XCTAssertEqual(placed.nameCenter.y - usual.nameCenter.y, -90.0, accuracy: 0.01)
        XCTAssertEqual(placed.nameScale, usual.nameScale * 0.9, accuracy: 0.001)
        XCTAssertEqual(placed.statusCenter.x - usual.statusCenter.x, 55.0, accuracy: 0.01)
        XCTAssertEqual(placed.statusCenter.y - usual.statusCenter.y, -92.0, accuracy: 0.01)
        XCTAssertEqual(placed.statusScale, usual.statusScale * 0.8, accuracy: 0.001)
    }

    func test_docked_andOverThePhoto_textsStandAsUsual() {
        for (scroll, placement) in [(CGFloat(600.0), CGFloat(1.0)), (0.0, 0.0)] {
            let usual = self.collapse(nil, scroll: scroll, placement: placement)
            let placed = self.collapse(self.places, scroll: scroll, placement: placement)
            XCTAssertEqual(placed.nameCenter.x, usual.nameCenter.x, accuracy: 0.01)
            XCTAssertEqual(placed.nameCenter.y, usual.nameCenter.y, accuracy: 0.01)
            XCTAssertEqual(placed.nameScale, usual.nameScale, accuracy: 0.001)
            XCTAssertEqual(placed.statusCenter.x, usual.statusCenter.x, accuracy: 0.01)
            XCTAssertEqual(placed.statusCenter.y, usual.statusCenter.y, accuracy: 0.01)
        }
    }

    func test_moreMenu_offersAskAndPlusGift_onlyForPeople() {
        func kinds(_ input: ProfileMoreMenuInput) -> [ProfileMenuItemKind] {
            return profileUserMoreMenu(input).compactMap { entry in
                if case let .item(item) = entry {
                    return item.kind
                }
                return nil
            }
        }
        var input = ProfileMoreMenuInput(isSecretChat: false, isContact: false, isSupport: false, isDeleted: false, isBlocked: false, hasPhone: false, hasEncryptionKey: false, sendsPaidMessages: false, giftsDisallowed: false, walletAvailable: false, canTranslateChat: false, autoDeleteSeconds: nil, sharingDisabled: false, canReport: true)
        XCTAssertFalse(kinds(input).contains(.astraAsk))
        input.astraOffersAsk = true
        input.astraOffersPlusGift = true
        XCTAssertTrue(kinds(input).contains(.astraAsk))
        XCTAssertTrue(kinds(input).contains(.astraPlusGift))
        input.bot = ProfileBotMenuFacts(hasUsername: true, hasBotInfo: true, privacyPolicyUrl: nil, commands: [])
        XCTAssertFalse(kinds(input).contains(.astraAsk))
        XCTAssertFalse(kinds(input).contains(.astraPlusGift))
    }
}
