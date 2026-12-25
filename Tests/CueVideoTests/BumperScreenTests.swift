import XCTest
import AVFoundation
import AppKit
@testable import CueATEM
@testable import CueVideo

/// A pretend second screen: videos "load" for a moment, then run for `length` seconds.
final class FakeScreen: ScreenVideo {
    var length = 2.5
    var loadTime = 0.1
    var refuse: String?
    var fails = false
    var lost = false
    private(set) var started: [String] = []
    private(set) var clears = 0
    private var at: Date?
    private var loop = false

    func whyNot(_ path: String) -> String? { refuse }
    func start(_ path: String, loop: Bool) throws { started.append(path); self.loop = loop; at = Date().addingTimeInterval(loadTime) }
    func running() throws -> Bool {
        if fails { throw ScreenVideoError.cantPlay("broken") }
        return at.map { Date() >= $0 } ?? false
    }
    var timeLeft: Double? { loop ? nil : at.map { max(0, length - Date().timeIntervalSince($0)) } }
    func clear() { clears += 1; at = nil }
}

final class BumperScreenTests: XCTestCase {
    let welcome = Bumper(name: "Welcome", path: "/v/welcome.mp4")
    let splash = Bumper(name: "Splash", path: "/v/splash.mp4", loop: true)
    var booth: Booth { Booth.shared }
    var program: Int? { booth.atem.state.program[0] }
    var preview: Int? { booth.atem.state.preview[0] }

    override func setUp() {
        FakeFreeShow.reset()
        var c = CueConfig()
        c.sources = [VolunteerSource(input: 1, label: "Wide shot"), VolunteerSource(input: 2, label: "Follow Cam"), VolunteerSource(input: 4, label: "Bumpers")]
        booth.atem.startOffline(Booth.offlineState(c))
        wait(3) { self.program == 1 && self.preview == 2 }
    }

    func player(_ s: FakeScreen, input: Int = 4) -> BumperPlayer {
        BumperPlayer(booth: booth, session: FakeFreeShow.session, password: { nil }, setup: { FreeShowSetup() }, screen: { (s, input) })
    }

    private func wait(_ seconds: Double, until: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !until() { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }

    func testItFadesToTheScreenAndBackWithNoFreeShow() {
        let s = FakeScreen(), p = player(s)
        var started: String?? = .none
        p.play(welcome) { started = .some($0) }
        wait(3) { started != nil }
        XCTAssertEqual(started, .some(nil))
        wait(1) { self.program == 4 }
        XCTAssertEqual(program, 4)
        XCTAssertEqual(p.phase, .playing)
        wait(8) { p.phase == .idle }
        wait(1) { self.preview == 2 }   // the switcher's answer comes a moment after
        XCTAssertEqual(program, 1)
        XCTAssertEqual(preview, 2)
        XCTAssertEqual(s.clears, 1)
        XCTAssertTrue(FakeFreeShow.actions.isEmpty)
    }

    func testStopEndsALoop() {
        let s = FakeScreen(), p = player(s)
        p.play(splash)
        wait(3) { p.phase == .playing && self.program == 4 }
        wait(3) { false }
        XCTAssertEqual(p.phase, .playing)
        p.stop()
        wait(5) { p.phase == .idle }
        XCTAssertEqual(program, 1)
        XCTAssertEqual(s.clears, 1)
    }

    func testAnotherBumperTakesOverWithoutLeavingTheInput() {
        let s = FakeScreen(), p = player(s)
        s.length = 30
        p.play(splash)
        wait(3) { p.phase == .playing && self.program == 4 }
        var left = false
        p.play(welcome)
        wait(4) { if self.program != 4 { left = true }; return p.phase == .playing }
        XCTAssertFalse(left)
        XCTAssertEqual(p.current, welcome)
        XCTAssertEqual(s.started, [splash.path, welcome.path])
        XCTAssertEqual(s.clears, 0)
        p.stop()
        wait(5) { p.phase == .idle }
        wait(1) { self.preview == 2 }
        XCTAssertEqual(program, 1, "back to what was Live before the first")
        XCTAssertEqual(preview, 2)
    }

    func testARefusedBumperLeavesEverythingAlone() {
        let s = FakeScreen(), p = player(s)
        s.length = 30
        p.play(splash)
        wait(3) { p.phase == .playing && self.program == 4 }
        s.refuse = "File missing"
        var said: String?? = .none
        p.play(welcome) { said = .some($0) }
        XCTAssertEqual(said, .some("File missing"))
        XCTAssertEqual(p.current, splash, "the one on air carries on")
        XCTAssertEqual(p.phase, .playing)
        XCTAssertEqual(program, 4)
        p.stop()
        wait(5) { p.phase == .idle }
    }

    func testABrokenVideoNeverReachesTheSwitcher() {
        let s = FakeScreen(), p = player(s)
        s.fails = true
        var said: String?? = .none
        p.play(welcome) { said = .some($0) }
        wait(3) { said != nil }
        XCTAssertEqual(said, .some(ScreenVideoError.cantPlay("broken").description))
        XCTAssertEqual(program, 1)
        XCTAssertEqual(preview, 2)
        XCTAssertEqual(p.phase, .idle)
    }

    func testAnUnpluggedScreenFadesBack() {
        let s = FakeScreen(), p = player(s)
        s.length = 30
        p.play(welcome)
        wait(3) { p.phase == .playing && self.program == 4 }
        s.lost = true
        wait(5) { p.phase == .idle }
        XCTAssertEqual(program, 1)
        XCTAssertEqual(p.problem, ScreenVideoError.displayLost.description)
    }

    func testQuittingFadesBackFirst() {
        let s = FakeScreen(), p = player(s)
        var done = false
        p.finish { done = true }
        XCTAssertTrue(done, "nothing playing: at once")
        done = false
        p.play(splash)
        wait(3) { p.phase == .playing && self.program == 4 }
        p.finish { done = true }
        XCTAssertFalse(done)
        wait(8) { done }
        XCTAssertTrue(done)
        XCTAssertEqual(program, 1)
    }

    func testAnInputHasToBeChosen() {
        let s = FakeScreen(), p = player(s, input: 0)
        p.play(welcome)
        XCTAssertNotNil(p.problem)
        XCTAssertEqual(p.phase, .idle)
        XCTAssertTrue(s.started.isEmpty)
    }

    func testOldSetupFilesStayOnFreeShow() throws {
        let old = #"{"freeshow": {"host": "10.0.0.60", "bumpers": [{"name": "Welcome", "path": "/v/w.mp4"}]}}"#
        var c = try JSONDecoder().decode(CueConfig.self, from: Data(old.utf8))
        XCTAssertFalse(c.bumperScreen.on)
        XCTAssertEqual(c.activeBumpers.map(\.name), ["Welcome"])
        c.bumperScreen = BumperScreenSetup(on: true, display: "D", displayName: "ATEM", input: 4, sound: "S", bumpers: [splash])
        XCTAssertEqual(c.activeBumpers, [splash])
        let back = try JSONDecoder().decode(CueConfig.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(back.bumperScreen, c.bumperScreen)
        XCTAssertEqual(back.freeshow, c.freeshow)
    }

    // MARK: The real player, in a layer of its own

    private static func movie(seconds: Double) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bumper-\(UUID().uuidString).mov")
        let w = try AVAssetWriter(outputURL: url, fileType: .mov)
        let i = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180])
        let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180])
        w.add(i); w.startWriting(); w.startSession(atSourceTime: .zero)
        for n in 0..<Int(seconds * 30) {
            while !i.isReadyForMoreMediaData { usleep(1000) }
            var b: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, a.pixelBufferPool!, &b)
            CVPixelBufferLockBaseAddress(b!, []); memset(CVPixelBufferGetBaseAddress(b!)!, Int32(n % 255), CVPixelBufferGetDataSize(b!)); CVPixelBufferUnlockBaseAddress(b!, [])
            a.append(b!, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: 30))
        }
        i.markAsFinished()
        let g = DispatchSemaphore(value: 0)
        w.finishWriting { g.signal() }; g.wait()
        return url
    }

    /// An ordinary small window, only to have a layer the video can draw in.
    private func stage() -> (NSWindow, CALayer) {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 180), styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView!.wantsLayer = true
        w.orderFrontRegardless()
        return (w, w.contentView!.layer!)
    }

    func testTheRealPlayerRunsAFileOnceThenOverAndOver() throws {
        let url = try Self.movie(seconds: 2); defer { try? FileManager.default.removeItem(at: url) }
        let (w, layer) = stage(); defer { w.orderOut(nil) }
        let s = BumperScreen(stage: layer)
        XCTAssertNil(s.whyNot(url.path))
        try s.start(url.path, loop: false)
        var on = false
        wait(8) { on = (try? s.running()) ?? false; return on }
        XCTAssertTrue(on, "the video runs")
        XCTAssertGreaterThan(s.timeLeft ?? 0, 1)
        wait(4) { s.timeLeft == 0 }
        XCTAssertEqual(s.timeLeft ?? 9, 0, accuracy: 0.05)
        XCTAssertEqual(layer.sublayers?.count, 1, "the last picture stays while the switcher fades")

        try s.start(url.path, loop: true)
        on = false
        wait(8) { on = (try? s.running()) ?? false; return on }
        XCTAssertTrue(on, "the loop takes over")
        XCTAssertNil(s.timeLeft)
        XCTAssertEqual(layer.sublayers?.count, 1, "the first one is gone")
        s.clear()
        XCTAssertEqual(layer.sublayers?.count ?? 0, 0)
    }

    func testTheRealPlayerTurnsDownWhatItCantPlay() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("not-a-video-\(UUID().uuidString).mp4")
        try Data("nothing".utf8).write(to: url); defer { try? FileManager.default.removeItem(at: url) }
        let (w, layer) = stage(); defer { w.orderOut(nil) }
        let s = BumperScreen(stage: layer)
        XCTAssertNotNil(s.whyNot("/no/such/file.mp4"))
        try s.start(url.path, loop: false)
        var failed = false
        wait(8) { do { _ = try s.running() } catch { failed = true }; return failed }
        XCTAssertTrue(failed)
    }
}
