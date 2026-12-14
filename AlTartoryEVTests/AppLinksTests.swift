import XCTest
@testable import AlTartoryEV

final class AppLinksTests: XCTestCase {
    func testOnlyStationHTTPSInsideWebView() {
        XCTAssertTrue(AppLinks.isInternal(AppLinks.home))
        XCTAssertTrue(AppLinks.isInternal(AppLinks.queue))
        for value in ["http://manage.altartoryev.com/", "https://manage.altartoryev.com.evil.test/", "https://evil.test/", "https://user:pass@manage.altartoryev.com/", "https://manage.altartoryev.com:8443/"] {
            XCTAssertFalse(AppLinks.isInternal(URL(string: value)!))
        }
    }
    func testQRSelectsRegisteredOutletButNeverStartsCharge() {
        XCTAssertTrue(AppLinks.isStationCode("BYDC2024112815062"))
        XCTAssertTrue(AppLinks.isStationCode("https://manage.altartoryev.com/#charge=aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa"))
        for value in ["javascript:alert(1)", "https://evil.test/#charge=aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa", "https://manage.altartoryev.com/?token=1#charge=aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa", "https://manage.altartoryev.com/#charge=wrong", String(repeating: "x", count: 201)] {
            XCTAssertFalse(AppLinks.isStationCode(value))
        }
    }
    func testNativeQueueDecodesPublicResponseWithoutPrivateData() throws {
        let sample = """
        {"groups":{"GBT":{"waiting":2,"called":1}},"items":[{"display_number":"V10","business_day":"2026-10-12","type":"GBT","state":"called","outlet":"ماكينة رقم 14"}],"days":["2026-10-12"],"position":null,"ambiguous":false}
        """.data(using: .utf8)!
        let response = try JSONDecoder().decode(QueueResponse.self, from: sample)
        XCTAssertEqual(response.groups["GBT"]?.waiting, 2)
        XCTAssertEqual(response.items.first?.display_number, "V10")
        XCTAssertEqual(response.items.first?.outlet, "ماكينة رقم 14")
    }
    func testDownloadsDoNotAllowForeignBlobOrigins() {
        XCTAssertTrue(AppLinks.isTrustedDownload(URL(string: "blob:https://manage.altartoryev.com/aaaaaaaa")!))
        XCTAssertFalse(AppLinks.isTrustedDownload(URL(string: "blob:https://evil.test/aaaaaaaa")!))
        XCTAssertFalse(AppLinks.isTrustedDownload(URL(string: "data:text/html,secret")!))
    }
}
