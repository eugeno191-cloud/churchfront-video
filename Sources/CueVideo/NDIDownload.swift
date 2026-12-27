import SwiftUI

/// Where to get NDI for this Mac. Cue Live only needs NDI's runtime, a small installer of NDI's own.
enum NDIDownload {
    /// NDI's current runtime, which needs macOS 13.
    static let current = URL(string: "https://downloads.ndi.tv/SDK/NDI_SDK_Mac/libNDI_for_Mac.pkg")!
    /// The last one for macOS 12: 6.1.1, built for macOS 11.2 and newer. NDI's site only keeps the
    /// newest, so this is the Internet Archive's copy of NDI's installer, still signed by NDI.
    static let older = URL(string: "https://web.archive.org/web/20250405185722id_/https://downloads.ndi.tv/SDK/NDI_SDK_Mac/libNDI_for_Mac.pkg")!

    static func url(macOS: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion) -> URL { macOS >= 13 ? current : older }

    static func open() { NSWorkspace.shared.open(url()) }
}

extension CueConfig {
    /// Whether anything in the setup shows an NDI picture.
    var usesNDI: Bool {
        (sources.map(\.ndi) + keys.map(\.ndi) + pictures.values.map { $0 }).contains { !($0 ?? "").isEmpty }
    }
}

/// The top bar's "Get NDI", for a setup with NDI pictures on a Mac without NDI. It goes away by
/// itself once NDI is installed.
struct NDINotice: View {
    @EnvironmentObject var store: ConfigStore
    @ObservedObject var ndi = NDIMonitor.shared
    @State private var open = false
    private let again = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    /// Shared with the top bar, which makes room for it.
    static func needed(_ c: CueConfig, _ ndi: NDIMonitor) -> Bool { c.usesNDI && !ndi.hasRuntime }

    var body: some View {
        Group {
            if Self.needed(store.config, ndi) {
                PillButton(title: "Get NDI", icon: "arrow.down.circle.fill", active: true) { open.toggle() }
                    .fixedSize()
                    .help("NDI isn't installed on this Mac, so NDI pictures can't show")
                    .popover(isPresented: $open, arrowEdge: .bottom) { note }
            } else {
                Color.clear.frame(width: 0, height: 0)
            }
        }
        .onAppear(perform: look)
        .onReceive(again) { _ in look() }
    }

    private func look() { if store.config.usesNDI { ndi.lookForRuntime() } }

    private var note: some View {
        VStack(alignment: .leading, spacing: T.s3) {
            Text("NDI isn't installed").font(.sans(15, .bold))
            Text("Camera and graphics pictures that come over NDI need it. This downloads NDI's installer for your version of macOS. Open the file and follow the steps, and the pictures show up by themselves.")
                .font(.sans(12)).fixedSize(horizontal: false, vertical: true)
            Button("Download NDI for macOS \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)") { NDIDownload.open(); open = false }
                .buttonStyle(CueButton(kind: .primary))
        }
        .padding(T.s4).frame(width: 340, alignment: .leading)
        .foregroundStyle(T.ink).background(T.surface)
    }
}
