import XCTest
import Network
@testable import CueVideo
import CueATEM

/// A shot set to start tracking: the camera moves, stops, and only then is told to track. Run
/// with the app's real camera code against a pretend camera that takes two seconds to move.
final class TrackOnArrivalTests: XCTestCase {
    private let on: [UInt8] = [0x81, 0x0A, 0x01, 0x32, 0x00, 0x00, 0x02, 0x00, 0xFF]
    private var fake: MovingCamera!
    private var id = UUID()
    private var before: [PTZCamera] = []
    private var ptz: PTZController { Booth.shared.ptz }

    override func setUpWithError() throws {
        before = ptz.cameras
        fake = try MovingCamera()
        var c = PTZCamera(); c.host = "127.0.0.1"; c.port = fake.port; c.proto = .sonyUDP
        c.ownTracking = OwnTracking(make: .fomako)
        id = c.id
        AutoTracker.shared.attach()
        ptz.cameras = [c]
        wait(3) { self.ptz.online.contains(self.id) }
        XCTAssertTrue(ptz.online.contains(id), "the pretend camera never answered")
    }

    override func tearDown() {
        AutoTracker.shared.stop(id)
        ptz.cameras = before
        fake = nil
    }

    private func wait(_ seconds: Double, until: () -> Bool = { false }) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !until() { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }

    private func shot(_ t: ShotTracking?) -> PTZShot {
        var s = PTZShot(name: "Pulpit", PTZPosition(pan: 400, tilt: 0, zoom: 3000))
        s.tracking = t
        ptz.cameras[0].shots = [s]
        return s
    }

    func testTrackingStartsOnlyAfterTheCameraStops() {
        AutoTracker.shared.go(to: shot(ShotTracking(start: true)), camera: id)
        XCTAssertTrue(AutoTracker.shared.arriving.contains(id))
        wait(8) { self.fake.time(of: self.on) != nil }
        guard let moved = fake.moved, let tracked = fake.time(of: on) else { return XCTFail("tracking never started") }
        XCTAssertGreaterThan(tracked.timeIntervalSince(moved), MovingCamera.travel, "tracking started while the camera was moving")
        XCTAssertTrue(AutoTracker.shared.isTracking(id))
        XCTAssertFalse(AutoTracker.shared.arriving.contains(id))
    }

    func testTheJoystickCancelsIt() {
        AutoTracker.shared.go(to: shot(ShotTracking(start: true)), camera: id)
        wait(0.5)
        ptz.drive(x: 1, y: 0, camera: id)
        ptz.stopDrive(camera: id)
        XCTAssertFalse(AutoTracker.shared.arriving.contains(id))
        wait(5)
        XCTAssertNil(fake.time(of: on))
    }

    func testAnExposureShotOnTheWayDoesNot() {
        AutoTracker.shared.go(to: shot(ShotTracking(start: true)), camera: id)
        AutoTracker.shared.go(to: PTZShot(name: "Bright", exposure: PTZExposure(gain: 3)), camera: id)
        XCTAssertTrue(AutoTracker.shared.arriving.contains(id))
    }

    func testAShotWithoutItOnlyMoves() {
        AutoTracker.shared.go(to: shot(ShotTracking(headroom: 1)), camera: id)
        XCTAssertFalse(AutoTracker.shared.arriving.contains(id))
        XCTAssertEqual(AutoTracker.shared.placeSettings(id)?.headroom, 1)
        ptz.home(camera: id)
        XCTAssertNil(AutoTracker.shared.placeSettings(id), "home isn't the shot any more")
    }

    func testAShotsOwnHeadroom() {
        let std = ShotSize.waist.standard.eyeLine!
        XCTAssertEqual(ShotSize.waist.eyeLine(headroom: 2), std + 2 * HeadroomStepper.step, accuracy: 1e-9)
        XCTAssertEqual(ShotSize.waist.eyeLine(headroom: nil), ShotSize.waist.eyeLine)
    }
}

/// A VISCA over IP camera that says where it is, and takes `travel` seconds to reach a position.
private final class MovingCamera {
    static let travel = 2.0
    private let listener: NWListener
    private let queue = DispatchQueue(label: "fake.moving")
    private let lock = NSLock()
    private var log: [(at: Date, bytes: [UInt8])] = []
    private(set) var port: UInt16 = 0

    func time(of command: [UInt8]) -> Date? { lock.lock(); defer { lock.unlock() }; return log.first { $0.bytes == command }?.at }
    /// When it was last sent to a position.
    var moved: Date? { lock.lock(); defer { lock.unlock() }; return log.last { $0.bytes.starts(with: [0x81, 0x01, 0x06, 0x02]) }?.at }

    init() throws {
        listener = try NWListener(using: .udp, on: .any)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { [weak self] c in
            guard let self else { return }
            c.start(queue: self.queue)
            self.receive(c)
        }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 3) == .success, let p = listener.port?.rawValue else { throw URLError(.cannotConnectToHost) }
        port = p
    }

    deinit { listener.cancel() }

    private func receive(_ c: NWConnection) {
        c.receiveMessage { [weak self] data, _, _, err in
            guard let self else { return }
            if let data, data.count > 10 {
                let v = [UInt8](data.dropFirst(8))
                if v[1] == 0x09 { self.answer(c, v) } else {
                    self.lock.lock(); self.log.append((Date(), v)); self.lock.unlock()
                    self.reply(c, [0x90, 0x41, 0xFF])
                }
            }
            if err == nil { self.receive(c) }
        }
    }

    private func answer(_ c: NWConnection, _ v: [UInt8]) {
        func nibbles(_ n: Int) -> [UInt8] { (0..<4).map { UInt8((n >> (12 - 4 * $0)) & 0x0F) } }
        let gone = moved.map { min(1, Date().timeIntervalSince($0) / Self.travel) } ?? 0
        switch (v[2], v[3]) {
        case (0x06, 0x12): reply(c, [0x90, 0x50] + nibbles(Int(gone * 400)) + nibbles(0) + [0xFF])
        case (0x04, 0x47): reply(c, [0x90, 0x50] + nibbles(3000) + [0xFF])
        case (0x04, 0x00): reply(c, [0x90, 0x50, 0x02, 0xFF])
        default: break
        }
    }

    private func reply(_ c: NWConnection, _ b: [UInt8]) {
        c.send(content: Data([0x01, 0x11, 0, UInt8(b.count), 0, 0, 0, 1] + b), completion: .contentProcessed { _ in })
    }
}
