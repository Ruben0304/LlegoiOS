import XCTest
@testable import LlegoiOS

final class TestIsolationTests: XCTestCase {
    func testAppUsesIsolatedEnvironment() {
        XCTAssertTrue(iOSApp.isTestMode)
        XCTAssertEqual(SharedApi.baseURL, "https://llego-test.invalid")
    }
}
