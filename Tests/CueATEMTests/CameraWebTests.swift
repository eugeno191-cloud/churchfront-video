import XCTest
@testable import CueATEM

/// A FoMaKo's web page: keeps the tracking settings the way the K30NS does and notes each change.
final class FakeTrackingPage: URLProtocol {
    static var mono: [String: Any] = [:], changes: [String] = [], status = 200, takesChanges = true
    static func reset() {
        status = 200; takesChanges = true; changes = []
        // What a K30NS answers.
        mono = ["bAutoTilt": 1, "bAutoZoom": 1, "nSensitivity": 2, "nTrackMode": 0,
                "stRegion": [["bEnable": 1, "nViscaH": 32, "nViscaV": -31, "nViscaZoom": 3727]],
                "nSpeed": 2, "bReplace": 0, "stSelect": ["bEnable": 0, "x": 0, "y": 0], "nRegionNo": 3, "bEnable": 0,
                "nCenterPos": 1, "nLostReac": 4, "bTrackTips": 1, "bFaceOsd": 0,
                "nBodyPos": ["emBodyPosMod": 0], "nHeadRoomRatio": 3]
    }
    static var web: CameraWeb {
        let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [FakeTrackingPage.self]
        return CameraWeb(session: URLSession(configuration: c))
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        DispatchQueue.main.async { [self] in
            var out: [String: Any] = ["nRetVal": 1]
            let q = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "szCmd" }?.value ?? ""
            let cmd = (try? JSONSerialization.jsonObject(with: Data(q.utf8))) as? [String: [String: [String: Any]]]
            if request.httpMethod == "POST", request.url?.path == "/ajaxcom" {
                if cmd?["GetEnv"]?["MonoTracking"] != nil { out = ["nRetVal": 0, "stValue": Self.mono] }
                if let set = cmd?["SetEnv"]?["MonoTracking"] {
                    Self.changes.append(q)
                    if Self.takesChanges {
                        for (k, v) in set {
                            if let part = v as? [String: Any], let old = Self.mono[k] as? [String: Any] { Self.mono[k] = old.merging(part) { $1 } }
                            else { Self.mono[k] = v }
                        }
                        out = ["nRetVal": 0]
                    }
                }
            }
            let r = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: ["Content-Type": "text/plain"])!
            client?.urlProtocol(self, didReceive: r, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: out))
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}

/// The settings of a FoMaKo's own tracking, and believing the camera over what it was asked.
final class CameraWebTests: XCTestCase {
    override func setUp() { FakeTrackingPage.reset() }
    override func tearDown() { UserDefaults.standard.removeObject(forKey: "ptzCameras") }

    private func wait(_ seconds: Double, until: () -> Bool = { false }) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !until() { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }

    private func rig(make: TrackingMake = .fomako) throws -> (FakeVISCACamera, PTZController, UUID) {
        let fake = try FakeVISCACamera()
        var cam = PTZCamera(); cam.host = "127.0.0.1"; cam.port = fake.port; cam.proto = .sonyUDP; cam.ownTracking = OwnTracking(make: make)
        let ptz = PTZController(load: false)
        ptz.web = FakeTrackingPage.web
        ptz.settle = 0.3
        ptz.cameras = [cam]
        ptz.readTracking()
        wait(2) { ptz.trackingSettings[cam.id] != nil || make != .fomako }
        return (fake, ptz, cam.id)
    }

    func testReadsTheSettings() throws {
        let (_, ptz, id) = try rig()
        let s = try XCTUnwrap(ptz.trackingSettings[id])
        XCTAssertFalse(s.on); XCTAssertFalse(s.clickToFollow)
        XCTAssertEqual(s.values, [.body: 0, .speed: 2, .headSpace: 3, .sensitivity: 2, .placement: 1, .autoZoom: 1, .autoTilt: 1])
        for (k, v) in s.values { XCTAssertTrue(k.choices.contains { $0.value == v }, k.rawValue) }
    }

    func testTheRequestIsThePagesOwn() {
        XCTAssertEqual(CameraWeb.url("192.168.0.9", ["SetEnv": ["MonoTracking": ["nSpeed": 1]]])?.absoluteString,
                       "http://192.168.0.9/ajaxcom?szCmd=%7B%22SetEnv%22%3A%7B%22MonoTracking%22%3A%7B%22nSpeed%22%3A1%7D%7D%7D")
    }

    func testChangesOneSettingAtATime() throws {
        let (_, ptz, id) = try rig()
        ptz.setTracking(.speed, to: 1, camera: id)
        XCTAssertEqual(ptz.trackingSettings[id]?.values[.speed], 1, "shown right away")
        ptz.setTracking(.body, to: 2, camera: id)
        wait(2) { FakeTrackingPage.changes.count == 2 }
        XCTAssertEqual(Set(FakeTrackingPage.changes), [#"{"SetEnv":{"MonoTracking":{"nSpeed":1}}}"#, #"{"SetEnv":{"MonoTracking":{"nBodyPos":{"emBodyPosMod":2}}}}"#])
        wait(1.5)
        XCTAssertEqual(ptz.trackingSettings[id]?.values[.speed], 1)
        XCTAssertEqual(ptz.trackingSettings[id]?.values[.body], 2)
        XCTAssertNil(ptz.trackingTrouble[id])
    }

    func testAChangeTheCameraTurnsDownIsPutBack() throws {
        let (_, ptz, id) = try rig()
        FakeTrackingPage.takesChanges = false
        ptz.setTracking(.speed, to: 0, camera: id)
        wait(2) { ptz.trackingTrouble[id] != nil }
        XCTAssertNotNil(ptz.trackingTrouble[id])
        XCTAssertEqual(ptz.trackingSettings[id]?.values[.speed], 2)
    }

    func testTrackingTurnedOnWithTheRemoteShows() throws {
        let (fake, ptz, id) = try rig()
        XCTAssertFalse(ptz.trackingThemselves.contains(id))
        FakeTrackingPage.mono["bEnable"] = 1
        wait(3) { ptz.trackingThemselves.contains(id) }
        XCTAssertTrue(ptz.trackingThemselves.contains(id))
        FakeTrackingPage.mono["bEnable"] = 0
        wait(3) { !ptz.trackingThemselves.contains(id) }
        XCTAssertFalse(ptz.trackingThemselves.contains(id))
        XCTAssertTrue(fake.commands.isEmpty, "only looking"); XCTAssertTrue(FakeTrackingPage.changes.isEmpty)
    }

    /// VISCA was accepted but the camera isn't tracking: ask the way its page does.
    func testACameraThatIgnoresVISCAIsAskedByItsPage() throws {
        let (fake, ptz, id) = try rig()
        ptz.setCameraTracking(true, camera: id)
        wait(5) { !FakeTrackingPage.changes.isEmpty }
        XCTAssertEqual(fake.commands.count, 1)
        XCTAssertEqual(FakeTrackingPage.changes, [#"{"SetEnv":{"MonoTracking":{"bEnable":1}}}"#])
        wait(1.5)
        XCTAssertTrue(ptz.trackingThemselves.contains(id)); XCTAssertNil(ptz.trackingTrouble[id])
    }

    func testACameraThatNeverStartsSaysSo() throws {
        let (_, ptz, id) = try rig()
        FakeTrackingPage.takesChanges = false
        ptz.setCameraTracking(true, camera: id)
        wait(6) { ptz.trackingTrouble[id] != nil }
        XCTAssertNotNil(ptz.trackingTrouble[id])
        XCTAssertFalse(ptz.trackingThemselves.contains(id))
    }

    func testPointingAtAPerson() throws {
        let (_, ptz, id) = try rig()
        var ended = false
        ptz.followPerson(at: CGPoint(x: 0.5, y: 0.25), camera: id) { XCTAssertNil($0); ended = true }
        XCTAssertTrue(ptz.trackingThemselves.contains(id))
        wait(3) { ended }
        XCTAssertEqual(FakeTrackingPage.changes, [#"{"SetEnv":{"MonoTracking":{"stSelect":{"bEnable":1}}}}"#, #"{"SetEnv":{"MonoTracking":{"bEnable":1}}}"#,
                                                  #"{"SetEnv":{"MonoTracking":{"stSelect":{"x":960,"y":270}}}}"#])
        wait(3) { ptz.trackingSettings[id]?.clickToFollow == true && ptz.trackingSettings[id]?.on == true }
        FakeTrackingPage.changes = []; ended = false
        ptz.followPerson(at: CGPoint(x: 1.2, y: -1), camera: id) { _ in ended = true }
        wait(3) { ended }
        XCTAssertEqual(FakeTrackingPage.changes, [#"{"SetEnv":{"MonoTracking":{"stSelect":{"x":1920,"y":0}}}}"#], "already on: just the new place")
    }

    func testACameraWithoutThePageIsUsedAsBefore() throws {
        FakeTrackingPage.status = 404
        let fake = try FakeVISCACamera()
        var cam = PTZCamera(); cam.host = "127.0.0.1"; cam.port = fake.port; cam.proto = .sonyUDP; cam.ownTracking = OwnTracking(make: .fomako)
        let ptz = PTZController(load: false)
        ptz.web = FakeTrackingPage.web; ptz.settle = 0.3
        ptz.cameras = [cam]
        ptz.setCameraTracking(true, camera: cam.id)
        wait(3)
        XCTAssertNil(ptz.trackingSettings[cam.id]); XCTAssertNil(ptz.trackingTrouble[cam.id])
        XCTAssertTrue(ptz.trackingThemselves.contains(cam.id))
        XCTAssertTrue(FakeTrackingPage.changes.isEmpty)
    }

    func testOtherMakesAreNotAsked() throws {
        let (_, ptz, id) = try rig(make: .ptzOptics)
        wait(1.5)
        XCTAssertNil(ptz.trackingSettings[id])
    }
}
