import XCTest
@testable import CueATEM

/// Knowing when a camera sent to a shot has got there, and keeping tracking settings with a shot.
final class ShotTrackingTests: XCTestCase {
    private func at(_ pan: Int) -> PTZPosition { PTZPosition(pan: pan, tilt: 0, zoom: 3000) }

    /// Runs readings 0.25 s apart; the time it answered, and what.
    private func run(_ reading: (Double) -> PTZPosition?) -> (t: Double, answer: ArrivalWatch.Answer) {
        var w = ArrivalWatch(), t = 0.0
        while true {
            let a = w.step(reading(t), at: t)
            if a != .moving { return (t, a) }
            t += 0.25
        }
    }

    func testItArrivesOnceItHoldsStill() {
        let r = run { self.at(Int(min($0, 3) * 1000)) }   // moves for 3 s
        XCTAssertEqual(r.answer, .arrived)
        XCTAssertGreaterThanOrEqual(r.t, 3.5)
        XCTAssertLessThanOrEqual(r.t, 4)
    }

    func testACameraSlowToSetOffHasNotArrived() {
        let r = run { self.at($0 < 1 ? 0 : Int(min($0 - 1, 2) * 1000)) }
        XCTAssertGreaterThanOrEqual(r.t, 3.5)
    }

    func testAlreadyThereTakesAMoment() {
        let r = run { _ in self.at(500) }
        XCTAssertEqual(r.answer, .arrived)
        XCTAssertEqual(r.t, 1.5, accuracy: 0.01)
    }

    func testASlowCreepIsStillMoving() {
        let r = run { self.at(Int(min($0, 4) * 40)) }
        XCTAssertGreaterThanOrEqual(r.t, 4)
    }

    func testACameraThatNeverSaysGetsFiveSeconds() {
        let r = run { _ in nil }
        XCTAssertEqual(r.answer, .arrived)
        XCTAssertEqual(r.t, 5, accuracy: 0.01)
    }

    func testOneThatNeverStopsIsGivenUpOn() {
        let r = run { self.at(Int($0 * 1000)) }
        XCTAssertEqual(r.answer, .gaveUp)
        XCTAssertEqual(r.t, 20, accuracy: 0.01)
    }

    func testSettingsAreKeptWithShotsAndPresets() throws {
        let json = #"{"host":"1.2.3.4","shots":[{"name":"Old","pan":1,"tilt":2,"zoom":3},{"name":"Pulpit","tracking":{"start":true,"speed":9}}]}"#
        var c = try JSONDecoder().decode(PTZCamera.self, from: Data(json.utf8))
        XCTAssertNil(c.shots[0].tracking)
        XCTAssertEqual(c.shots[1].tracking, ShotTracking(start: true, speed: 4))
        XCTAssertTrue(c.presetTracking.isEmpty)
        c.presetTracking[3] = ShotTracking(size: "waist", headroom: -1)
        XCTAssertEqual(try JSONDecoder().decode(PTZCamera.self, from: JSONEncoder().encode(c)), c)
    }
}
