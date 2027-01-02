import Foundation

/// Whether a feed list shows its skeleton. It does while it loads, and while News is on screen before the page's stored
/// posts are first read (2026-12-07: the page was blank until then, for seconds on a device as the app launched). Off
/// screen it shows nothing until then, so stored posts read before News is shown appear as they are. One per list.
public struct NewsListSkeletonFloor {
    /// The page's first content was decided once. Only before that does the screen show the skeleton: Added's
    /// `hasDecidedFirstContent` is false again while a new window's messages load (a revalidation, a live post), and the
    /// list keeps what it shows then.
    public private(set) var hasDecidedFirstContent = false

    public init() {
    }

    public mutating func showsSkeleton(rowsAreLoading: Bool, hasDecidedFirstContent: Bool, isOnScreen: Bool) -> Bool {
        if hasDecidedFirstContent {
            self.hasDecidedFirstContent = true
        }
        return rowsAreLoading || (isOnScreen && !self.hasDecidedFirstContent)
    }
}
