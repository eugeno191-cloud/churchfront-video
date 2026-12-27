import XCTest
@testable import CueVideo

/// Answers the update question without the internet.
final class FakeReleases: URLProtocol {
    static var body = "", status = 200
    static var session: URLSession { let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [FakeReleases.self]; return URLSession(configuration: c) }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.body.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class UpdatesTests: XCTestCase {
    var defaults: UserDefaults!
    override func setUp() {
        defaults = UserDefaults(suiteName: "UpdatesTests"); defaults.removePersistentDomain(forName: "UpdatesTests"); FakeReleases.status = 200
    }

    func answer(_ version: String, file: String = "Cue-Live-mac.zip") -> String {
        "{\"name\": \"Cue Live \(version)\", \"body\": \"Hello\\r\\n\\r\\n- Faders\\r\\n- Meters\", \"assets\": [{\"name\": \"\(file)\"}]}"
    }

    @discardableResult func check(_ u: Updates) -> Updates.Answer {
        let e = expectation(description: "answered"); var out = Updates.Answer.unknown
        u.check { out = $0; e.fulfill() }
        wait(for: [e], timeout: 5)
        return out
    }

    func testVersionsCompareAsNumbers() {
        XCTAssertTrue(Updates.isNewer("0.10.0", than: "0.9.3"))
        XCTAssertTrue(Updates.isNewer("1.0", than: "0.9.9"))
        XCTAssertFalse(Updates.isNewer("0.4", than: "0.4.0"))
        XCTAssertFalse(Updates.isNewer("0.3.0", than: "0.4.0"))
    }

    func testNoticeShowsThenStaysAwayUntilTheNextVersion() {
        FakeReleases.body = answer("0.5.0")
        let u = Updates(version: "0.4.0", channel: .regular, defaults: defaults, session: FakeReleases.session)
        check(u)
        XCTAssertEqual(u.notice, Updates.Release(version: "0.5.0", notes: "• Faders\n• Meters"))
        u.notNow(); XCTAssertNil(u.notice)
        let later = Updates(version: "0.4.0", channel: .regular, defaults: defaults, session: FakeReleases.session)
        check(later); XCTAssertNil(later.notice, "remembered")
        FakeReleases.body = answer("0.6.0")
        check(later); XCTAssertEqual(later.notice?.version, "0.6.0")
    }

    func testNothingShowsWhenUpToDateOrOfflineOrHalfPublished() {
        let u = Updates(version: "0.4.0", channel: .regular, defaults: defaults, session: FakeReleases.session)
        FakeReleases.body = answer("0.4.0"); XCTAssertEqual(check(u), .upToDate); XCTAssertNil(u.notice)
        FakeReleases.body = answer("0.5.0", file: "other.zip"); XCTAssertEqual(check(u), .unknown); XCTAssertNil(u.notice)
        FakeReleases.status = 403; FakeReleases.body = answer("0.5.0"); XCTAssertEqual(check(u), .unknown); XCTAssertNil(u.notice)
    }

    func testOlderMacsGetTheirOwnVersion() {
        XCTAssertEqual(Updates.Channel.of(macOS: 12), .olderMacs)
        XCTAssertEqual(Updates.Channel.of(macOS: 13), .olderMacs)
        XCTAssertEqual(Updates.Channel.of(macOS: 14), .regular)
        let u = Updates(version: "0.4.0", channel: .olderMacs, defaults: defaults, session: FakeReleases.session)
        FakeReleases.body = answer("0.5.0"); XCTAssertEqual(check(u), .unknown, "only the regular download")
        FakeReleases.body = answer("0.5.0 for older Macs (macOS 12 and 13)", file: "Cue-Live-mac-macOS12.zip")
        check(u); XCTAssertEqual(u.notice?.version, "0.5.0")
    }

    func testNDIDownloadFitsTheMac() {
        XCTAssertEqual(NDIDownload.url(macOS: 12), NDIDownload.older)
        XCTAssertEqual(NDIDownload.url(macOS: 13), NDIDownload.current)
        var c = CueConfig()
        XCTAssertFalse(c.usesNDI)
        c.sources = [VolunteerSource(input: 1, label: "Wide")]; XCTAssertFalse(c.usesNDI)
        c.pictures = ["4": "BOOTH (Cam)"]; XCTAssertTrue(c.usesNDI)
    }
}
