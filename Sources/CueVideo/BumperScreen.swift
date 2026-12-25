import AppKit
import AVFoundation
import ColorSync
import Combine
import CoreAudio
import CueATEM

// Bumper videos played by Cue Live itself, full screen on a second display of this Mac whose
// HDMI feeds a switcher input. Everything here runs on the main thread.

/// What the bumper player needs from something that plays a video on a screen of this Mac.
protocol ScreenVideo: AnyObject {
    /// Why this video can't be played now, before anything changes; nil when it can.
    func whyNot(_ path: String) -> String?
    /// Starts loading a video. The one on screen, if any, stays there until this one runs.
    func start(_ path: String, loop: Bool) throws
    /// Whether the video last started is running on the screen. Throws when it never will.
    func running() throws -> Bool
    /// Seconds left in the video on screen; nil when it loops.
    var timeLeft: Double? { get }
    /// The display went away while a video was on it.
    var lost: Bool { get }
    /// Back to plain black.
    func clear()
}

enum ScreenVideoError: Error, Equatable, CustomStringConvertible {
    case cantPlay(String)
    case didNotStart
    case displayLost

    var description: String {
        switch self {
        case .cantPlay(let why): return "This Mac can't play the video: \(why). An MP4 or MOV file works best."
        case .didNotStart: return "The video didn't start on the second screen. Try it again, or check the file in Setup."
        case .displayLost: return "The second screen was disconnected. Check its cable."
        }
    }
}

/// A display of this Mac, by an id that stays the same between restarts.
struct DisplayInfo: Identifiable, Equatable {
    let id: String
    let name: String
    /// Such as "1920 x 1080, 60 Hz".
    let size: String

    static func all() -> [DisplayInfo] {
        NSScreen.screens.compactMap { s in
            guard let id = id(s) else { return nil }
            let scale = s.backingScaleFactor
            let hz = s.maximumFramesPerSecond
            return DisplayInfo(id: id, name: s.localizedName,
                               size: "\(Int(s.frame.width * scale)) x \(Int(s.frame.height * scale))" + (hz > 0 ? ", \(hz) Hz" : ""))
        }
    }

    static func number(_ s: NSScreen) -> CGDirectDisplayID? {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    static func id(_ s: NSScreen) -> String? {
        guard let n = number(s), let u = CGDisplayCreateUUIDFromDisplayID(n)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, u) as String?
    }

    static func screen(_ id: String) -> NSScreen? { NSScreen.screens.first { self.id($0) == id } }
}

/// The Mac's sound outputs, for sending a bumper's sound down the same cable as its picture.
enum SoundOutputs {
    struct Output: Identifiable, Equatable { let id: String; let name: String }

    static func all() -> [Output] {
        var a = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { d in
            var streams = address(kAudioDevicePropertyStreams, kAudioDevicePropertyScopeOutput)
            var n: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(d, &streams, 0, nil, &n) == noErr, n > 0,
                  let uid = string(d, kAudioDevicePropertyDeviceUID) else { return nil }
            return Output(id: uid, name: string(d, kAudioObjectPropertyName) ?? uid)
        }
    }

    /// The one the Mac itself uses, for alerts and other apps.
    static func macDefault() -> String? {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice)
        var d = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &d) == noErr else { return nil }
        return string(d, kAudioDevicePropertyDeviceUID)
    }

    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func string(_ d: AudioObjectID, _ s: AudioObjectPropertySelector) -> String? {
        var a = address(s)
        var out: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &out) { AudioObjectGetPropertyData(d, &a, 0, nil, &size, $0) }
        guard status == noErr, let out else { return nil }
        return out.takeRetainedValue() as String
    }
}

/// The black window over the second display. It never takes the keyboard, so Space, Return and
/// the arrows keep working on the Operate page.
private final class CoverWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // Over the menu bar too, where AppKit would push it down.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Covers the second display in black for as long as it's the bumper player, so the desktop is
/// never on the switcher's input, and plays bumpers there.
final class BumperScreen: ObservableObject, ScreenVideo {
    static let shared = BumperScreen()

    @Published private(set) var displays: [DisplayInfo] = []
    /// Why the second screen isn't ready, for Setup and the bumper buttons.
    @Published private(set) var trouble: String?
    @Published private(set) var testing = false
    private(set) var lost = false

    private var setup = BumperScreenSetup()
    private var window: NSWindow?
    /// The layer videos go in: the window's, or a test's own.
    private var stage: CALayer?
    private var awake: NSObjectProtocol?
    private var bag = Set<AnyCancellable>()
    private var testLayer: CALayer?

    private final class Video {
        let player: AVQueuePlayer
        let layer: AVPlayerLayer
        let loop: Bool
        var looper: AVPlayerLooper?
        var begun = false

        init(_ url: URL, loop: Bool, sound: String) {
            self.loop = loop
            let item = AVPlayerItem(url: url)
            player = AVQueuePlayer()
            if !sound.isEmpty { player.audioOutputDeviceUniqueID = sound }
            player.automaticallyWaitsToMinimizeStalling = false
            if loop { looper = AVPlayerLooper(player: player, templateItem: item) }
            else {
                player.insert(item, after: nil)
                player.actionAtItemEnd = .pause   // hold the last picture while the switcher fades
            }
            layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspect
            layer.backgroundColor = .black
        }

        func end() {
            looper?.disableLooping()
            player.pause()
            player.removeAllItems()
            layer.removeFromSuperlayer()
        }
    }
    private var front: Video?
    private var loading: Video?

    init() {}

    /// For tests: plays in this layer, with no window or display.
    init(stage: CALayer) { self.stage = stage }

    /// Follows the setup, the displays and where Cue Live's own window is.
    func attach(_ store: ConfigStore) {
        store.$config.map(\.bumperScreen).removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] s in self?.setup = s; self?.sync() }.store(in: &bag)
        let center = NotificationCenter.default
        center.publisher(for: NSApplication.didChangeScreenParametersNotification).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sync() }.store(in: &bag)
        center.publisher(for: NSWindow.didChangeScreenNotification).receive(on: DispatchQueue.main)
            .sink { [weak self] n in if (n.object as? NSWindow)?.title == Booth.mainWindowTitle { self?.sync() } }.store(in: &bag)
        // Once more when the main window is up and has found its place.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.sync() }
    }

    private var busy: Bool { front != nil || loading != nil }

    /// Puts the black cover up, moves it or takes it down, as the setup and the displays say.
    func sync() {
        displays = DisplayInfo.all()
        let screen = DisplayInfo.screen(setup.display)
        if busy {
            // Nothing in Setup moves a video that's playing; only its display going away ends it.
            if let screen, let w = window { if w.frame != screen.frame { w.setFrame(screen.frame, display: true); fit() } }
            else { lost = true; takeDown() }
            return
        }
        trouble = Self.trouble(setup, screen: screen, mainWindow: Self.mainWindow?.screen)
        guard setup.on, trouble == nil, let screen else { takeDown(); return }
        cover(screen)
    }

    private static var mainWindow: NSWindow? { NSApp?.windows.first { $0.title == Booth.mainWindowTitle && $0.isVisible } }

    private static func trouble(_ s: BumperScreenSetup, screen: NSScreen?, mainWindow: NSScreen?) -> String? {
        guard s.on else { return nil }
        if s.display.isEmpty { return "Choose the second screen in Setup." }
        guard let screen, let n = DisplayInfo.number(screen) else {
            return "The second screen\(s.displayName.isEmpty ? "" : " (\(s.displayName))") isn't connected. Check its cable, and that the Mac isn't mirroring its displays."
        }
        if CGDisplayIsInMirrorSet(n) != 0 { return "The second screen is mirroring another display. Set it to extend in the Mac's display settings." }
        // Covering the display that Cue Live is on would hide its own buttons.
        if let mainWindow, mainWindow == screen { return "Cue Live's own window is on the second screen. Move it to the other display." }
        return nil
    }

    private func cover(_ screen: NSScreen) {
        lost = false
        if let w = window {
            if w.frame != screen.frame { w.setFrame(screen.frame, display: true) }
            fit(); w.orderFrontRegardless()
            return
        }
        let w = CoverWindow(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.title = "Cue Live bumpers"
        w.isReleasedWhenClosed = false
        w.hidesOnDeactivate = false
        w.canHide = false                 // Hide Cue Live (Cmd-H) leaves it up
        w.isOpaque = true
        w.backgroundColor = .black
        w.hasShadow = false
        w.animationBehavior = .none
        w.isExcludedFromWindowsMenu = true
        w.level = .screenSaver            // over the menu bar, the Dock and notifications
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let v = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        v.wantsLayer = true
        v.layer?.backgroundColor = .black
        w.contentView = v
        w.setFrame(screen.frame, display: true)
        window = w; stage = v.layer
        w.orderFrontRegardless()
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Cue Live's second screen is on")
    }

    private func takeDown() {
        guard let w = window else { return }
        w.orderOut(nil)                   // first, so a video never shows on another display
        dropVideos()
        endTest()
        window = nil; stage = nil
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
    }

    private func dropVideos() {
        front?.end(); loading?.end()
        front = nil; loading = nil
    }

    private func fit() {
        guard let stage else { return }
        still { for l in [front?.layer, loading?.layer, testLayer] as [CALayer?] { l?.frame = stage.bounds } }
    }

    /// Changes layers with no animation.
    private func still(_ change: () -> Void) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    // MARK: Playing

    static func missing(_ path: String) -> Bool { !FileManager.default.isReadableFile(atPath: path) }

    func whyNot(_ path: String) -> String? {
        if let trouble { return trouble }
        if stage == nil { return "The second screen isn't ready. Check it in Setup." }
        if Self.missing(path) { return "The video file isn't there any more: \((path as NSString).lastPathComponent). Choose it again in Setup." }
        if !setup.sound.isEmpty, !SoundOutputs.all().contains(where: { $0.id == setup.sound }) {
            return "The sound output for bumpers isn't connected. Choose it again in Setup."
        }
        return nil
    }

    func start(_ path: String, loop: Bool) throws {
        guard let stage else { throw ScreenVideoError.displayLost }
        endTest()
        lost = false
        loading?.end()
        let v = Video(URL(fileURLWithPath: path), loop: loop, sound: setup.sound)
        loading = v
        // Under the video that's on screen, which hides it until it's ready.
        still { v.layer.frame = stage.bounds; stage.insertSublayer(v.layer, at: 0) }
    }

    func running() throws -> Bool {
        if lost { throw ScreenVideoError.displayLost }
        guard let v = loading else { return front?.begun ?? false }
        if let e = v.looper?.error { throw ScreenVideoError.cantPlay(e.localizedDescription) }
        guard let item = v.player.currentItem else { return false }
        if item.status == .failed { throw ScreenVideoError.cantPlay(item.error?.localizedDescription ?? "unknown format") }
        guard item.status == .readyToPlay else { return false }
        if !item.tracks.isEmpty, !item.tracks.contains(where: { $0.assetTrack?.mediaType == .video }) { throw ScreenVideoError.cantPlay("it has no picture") }
        guard item.duration.isNumeric, item.duration.seconds > 0 else { throw ScreenVideoError.cantPlay("it has no length") }
        guard v.layer.isReadyForDisplay else { return false }
        if !v.begun { v.begun = true; v.player.play() }
        guard v.player.currentTime().seconds > 0 else { return false }
        // It's moving: bring it over the one before, in one step.
        still { v.layer.zPosition = 1; front?.layer.zPosition = 0 }
        front?.end()
        front = v; loading = nil
        return true
    }

    var timeLeft: Double? {
        guard let v = front, !v.loop else { return nil }
        guard let i = v.player.currentItem, i.duration.isNumeric else { return 0 }
        return max(0, i.duration.seconds - i.currentTime().seconds)
    }

    func clear() {
        dropVideos()
        if bag.isEmpty { return }         // a test's own layer
        sync()                            // anything changed in Setup meanwhile
    }

    // MARK: Test picture

    /// A picture that says which input it should be on, to find the right cable.
    func toggleTest() {
        if testing { endTest(); return }
        guard !busy, let stage, let window else { return }
        let l = CALayer()
        l.frame = stage.bounds
        l.backgroundColor = NSColor(srgbRed: 0.05, green: 0.16, blue: 0.42, alpha: 1).cgColor
        l.borderColor = NSColor.white.cgColor; l.borderWidth = 8
        let t = CATextLayer()
        let h = stage.bounds.height
        t.string = "Cue Live test picture\nInput \(setup.input)"
        t.fontSize = h / 11
        t.alignmentMode = .center
        t.foregroundColor = NSColor.white.cgColor
        t.contentsScale = window.backingScaleFactor
        t.frame = CGRect(x: 0, y: h * 0.36, width: stage.bounds.width, height: h * 0.28)
        l.addSublayer(t)
        still { stage.addSublayer(l) }
        testLayer = l; testing = true
    }

    func endTest() {
        testLayer?.removeFromSuperlayer(); testLayer = nil
        if testing { testing = false }
    }
}
