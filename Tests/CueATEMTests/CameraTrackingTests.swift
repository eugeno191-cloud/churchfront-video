import XCTest
@testable import CueATEM

/// The camera's own tracking: the bytes that go out, and that a move is never sent while the
/// camera is still tracking (it would ignore it).
final class CameraTrackingTests: XCTestCase {
    private let on: [UInt8] = [0x81, 0x0A, 0x01, 0x32, 0x00, 0x00, 0x02, 0x00, 0xFF]
    private let off: [UInt8] = [0x81, 0x0A, 0x01, 0x32, 0x00, 0x00, 0x03, 0x00, 0xFF]

    override func tearDown() { UserDefaults.standard.removeObject(forKey: "ptzCameras") }

    private func wait(_ seconds: Double, until: () -> Bool = { false }) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !until() { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }

    private func rig() throws -> (FakeVISCACamera, PTZController, UUID) {
        let fake = try FakeVISCACamera()
        var cam = PTZCamera(); cam.host = "127.0.0.1"; cam.port = fake.port; cam.proto = .sonyUDP; cam.trackingBy = .camera
        let ptz = PTZController(load: false)
        ptz.cameras = [cam]
        return (fake, ptz, cam.id)
    }

    func testOnAndOffSendTheManualsBytes() throws {
        let (fake, ptz, id) = try rig()
        var said: CameraTrackingReply?
        ptz.setCameraTracking(true, camera: id) { said = $0 }
        wait(2) { said != nil }
        XCTAssertEqual(said, .accepted)
        XCTAssertEqual(fake.commands, [on])
        XCTAssertTrue(ptz.trackingThemselves.contains(id))
        ptz.setCameraTracking(false, camera: id)
        wait(2) { fake.commands.count == 2 }
        XCTAssertEqual(fake.commands, [on, off])
        XCTAssertFalse(ptz.trackingThemselves.contains(id))
    }

    func testAShotTurnsTrackingOffFirstAndThenMoves() throws {
        let (fake, ptz, id) = try rig()
        ptz.setCameraTracking(true, camera: id)
        wait(2) { fake.commands.count == 1 }
        let start = Date()
        ptz.go(to: PTZShot(name: "Pulpit", PTZPosition(pan: 52, tilt: -91, zoom: 2869)), camera: id)
        XCTAssertFalse(ptz.trackingThemselves.contains(id))
        wait(2) { fake.commands.count >= 4 }
        XCTAssertGreaterThan(Date().timeIntervalSince(start), 0.25, "the move didn't wait for the camera to let go")
        let sent = fake.commands
        XCTAssertEqual(sent.count, 4)
        guard sent.count == 4 else { return }
        XCTAssertEqual(sent[1], off)
        XCTAssertEqual(Array(sent[2].prefix(4)), [0x81, 0x01, 0x06, 0x02])
        XCTAssertEqual(Array(sent[3].prefix(4)), [0x81, 0x01, 0x04, 0x47])
    }

    /// A tap on the joystick, over before the camera lets go: the stop still goes out last.
    func testAJoystickTapEndsStopped() throws {
        let (fake, ptz, id) = try rig()
        ptz.setCameraTracking(true, camera: id)
        wait(2) { fake.commands.count == 1 }
        ptz.drive(x: 1, y: 0, camera: id)
        ptz.drive(x: 0.8, y: 0, camera: id)
        ptz.stopDrive(camera: id)
        wait(2) { fake.moves.count == 3 }
        XCTAssertEqual(fake.commands.filter { $0 == off }.count, 1, "off should go out once")
        XCTAssertEqual(fake.commands.dropFirst().first, off)
        XCTAssertEqual(fake.moves.map(\.isStop), [false, false, true])
    }

    func testARefusalIsNotTracking() throws {
        let (fake, ptz, id) = try rig()
        fake.trackingAnswer = [0x60, 0x02, 0xFF]
        var said: CameraTrackingReply?
        ptz.setCameraTracking(true, camera: id) { said = $0 }
        wait(2) { said != nil }
        XCTAssertEqual(said, .refused)
        XCTAssertFalse(ptz.trackingThemselves.contains(id))
    }

    func testACameraThatSaysNothingStillCounts() throws {
        let (fake, ptz, id) = try rig()
        fake.trackingAnswer = nil
        var said: CameraTrackingReply?
        ptz.setCameraTracking(true, camera: id) { said = $0 }
        wait(3) { said != nil }
        XCTAssertEqual(said, .silent)
        XCTAssertTrue(ptz.trackingThemselves.contains(id))
    }

    func testSetupsFromBeforeThisKeepCueLivesTracking() throws {
        let old = try JSONDecoder().decode(PTZCamera.self, from: Data(#"{"host":"192.168.0.243","proto":"rawTCP"}"#.utf8))
        XCTAssertEqual(old.trackingBy, .app)
        XCTAssertFalse(old.tracksItself)
        var c = old; c.trackingBy = .camera
        let back = try JSONDecoder().decode(PTZCamera.self, from: JSONEncoder().encode(c))
        XCTAssertTrue(back.tracksItself)
        c.proto = .canonXC
        XCTAssertFalse(c.tracksItself, "a Canon has no command for it")
    }
}
