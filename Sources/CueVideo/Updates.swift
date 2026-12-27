import SwiftUI
import AppKit

/// Looks for a newer Cue Live on the downloads page's release, when the app opens and every few
/// hours after, and says so in the top bar. It never downloads or installs anything by itself.
/// The question carries nothing about this Mac or its setup.
final class Updates: ObservableObject {
    static let shared = Updates()

    struct Release: Equatable { let version: String; let notes: String }

    enum Answer: Equatable { case newer(Release), upToDate, unknown }

    static let page = URL(string: "https://eugeno191-cloud.github.io/cueline-downloads/#live")!
    /// The release a Mac takes its updates from, and the download that has to be in it. Macs before
    /// macOS 14 have their own, so they are never offered a version that won't open there.
    struct Channel: Equatable {
        let tag: String, file: String
        var url: URL { URL(string: "https://api.github.com/repos/eugeno191-cloud/cueline-downloads/releases/tags/\(tag)")! }
        static let regular = Channel(tag: "cue-live", file: "Cue-Live-mac.zip")
        static let olderMacs = Channel(tag: "cue-live-macos12", file: "Cue-Live-mac-macOS12.zip")
        static func of(macOS: Int) -> Channel { macOS >= 14 ? .regular : .olderMacs }
    }
    static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    private static let every: TimeInterval = 6 * 3600

    /// A newer version, whether or not its notice was put away.
    @Published private(set) var newer: Release?
    /// The version whose notice was put away with Not now.
    @Published private var skipped: String?
    /// What the top bar shows.
    var notice: Release? { newer?.version == skipped ? nil : newer }

    private let version: String
    private let channel: Channel
    private let defaults: UserDefaults
    private let session: URLSession
    private var timer: Timer?

    init(version: String = Updates.current, channel: Channel = .of(macOS: ProcessInfo.processInfo.operatingSystemVersion.majorVersion),
         defaults: UserDefaults = .standard, session: URLSession? = nil) {
        self.version = version; self.channel = channel; self.defaults = defaults
        if let session { self.session = session } else {
            let c = URLSessionConfiguration.ephemeral
            c.timeoutIntervalForRequest = 15
            c.httpAdditionalHeaders = ["User-Agent": "update-check"]
            self.session = URLSession(configuration: c)
        }
        skipped = defaults.string(forKey: "updateSkipped")
    }

    func start() {
        guard timer == nil else { return }
        check()
        timer = Timer.scheduledTimer(withTimeInterval: Self.every, repeats: true) { [weak self] _ in self?.check() }
    }

    /// Asks now. No internet, or an answer that makes no sense, changes nothing.
    func check(_ done: ((Answer) -> Void)? = nil) {
        session.dataTask(with: channel.url) { [version, channel] data, response, _ in
            var answer = Answer.unknown
            if (response as? HTTPURLResponse)?.statusCode == 200, let data, let r = Self.read(data, file: channel.file) {
                answer = Self.isNewer(r.version, than: version) ? .newer(r) : .upToDate
            }
            DispatchQueue.main.async {
                switch answer {
                case .newer(let r): if self.newer != r { self.newer = r }
                case .upToDate: if self.newer != nil { self.newer = nil }
                case .unknown: break
                }
                done?(answer)
            }
        }.resume()
    }

    /// Puts the notice away until there's a version after this one.
    func notNow() {
        guard let v = newer?.version else { return }
        skipped = v
        defaults.set(v, forKey: "updateSkipped")
    }

    /// The release's version, from its name ("Cue Live 0.4.0"), once its download is there.
    static func read(_ data: Data, file: String) -> Release? {
        guard let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = d["name"] as? String, let r = name.range(of: #"\d+(\.\d+)+"#, options: .regularExpression),
              let files = d["assets"] as? [[String: Any]], files.contains(where: { $0["name"] as? String == file }) else { return nil }
        return Release(version: String(name[r]), notes: whatsNew(d["body"] as? String ?? ""))
    }

    /// The bulleted lines of the release's notes, at most six.
    private static func whatsNew(_ body: String) -> String {
        body.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("- ") }.prefix(6).map { "• " + $0.dropFirst(2) }.joined(separator: "\n")
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    /// The menu's Check for Updates: says what it found either way.
    func checkFromMenu() {
        check { answer in
            let a = NSAlert()
            switch answer {
            case .newer(let r):
                a.messageText = "Cue Live \(r.version) is ready"
                a.informativeText = "You have \(self.version). " + UpdateNotice.how + UpdateNotice.which
                a.addButton(withTitle: "Open Download Page"); a.addButton(withTitle: "Not Now")
                if a.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(Self.page) }
            case .upToDate:
                a.messageText = "Cue Live is up to date"
                a.informativeText = "You have the newest version, \(self.version)."
                a.runModal()
            case .unknown:
                a.messageText = "Couldn't check for updates"
                a.informativeText = "Check that this Mac is online, then try again."
                a.runModal()
            }
        }
    }
}

/// The top bar's "Update ready". It only opens a small note; nothing pops up over the switcher.
struct UpdateNotice: View {
    static let how = "Download it, quit Cue Live, and drag the new one into Applications. Your setup stays. Best done between services."
    /// Which button to press on the download page, on a Mac that needs the older version.
    static var which: String {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 14 ? "" : " On the page, choose Download for older Macs."
    }
    @ObservedObject var updates = Updates.shared
    @State private var open = false

    var body: some View {
        if let r = updates.notice {
            PillButton(title: "Update ready", icon: "arrow.down.circle.fill", active: true) { open.toggle() }
                .fixedSize()
                .help("Cue Live \(r.version) is ready to download")
                .popover(isPresented: $open, arrowEdge: .bottom) { note(r) }
        }
    }

    func note(_ r: Updates.Release) -> some View {
        VStack(alignment: .leading, spacing: T.s3) {
            Text("Cue Live \(r.version) is ready").font(.sans(15, .bold))
            if !r.notes.isEmpty { Text(r.notes).font(.sans(12)).foregroundStyle(T.inkMuted).fixedSize(horizontal: false, vertical: true) }
            Text("You have \(Updates.current). " + Self.how + Self.which).font(.sans(12)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: T.s2) {
                Button("Open download page") { NSWorkspace.shared.open(Updates.page); open = false }.buttonStyle(CueButton(kind: .primary))
                Button("Not now") { open = false; updates.notNow() }.buttonStyle(CueButton())
                    .help("Hides this until the version after \(r.version)")
            }
        }
        .padding(T.s4).frame(width: 340, alignment: .leading)
        .foregroundStyle(T.ink).background(T.surface)
    }
}
