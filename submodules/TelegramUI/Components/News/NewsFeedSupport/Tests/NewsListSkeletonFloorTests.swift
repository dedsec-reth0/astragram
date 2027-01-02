import XCTest
@testable import NewsFeedSupport

/// Each list's skeleton on screen before its stored posts are read.
final class NewsListSkeletonFloorTests: XCTestCase {
    func testOnScreenBeforeTheStoredPostsShowsTheSkeleton() {
        var floor = NewsListSkeletonFloor()
        XCTAssertTrue(floor.showsSkeleton(rowsAreLoading: false, hasDecidedFirstContent: false, isOnScreen: true))
    }

    func testOffScreenBeforeTheStoredPostsShowsNothing() {
        // Stored posts read before News is shown appear as they are, with no skeleton fading out of them.
        var floor = NewsListSkeletonFloor()
        XCTAssertFalse(floor.showsSkeleton(rowsAreLoading: false, hasDecidedFirstContent: false, isOnScreen: false))
    }

    func testStoredPostsShowWithoutTheSkeleton() {
        var floor = NewsListSkeletonFloor()
        XCTAssertFalse(floor.showsSkeleton(rowsAreLoading: false, hasDecidedFirstContent: true, isOnScreen: true))
    }

    func testALoadShowsTheSkeletonOnScreenOrOff() {
        var floor = NewsListSkeletonFloor()
        XCTAssertTrue(floor.showsSkeleton(rowsAreLoading: true, hasDecidedFirstContent: true, isOnScreen: true))
        XCTAssertTrue(floor.showsSkeleton(rowsAreLoading: true, hasDecidedFirstContent: true, isOnScreen: false))
    }

    func testFirstContentDecidedOnceKeepsTheSkeletonOff() {
        // Added's first content is undecided again while a new window's messages load (a revalidation's, a live
        // post's): the list keeps its posts, it does not flash the skeleton over them (2026-12-07).
        var floor = NewsListSkeletonFloor()
        XCTAssertFalse(floor.showsSkeleton(rowsAreLoading: false, hasDecidedFirstContent: true, isOnScreen: false))
        XCTAssertFalse(floor.showsSkeleton(rowsAreLoading: false, hasDecidedFirstContent: false, isOnScreen: true))
        XCTAssertTrue(floor.hasDecidedFirstContent)
    }

    func testTheSkeletonOnScreenGoesWhenTheFirstContentIsDecided() {
        var floor = NewsListSkeletonFloor()
        XCTAssertTrue(floor.showsSkeleton(rowsAreLoading: false, hasDecidedFirstContent: false, isOnScreen: true))
        XCTAssertFalse(floor.hasDecidedFirstContent)
        XCTAssertFalse(floor.showsSkeleton(rowsAreLoading: false, hasDecidedFirstContent: true, isOnScreen: true))
        XCTAssertFalse(floor.showsSkeleton(rowsAreLoading: false, hasDecidedFirstContent: false, isOnScreen: true))
    }
}
