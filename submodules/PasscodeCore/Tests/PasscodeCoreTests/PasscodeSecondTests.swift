import XCTest
import LocalAuthentication
@testable import PasscodeCore

private final class SecondTestStorage: PasscodeStorage {
    var items: [String: Data] = [:]

    func read(_ account: String, context: LAContext?) throws -> Data? {
        return items[account]
    }

    func write(_ data: Data, account: String, biometric: Bool) throws {
        items[account] = data
    }

    func remove(_ account: String) throws {
        items[account] = nil
    }
}

/// AstraGram: the second passcode opens the app and nothing else.
@available(macOS 10.15, *)
final class PasscodeSecondTests: XCTestCase {
    override func setUp() {
        super.setUp()
        PasscodeSession.setApplicationAvailable(true)
    }

    override func tearDown() {
        PasscodeSession.setApplicationAvailable(false)
        super.tearDown()
    }

    private func store(_ storage: SecondTestStorage) throws -> PasscodeCredentialStore {
        let store = PasscodeCredentialStore(storage: storage, iterations: { PasscodeCrypto.minimumIterations })
        _ = try store.setPasscode("1234", kind: .digits4, session: nil)
        try store.setSecondPasscode("5678", kind: .digits4, session: store.verify("1234", scope: .settings))
        return store
    }

    private func assertThrows<T>(_ error: PasscodeError, _ f: @autoclosure () throws -> T, line: UInt = #line) {
        XCTAssertThrowsError(try f(), line: line) { XCTAssertEqual($0 as? PasscodeError, error, line: line) }
    }

    func testOpensOnlyWhereAllowed() throws {
        let store = try self.store(SecondTestStorage())
        XCTAssertThrowsError(try store.verify("5678", scope: .appUnlock))
        XCTAssertTrue(try store.verify("5678", scope: .appUnlock, allowsSecondPasscode: true).isSecondPasscode)
        XCTAssertFalse(try store.verify("1234", scope: .appUnlock, allowsSecondPasscode: true).isSecondPasscode)
        XCTAssertThrowsError(try store.verify("9999", scope: .appUnlock, allowsSecondPasscode: true))
    }

    func testChangesOnlyItself() throws {
        let store = try self.store(SecondTestStorage())
        let session = try store.verify("5678", scope: .settings, allowsSecondPasscode: true)
        _ = try store.setPasscode("4321", kind: .digits4, session: session)
        XCTAssertFalse(try store.verify("1234", scope: .appUnlock).isSecondPasscode)
        XCTAssertTrue(try store.verify("4321", scope: .appUnlock, allowsSecondPasscode: true).isSecondPasscode)
        XCTAssertThrowsError(try store.verify("5678", scope: .appUnlock, allowsSecondPasscode: true))
    }

    func testCannotTurnProtectionOff() throws {
        let store = try self.store(SecondTestStorage())
        let session = try store.verify("5678", scope: .settings, allowsSecondPasscode: true)
        assertThrows(.unavailable, try store.disablePasscode(session: session))
        assertThrows(.unavailable, try store.setProtectionEnabled(false, session: session))
        assertThrows(.unavailable, try store.removeSecondPasscode(session: session))
        XCTAssertNoThrow(try store.verify("1234", scope: .appUnlock))
    }

    func testIsNeverTheMainPasscode() throws {
        let store = try self.store(SecondTestStorage())
        let session = try store.verify("1234", scope: .settings)
        assertThrows(.invalidCode, try store.setSecondPasscode("1234", kind: .digits4, session: session))
        assertThrows(.invalidCode, try store.setPasscode("5678", kind: .digits4, session: session))
        assertThrows(.unavailable, try store.setSecondPasscode("123456", kind: .digits6, session: session))
    }

    func testSurvivesAChangeOfTheMainPasscodeOfTheSameKindOnly() throws {
        let store = try self.store(SecondTestStorage())
        _ = try store.setPasscode("1111", kind: .digits4, session: store.verify("1234", scope: .settings))
        XCTAssertTrue(try store.verify("5678", scope: .appUnlock, allowsSecondPasscode: true).isSecondPasscode)
        _ = try store.setPasscode("111111", kind: .digits6, session: store.verify("1111", scope: .settings))
        XCTAssertFalse(try store.hasSecondPasscode())
    }

    func testGoesWithTheMainPasscode() throws {
        let storage = SecondTestStorage()
        let store = try self.store(storage)
        try store.disablePasscode(session: store.verify("1234", scope: .settings))
        XCTAssertFalse(try store.hasSecondPasscode())
        XCTAssertNil(storage.items["second"])
    }

    func testCanBeRemoved() throws {
        let store = try self.store(SecondTestStorage())
        try store.removeSecondPasscode(session: store.verify("1234", scope: .settings))
        XCTAssertFalse(try store.hasSecondPasscode())
        XCTAssertThrowsError(try store.verify("5678", scope: .appUnlock, allowsSecondPasscode: true))
    }

    func testChangingTheSecondPasscodeIsNoWayToGuessTheMainOne() throws {
        let store = try self.store(SecondTestStorage())
        var code = "5678"
        for index in 0 ..< 6 {
            let session = try store.verify(code, scope: .settings, allowsSecondPasscode: true)
            code = "900\(index)"
            _ = try store.setPasscode(code, kind: .digits4, session: session)
        }
        XCTAssertThrowsError(try store.verify(code, scope: .settings, allowsSecondPasscode: true)) {
            guard case .cooldown = $0 as? PasscodeError else { return XCTFail("\($0)") }
        }
    }

    func testTheSecondPasscodeGivesNoFreshGuesses() throws {
        let store = try self.store(SecondTestStorage())
        for index in 0 ..< 5 {
            self.assertThrows(.invalidCode, try store.verify("900\(index)", scope: .appUnlock, allowsSecondPasscode: true))
        }
        XCTAssertTrue(try store.verify("5678", scope: .appUnlock, allowsSecondPasscode: true).isSecondPasscode)
        self.assertThrows(.invalidCode, try store.verify("9009", scope: .appUnlock, allowsSecondPasscode: true))
        XCTAssertThrowsError(try store.verify("1234", scope: .appUnlock, allowsSecondPasscode: true)) {
            guard case .cooldown = $0 as? PasscodeError else { return XCTFail("\($0)") }
        }
    }

    /// The settings read the store again on every change. On the main thread that must not happen inside the change:
    /// the lock file is still taken there and the app would hang.
    func testTellsAboutAChangeOnlyAfterIt() throws {
        let store = try self.store(SecondTestStorage())
        var isInside = false
        let told = self.expectation(description: "told")
        told.assertForOverFulfill = false
        let disposable = store.changes.start(next: { _ in
            XCTAssertFalse(isInside)
            told.fulfill()
        })
        defer { disposable.dispose() }
        isInside = true
        try store.setSecondPasscode("4321", kind: .digits4, session: store.verify("1234", scope: .settings))
        _ = try store.setPasscode("1111", kind: .digits4, session: store.verify("1234", scope: .settings))
        try store.removeSecondPasscode(session: store.verify("1111", scope: .settings))
        isInside = false
        self.wait(for: [told], timeout: 5.0)
    }
}
