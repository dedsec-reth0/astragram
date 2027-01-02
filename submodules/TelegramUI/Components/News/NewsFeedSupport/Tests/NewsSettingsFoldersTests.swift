import TelegramCore
import XCTest
@testable import NewsFeedSupport

/// The folder toggles of News Settings.
final class NewsSettingsFoldersTests: XCTestCase {
    private func folder(_ id: Int32, _ channelCount: Int, unreadOnly: Bool = false) -> EngineFeedChannelCounts.Folder {
        return EngineFeedChannelCounts.Folder(id: id, title: ChatFolderTitle(text: "\(id)", entities: [], enableAnimations: false), channelCount: channelCount, showsUnreadOnly: unreadOnly)
    }

    // A toggle per folder holding a channel on the device, and for a selected one that holds none here, in order.
    func testTheFolderRows() {
        let folders = [self.folder(2, 3), self.folder(3, 0), self.folder(4, 0), self.folder(5, 1)]
        XCTAssertEqual(newsSettingsFolderRows(folders: folders, selectedIds: [4]).map(\.id), [2, 4, 5])
        XCTAssertEqual(newsSettingsFolderRows(folders: folders, selectedIds: []).map(\.id), [2, 5])
    }

    // A folder of unread chats only is never offered, however many channels it holds; selected, it keeps its toggle so
    // that it can be turned off.
    func testAnUnreadOnlyFolderIsNotOffered() {
        let unread = self.folder(3, 4, unreadOnly: true)
        XCTAssertFalse(newsOffersSourceFolder(unread))
        XCTAssertTrue(newsOffersSourceFolder(self.folder(2, 1)))
        XCTAssertFalse(newsOffersSourceFolder(self.folder(4, 0)))
        let folders = [self.folder(2, 1), unread]
        XCTAssertEqual(newsSettingsFolderRows(folders: folders, selectedIds: []).map(\.id), [2])
        XCTAssertEqual(newsSettingsFolderRows(folders: folders, selectedIds: [3]).map(\.id), [2, 3])
    }

    // A toggle on adds its folder, off removes it; a deleted folder's id leaves, so every toggle off is every channel.
    func testTheFolderToggles() {
        XCTAssertEqual(newsSettingsFolderSelection([2], folder: 5, isOn: true, existingFolders: [2, 5]), [2, 5])
        XCTAssertEqual(newsSettingsFolderSelection([2, 5], folder: 2, isOn: false, existingFolders: [2, 5]), [5])
        XCTAssertEqual(newsSettingsFolderSelection([9, 5], folder: 5, isOn: false, existingFolders: [2, 5]), [])
        XCTAssertEqual(newsSettingsFolderSelection([5], folder: 5, isOn: true, existingFolders: [5]), [5])
    }
}
