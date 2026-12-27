import XCTest
import SwiftUI
@testable import CueVideo
import CueATEM

/// Temporary, on the test branch only: prints the settings sheet as a picture.
@MainActor final class SheetLookTests: XCTestCase {
    func testLook() throws {
        for own in [false, true] {
            var c = PTZCamera(); c.name = "Follow Cam"
            if own { c.ownTracking = OwnTracking(make: .fomako) }
            var s = PTZShot(name: "Pulpit", PTZPosition(pan: 0, tilt: 0, zoom: 0))
            s.tracking = ShotTracking(start: true, size: own ? nil : "waist", headroom: own ? nil : 1, speed: own ? nil : 1.25)
            c.shots = [s]
            let v = NSHostingView(rootView: ShotTrackingSheet(edit: TrackingEdit(camera: c, item: .shot(s))).environmentObject(Booth.shared.store).background(Color(nsColor: .windowBackgroundColor)))
            v.frame = NSRect(origin: .zero, size: v.fittingSize)
            let w = NSWindow(contentRect: v.frame, styleMask: [.titled], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false; w.contentView = v
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            let rep = try XCTUnwrap(v.bitmapImageRepForCachingDisplay(in: v.bounds))
            v.cacheDisplay(in: v.bounds, to: rep)
            let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
            print("LOOK\(own ? 1 : 0) " + png.base64EncodedString())
        }
    }
}
