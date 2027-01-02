import Foundation
import TelegramCore

/// Whether News offers a folder as one of the feed's sources: it holds a channel on this device and does not show unread
/// chats only ("Exclude Read", which changes with every read: the user, 2026-12-05).
public func newsOffersSourceFolder(_ folder: EngineFeedChannelCounts.Folder) -> Bool {
    return folder.channelCount > 0 && !folder.showsUnreadOnly
}

/// The folders with a toggle under "Show in News", in the folders' order: those News
/// offers, and any other one in `selectedIds`, so that a selection can always be turned off. Callers pass the saved
/// selection too, so a folder turned off stays until the change is saved.
public func newsSettingsFolderRows(folders: [EngineFeedChannelCounts.Folder], selectedIds: [Int32]) -> [EngineFeedChannelCounts.Folder] {
    let selected = Set(selectedIds)
    return folders.filter { newsOffersSourceFolder($0) || selected.contains($0.id) }
}

/// A folder's toggle turned: the selection with that folder in or out. Ids of folders that no longer exist (no toggle, and
/// nothing to select) leave it, so with every toggle off the selection is empty: every channel (the user, 2026-12-05).
public func newsSettingsFolderSelection(_ selection: [Int32], folder id: Int32, isOn: Bool, existingFolders: [Int32]) -> [Int32] {
    let existing = Set(existingFolders)
    var result = selection.filter { existing.contains($0) && $0 != id }
    if isOn {
        result.append(id)
    }
    return result
}
