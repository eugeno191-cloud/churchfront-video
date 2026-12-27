import XCTest
import SwiftUI
@testable import CueVideo
@testable import CueATEM

final class ZPictureTests: XCTestCase {
    @MainActor func testPicture() throws {
        let j = #"{"nRetVal":0,"stValue":{"bAutoTilt":1,"bAutoZoom":1,"nSensitivity":2,"nSpeed":2,"stSelect":{"bEnable":0},"bEnable":1,"nCenterPos":1,"nBodyPos":{"emBodyPosMod":0},"nHeadRoomRatio":3}}"#
        let s = try XCTUnwrap(CameraTrackingSettings(Data(j.utf8)))
        let c = CameraTrackingControls(camera: UUID(), settings: s)
        let v = HStack(alignment: .top, spacing: 30) { c.frame(width: 140); c.all }.padding(20).background(T.surface)
        let h = NSHostingView(rootView: v); h.frame = CGRect(origin: .zero, size: h.fittingSize); h.layoutSubtreeIfNeeded()
        let r = try XCTUnwrap(h.bitmapImageRepForCachingDisplay(in: h.bounds)); h.cacheDisplay(in: h.bounds, to: r)
        let png = try XCTUnwrap(r.representation(using: .png, properties: [:]))
        print("PNGSTART"); print(png.base64EncodedString(options: .lineLength76Characters)); print("PNGEND")
    }
}
