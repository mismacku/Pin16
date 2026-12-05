import XCTest
@testable import OBDCore

final class AlarmsTests: XCTestCase {

    private let fluid = GaugeLimit(caution: 220, danger: 250)
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// Feeds readings a second apart and gives back the levels raised, nil where none was.
    private func run(_ watch: inout AlarmWatch, _ readings: [Double], from second: Double = 0) -> [GaugeLevel?] {
        readings.enumerated().map { index, shown in
            let time = start.addingTimeInterval(second + Double(index))
            return watch.observe(field: "atf_temp", shown: shown, limit: fluid, at: time)?.level
        }
    }

    func testRaisesOnEnteringCautionAndAgainOnDanger() {
        var watch = AlarmWatch(isConnected: true)
        XCTAssertEqual(run(&watch, [180, 215, 221, 230, 251, 252]),
                       [nil, nil, .caution, nil, .danger, nil])
    }

    func testStraightToDangerIsOneAlarm() {
        var watch = AlarmWatch(isConnected: true)
        XCTAssertEqual(run(&watch, [200, 260, 261]), [nil, .danger, nil])
    }

    func testHoveringAtALimitDoesNotChatter() {
        var watch = AlarmWatch(isConnected: true)
        // The margin is a quarter of 220 to 250: 7.5 °F.
        XCTAssertEqual(AlarmWatch.margin(for: fluid), 7.5)
        XCTAssertEqual(run(&watch, [219, 220, 219, 221, 215, 220, 212, 220]),
                       [nil, .caution, nil, nil, nil, nil, nil, .caution])
    }

    func testDangerRearmsOnlyBelowItsMargin() {
        var watch = AlarmWatch(isConnected: true)
        XCTAssertEqual(run(&watch, [250, 249, 250, 243, 250, 230, 210, 225]),
                       [.danger, nil, nil, nil, nil, nil, nil, .caution])
        var again = AlarmWatch(isConnected: true)
        XCTAssertEqual(run(&again, [250, 242, 250]), [.danger, nil, .danger])
    }

    func testFallingBackSaysNothing() {
        var watch = AlarmWatch(isConnected: true)
        XCTAssertEqual(run(&watch, [255, 230, 200]), [.danger, nil, nil])
    }

    func testADangerIsRepeatedEveryThirtySeconds() {
        var watch = AlarmWatch(isConnected: true)
        let first = watch.observe(field: "atf_temp", shown: 255, limit: fluid, at: start)
        XCTAssertEqual(first?.isReminder, false)
        XCTAssertNil(watch.observe(field: "atf_temp", shown: 255, limit: fluid, at: start.addingTimeInterval(29)))
        let reminder = watch.observe(field: "atf_temp", shown: 256, limit: fluid, at: start.addingTimeInterval(30))
        XCTAssertEqual(reminder?.level, .danger)
        XCTAssertEqual(reminder?.isReminder, true)
        XCTAssertEqual(reminder?.shown, 256)
        XCTAssertNil(watch.observe(field: "atf_temp", shown: 256, limit: fluid, at: start.addingTimeInterval(59)))
        XCTAssertNotNil(watch.observe(field: "atf_temp", shown: 256, limit: fluid, at: start.addingTimeInterval(60)))
        // Just under danger, inside the margin: no reminder, since the danger is not on now.
        XCTAssertNil(watch.observe(field: "atf_temp", shown: 248, limit: fluid, at: start.addingTimeInterval(120)))
    }

    func testCautionIsNotRepeated() {
        var watch = AlarmWatch(isConnected: true)
        XCTAssertEqual(run(&watch, [230]), [.caution])
        XCTAssertEqual(run(&watch, [230, 231], from: 100), [nil, nil])
    }

    func testNothingWhileNotConnectedAndDisconnectingForgets() {
        var watch = AlarmWatch()
        XCTAssertEqual(run(&watch, [255, 256]), [nil, nil])
        watch.isConnected = true
        XCTAssertEqual(run(&watch, [255, 256]), [.danger, nil])
        watch.isConnected = false
        watch.isConnected = true
        XCTAssertEqual(run(&watch, [255]), [.danger])
    }

    func testFieldsAreWatchedApartAndCanBeForgotten() {
        var watch = AlarmWatch(isConnected: true)
        let rpm = GaugeLimit(caution: 5000, danger: 5500)
        XCTAssertNotNil(watch.observe(field: "rpm", shown: 5100, limit: rpm, at: start))
        XCTAssertNotNil(watch.observe(field: "atf_temp", shown: 225, limit: fluid, at: start))
        XCTAssertNil(watch.observe(field: "rpm", shown: 5100, limit: rpm, at: start))
        watch.forget(field: "rpm")
        XCTAssertEqual(watch.observe(field: "rpm", shown: 5100, limit: rpm, at: start)?.field, "rpm")
        XCTAssertNil(watch.observe(field: "atf_temp", shown: 225, limit: fluid, at: start))
    }

    func testIgnoresReadingsThatAreNotNumbers() {
        var watch = AlarmWatch(isConnected: true)
        XCTAssertNil(watch.observe(field: "atf_temp", shown: .nan, limit: fluid, at: start))
        XCTAssertNil(watch.observe(field: "atf_temp", shown: .infinity, limit: fluid, at: start))
    }

    func testWords() {
        XCTAssertEqual(AlarmWords.banner(title: "Transmission fluid", value: "255", unit: "°F"),
                       "Transmission fluid 255 °F")
        XCTAssertEqual(AlarmWords.spoken(title: "Transmission fluid", level: .danger, value: "255", unit: "°F"),
                       "Transmission fluid hot. 255 degrees.")
        XCTAssertEqual(AlarmWords.spoken(title: "Coolant", level: .caution, value: "222", unit: "°F"),
                       "Coolant warm. 222 degrees.")
        XCTAssertEqual(AlarmWords.spoken(title: "Engine speed", level: .danger, value: "5,600", unit: "rpm"),
                       "Engine speed too high. 5,600 R P M.")
        XCTAssertEqual(AlarmWords.spoken(title: "Boost (estimated)", level: .caution, value: "7.8", unit: "psi"),
                       "Boost (estimated) high. 7.8 P S I.")
        XCTAssertEqual(AlarmWords.banner(title: "Lock-up", value: "On", unit: ""), "Lock-up On")
    }

    func testNumberEntry() {
        XCTAssertEqual(NumberEntry.parse("220"), 220)
        XCTAssertEqual(NumberEntry.parse(" 7.5 "), 7.5)
        XCTAssertEqual(NumberEntry.parse("7,5"), 7.5)
        XCTAssertEqual(NumberEntry.parse("220."), 220)
        XCTAssertNil(NumberEntry.parse(""))
        XCTAssertNil(NumberEntry.parse("abc"))
        XCTAssertNil(NumberEntry.parse("inf"))

        XCTAssertEqual(NumberEntry.text(5500), "5500")
        XCTAssertEqual(NumberEntry.text(7.5), "7.5")
        XCTAssertEqual(NumberEntry.text(1.02), "1.02")

        XCTAssertNil(NumberEntry.limitProblem(caution: "220", danger: "250"))
        XCTAssertEqual(NumberEntry.limitProblem(caution: "250", danger: "250"), "Caution must be below danger.")
        XCTAssertEqual(NumberEntry.limitProblem(caution: "", danger: "250"), "Enter a number for each.")
    }
}
