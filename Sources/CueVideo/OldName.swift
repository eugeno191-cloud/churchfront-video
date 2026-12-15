import AppKit

/// Cue Live is a modified version of Churchfront Video (see NOTICE), and was first shared
/// under that name. It uses the same setup folder, so a setup made there carries over.
enum OldName {
    static let bundleID = "com.churchfront.cuevideo"

    /// The first time Cue Live opens on a Mac that ran the app under its old name, copies that
    /// app's small settings (the setup file is shared already). The old ones are left alone.
    static func bringSettings(to d: UserDefaults = .standard, from old: [String: Any]? = nil) {
        guard old != nil || Bundle.main.bundleIdentifier == "org.localchurch.cuelive", !d.bool(forKey: "broughtSettings") else { return }
        for (k, v) in old ?? d.persistentDomain(forName: bundleID) ?? [:] where !k.hasPrefix("NSWindow") && d.object(forKey: k) == nil { d.set(v, forKey: k) }
        d.set(true, forKey: "broughtSettings")
    }

    /// Both apps open would both drive the same switcher and cameras.
    static func warnIfOpen() {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else { return }
        DispatchQueue.main.async {
            let a = NSAlert()
            a.messageText = "Churchfront Video is open too"
            a.informativeText = "Quit Churchfront Video, so that only Cue Live controls the switcher and cameras."
            a.runModal()
        }
    }
}
