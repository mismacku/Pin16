import XCTest
@testable import OBDCore

final class FillUpsTests: XCTestCase {

    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func fillUp(_ day: Double, _ gallons: Double, _ odometer: Double, full: Bool = true,
                        price: Double? = nil, seen: Double = 0, raw: Double = 0, shown: Double? = nil) -> FillUp {
        FillUp(date: start.addingTimeInterval(day * 86_400), gallons: gallons, odometer: odometer, isFull: full,
               pricePerGallon: price, milesSeen: seen, rawGallonsSeen: raw, shownGallonsSeen: shown ?? raw)
    }

    // MARK: Tanks

    func testATankIsTheOdometerOverThePumpBetweenTwoFullFillUps() throws {
        let log = FillUpLog([
            fillUp(0, 18, 10_000),
            fillUp(5, 20, 10_300, seen: 240, raw: 15),
        ])
        let tank = try XCTUnwrap(log.tanks.first)
        XCTAssertEqual(log.tanks.count, 1)
        XCTAssertEqual(tank.miles, 300)
        XCTAssertEqual(tank.gallons, 20)
        XCTAssertEqual(try XCTUnwrap(tank.pumpMPG), 15, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(tank.appRawMPG), 16, accuracy: 1e-9)
        XCTAssertEqual(tank.shareSeen, 0.8, accuracy: 1e-9)
        // 240 miles at 15 mpg is 16 gallons burned; the app said 15.
        XCTAssertEqual(try XCTUnwrap(tank.factor), 16.0 / 15.0, accuracy: 1e-9)
        XCTAssertNil(tank.problem)
    }

    func testAPartialFillUpIsAddedIntoTheTankAroundIt() throws {
        let log = FillUpLog([
            fillUp(0, 18, 10_000),
            fillUp(3, 8, 10_150, full: false, seen: 140, raw: 9),
            fillUp(6, 12, 10_320, seen: 150, raw: 10),
        ])
        XCTAssertEqual(log.tanks.count, 1)
        let tank = try XCTUnwrap(log.tanks.first)
        XCTAssertEqual(tank.miles, 320)
        XCTAssertEqual(tank.gallons, 20)
        XCTAssertEqual(tank.milesSeen, 290)
        XCTAssertEqual(tank.rawGallons, 19)
        XCTAssertEqual(try XCTUnwrap(tank.pumpMPG), 16, accuracy: 1e-9)
        // The partial fill-up ends no tank.
        XCTAssertNil(log.tank(endingAt: log.fillUps[1].id))
        XCTAssertNotNil(log.tank(endingAt: log.fillUps[2].id))
    }

    func testTheLogKeepsOdometerOrder() {
        let log = FillUpLog([fillUp(5, 20, 10_300), fillUp(0, 18, 10_000)])
        XCTAssertEqual(log.fillUps.map { $0.odometer }, [10_000, 10_300])
    }

    func testAFirstPartialFillUpStartsNoTank() {
        let log = FillUpLog([fillUp(0, 8, 10_000, full: false), fillUp(5, 20, 10_300, seen: 200, raw: 13)])
        XCTAssertTrue(log.tanks.isEmpty)
    }

    // MARK: Which tanks count

    func testATankTheAppSawLittleOfIsShownButNotUsed() throws {
        let log = FillUpLog([
            fillUp(0, 18, 10_000),
            fillUp(5, 20, 10_300, seen: 100, raw: 6),
        ])
        let tank = try XCTUnwrap(log.tanks.first)
        XCTAssertNotNil(tank.factor)
        XCTAssertFalse(tank.isUsable)
        XCTAssertEqual(tank.problem, "The app saw under half the miles.")
        XCTAssertNil(log.correction)
    }

    func testATankWithFewMilesSeenIsNotUsed() throws {
        let log = FillUpLog([fillUp(0, 1, 10_000), fillUp(1, 1, 10_030, seen: 18, raw: 1)])
        XCTAssertEqual(try XCTUnwrap(log.tanks.first).problem, "The app saw under 20 miles.")
    }

    func testATankTheAppSawNoneOfIsNotUsed() throws {
        let log = FillUpLog([fillUp(0, 18, 10_000), fillUp(5, 20, 10_300)])
        let tank = try XCTUnwrap(log.tanks.first)
        XCTAssertNil(tank.factor)
        XCTAssertNil(tank.appRawMPG)
        XCTAssertEqual(tank.problem, "The app saw none of this tank.")
    }

    func testAFactorFarFromOneIsNotUsed() throws {
        // 300 miles at 15 mpg is 20 gallons; an app that saw 8 suggests 2.5.
        let log = FillUpLog([fillUp(0, 18, 10_000), fillUp(5, 20, 10_300, seen: 300, raw: 8)])
        let tank = try XCTUnwrap(log.tanks.first)
        XCTAssertEqual(try XCTUnwrap(tank.factor), 2.5, accuracy: 1e-9)
        XCTAssertFalse(tank.isUsable)
        XCTAssertNil(log.correction)
    }

    // MARK: The correction

    func testTheCorrectionAveragesTheLastThreeUsableTanks() throws {
        // Each tank is 300 miles on 20 gallons (15 mpg), all seen; raw gallons set the factor.
        let factors = [1.2, 1.0, 1.1, 1.05]
        var fillUps = [fillUp(0, 18, 10_000)]
        for (index, factor) in factors.enumerated() {
            let step = Double(index + 1)
            fillUps.append(fillUp(step, 20, 10_000 + 300 * step, seen: 300, raw: 20 / factor))
        }
        // An unusable tank at the end is left out of the average.
        fillUps.append(fillUp(9, 20, 11_500, seen: 10, raw: 0.6))
        let log = FillUpLog(fillUps)
        let correction = try XCTUnwrap(log.correction)
        XCTAssertEqual(correction.tanks, 3)
        XCTAssertEqual(correction.factor, (1.0 + 1.1 + 1.05) / 3, accuracy: 1e-9)
    }

    func testWithOneUsableTankTheCorrectionIsThatTanksFactor() throws {
        let log = FillUpLog([fillUp(0, 18, 10_000), fillUp(5, 20, 10_300, seen: 300, raw: 20 / 1.08)])
        let correction = try XCTUnwrap(log.correction)
        XCTAssertEqual(correction.tanks, 1)
        XCTAssertEqual(correction.factor, 1.08, accuracy: 1e-9)
    }

    func testNoTanksNoCorrection() {
        XCTAssertNil(FillUpLog().correction)
        XCTAssertNil(FillUpLog([fillUp(0, 18, 10_000)]).correction)
    }

    func testTheFactorChangingMidTankDoesNotFeedBack() throws {
        // The app burns 1 raw gallon every 16 miles. Half the tank is driven at a factor
        // of 1.0 and half at 1.1: the shown gallons differ, the raw ones do not.
        var tally = TankTally()
        tally.add(driveMiles: 0, driveGallons: 0, correction: 1.0)
        tally.add(driveMiles: 160, driveGallons: 10, correction: 1.0)
        tally.add(driveMiles: 0, driveGallons: 0, correction: 1.1)
        tally.add(driveMiles: 160, driveGallons: 11, correction: 1.1)
        XCTAssertEqual(tally.milesSeen, 320, accuracy: 1e-9)
        XCTAssertEqual(tally.rawGallons, 20, accuracy: 1e-9)
        XCTAssertEqual(tally.shownGallons, 21, accuracy: 1e-9)

        var log = FillUpLog([fillUp(0, 18, 10_000)])
        let end = tally.fillUp(date: start.addingTimeInterval(86_400), gallons: 20, odometer: 10_320,
                               isFull: true, pricePerGallon: nil)
        XCTAssertTrue(log.add(end))
        let tank = try XCTUnwrap(log.tanks.first)
        XCTAssertEqual(try XCTUnwrap(tank.appRawMPG), 16, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(tank.appShownMPG), 320.0 / 21, accuracy: 1e-9)
        // 320 miles at the pump's 16 mpg is 20 gallons, as the raw figure said.
        XCTAssertEqual(try XCTUnwrap(tank.factor), 1.0, accuracy: 1e-9)
    }

    // MARK: Cost

    func testCostIsTheGallonsAtThePriceAndTheTanksCostPerMile() throws {
        let log = FillUpLog([
            fillUp(0, 18, 10_000, price: 3.00),
            fillUp(3, 8, 10_150, full: false, price: 3.50),
            fillUp(6, 12, 10_320, price: 3.25),
        ])
        XCTAssertEqual(try XCTUnwrap(log.fillUps[1].cost), 28, accuracy: 1e-9)
        let tank = try XCTUnwrap(log.tanks.first)
        XCTAssertEqual(try XCTUnwrap(tank.cost), 28 + 39, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(tank.costPerMile), 67.0 / 320, accuracy: 1e-9)
    }

    func testATankWithAnUnpricedFillUpHasNoCost() {
        let log = FillUpLog([
            fillUp(0, 18, 10_000, price: 3.00),
            fillUp(3, 8, 10_150, full: false),
            fillUp(6, 12, 10_320, price: 3.25),
        ])
        XCTAssertNil(log.tanks.first?.cost)
        XCTAssertNil(log.tanks.first?.costPerMile)
        XCTAssertNil(log.fillUps[1].cost)
    }

    // MARK: A new entry

    func testAGoodEntryIsValid() {
        let log = FillUpLog([fillUp(0, 18, 10_000)])
        let entry = log.check(gallons: "17,4", odometer: "10310", price: "3.199", date: start.addingTimeInterval(86_400))
        XCTAssertTrue(entry.isValid)
        XCTAssertEqual(entry.gallons, 17.4)
        XCTAssertEqual(entry.odometer, 10_310)
        XCTAssertEqual(entry.pricePerGallon, 3.199)
    }

    func testEmptyFieldsAreNotValidButNotWrongYet() {
        let entry = FillUpLog().check(gallons: "", odometer: " ", price: "", date: start)
        XCTAssertFalse(entry.isValid)
        XCTAssertNil(entry.gallonsProblem)
        XCTAssertNil(entry.odometerProblem)
        XCTAssertNil(entry.priceProblem)
    }

    func testGallonsMustBeMoreThanZeroAndNoMoreThanSixty() {
        let log = FillUpLog()
        XCTAssertNotNil(log.check(gallons: "0", odometer: "1", price: "", date: start).gallonsProblem)
        XCTAssertNotNil(log.check(gallons: "60.1", odometer: "1", price: "", date: start).gallonsProblem)
        XCTAssertNotNil(log.check(gallons: "lots", odometer: "1", price: "", date: start).gallonsProblem)
        XCTAssertTrue(log.check(gallons: "60", odometer: "1", price: "", date: start).isValid)
    }

    func testTheOdometerMustMoveOnButNotTooFar() {
        let log = FillUpLog([fillUp(0, 18, 10_000)])
        let later = start.addingTimeInterval(86_400)
        XCTAssertEqual(log.check(gallons: "10", odometer: "10000", price: "", date: later).odometerProblem,
                       "Must be more than the last fill-up's 10000 miles.")
        XCTAssertEqual(log.check(gallons: "10", odometer: "11501", price: "", date: later).odometerProblem,
                       "That is more than 1500 miles past the last fill-up's 10000. Check the odometer.")
        XCTAssertTrue(log.check(gallons: "10", odometer: "11500", price: "", date: later).isValid)
    }

    func testTheDateCannotBeBeforeTheLastFillUp() {
        let log = FillUpLog([fillUp(1, 18, 10_000)])
        let entry = log.check(gallons: "10", odometer: "10300", price: "", date: start)
        XCTAssertNotNil(entry.dateProblem)
        XCTAssertFalse(entry.isValid)
    }

    func testABadPriceIsWrongAndNoPriceIsFine() {
        let log = FillUpLog()
        XCTAssertNotNil(log.check(gallons: "10", odometer: "5", price: "0", date: start).priceProblem)
        XCTAssertNotNil(log.check(gallons: "10", odometer: "5", price: "x", date: start).priceProblem)
        let entry = log.check(gallons: "10", odometer: "5", price: "", date: start)
        XCTAssertTrue(entry.isValid)
        XCTAssertNil(entry.pricePerGallon)
    }

    func testAddRefusesWhatCheckRefuses() {
        var log = FillUpLog([fillUp(1, 18, 10_000)])
        XCTAssertFalse(log.add(fillUp(2, 10, 9_999)))
        XCTAssertFalse(log.add(fillUp(0, 10, 10_200)))
        XCTAssertFalse(log.add(fillUp(2, 61, 10_200)))
        XCTAssertFalse(log.add(fillUp(2, 10, 12_000)))
        XCTAssertTrue(log.add(fillUp(2, 10, 10_200)))
        XCTAssertEqual(log.fillUps.count, 2)
    }

    // MARK: Removing

    func testRemovingAFillUpPassesWhatTheAppSawOn() {
        var log = FillUpLog([
            fillUp(0, 18, 10_000),
            fillUp(3, 8, 10_150, full: false, seen: 140, raw: 9),
            fillUp(6, 12, 10_320, seen: 150, raw: 10),
        ])
        XCTAssertNil(log.remove(id: log.fillUps[1].id))
        XCTAssertEqual(log.fillUps[1].milesSeen, 290)
        XCTAssertEqual(log.fillUps[1].rawGallonsSeen, 19)

        let handedBack = log.remove(id: log.fillUps[1].id)
        XCTAssertEqual(handedBack?.milesSeen, 290)
        XCTAssertEqual(handedBack?.rawGallons, 19)
        XCTAssertEqual(log.fillUps.count, 1)
    }

    // MARK: The tally

    func testTheTallyAddsOnlyTheIncrease() {
        var tally = TankTally()
        tally.add(driveMiles: 0, driveGallons: 0, correction: 1)
        tally.add(driveMiles: 10, driveGallons: 0.6, correction: 1)
        tally.add(driveMiles: 12, driveGallons: 0.75, correction: 1)
        XCTAssertEqual(tally.milesSeen, 12, accuracy: 1e-9)
        XCTAssertEqual(tally.rawGallons, 0.75, accuracy: 1e-9)
    }

    func testTheTallyCarriesOnAcrossARestartOfTheDriveFigure() {
        var tally = TankTally()
        tally.add(driveMiles: 0, driveGallons: 0, correction: 1.1)
        tally.add(driveMiles: 30, driveGallons: 2.2, correction: 1.1)
        // A new connection: the drive starts again, and the first reading is already past 0.
        tally.add(driveMiles: 0.5, driveGallons: 0.055, correction: 1.1)
        tally.add(driveMiles: 5, driveGallons: 0.33, correction: 1.1)
        XCTAssertEqual(tally.milesSeen, 35, accuracy: 1e-9)
        XCTAssertEqual(tally.shownGallons, 2.53, accuracy: 1e-9)
        XCTAssertEqual(tally.rawGallons, 2.3, accuracy: 1e-9)
    }

    func testTheTallyCarriesOnAcrossALaunch() throws {
        var tally = TankTally()
        tally.add(driveMiles: 40, driveGallons: 2, correction: 1)
        let data = try JSONEncoder().encode(tally)
        var restored = try JSONDecoder().decode(TankTally.self, from: data)
        XCTAssertEqual(restored.milesSeen, 40)
        // After a launch the drive figures start from nothing again.
        restored.add(driveMiles: 3, driveGallons: 0.2, correction: 1)
        XCTAssertEqual(restored.milesSeen, 43, accuracy: 1e-9)
    }

    func testPassedMilesAreNotCounted() {
        var tally = TankTally()
        tally.add(driveMiles: 10, driveGallons: 0.5, correction: 1)
        // The demo: its drive starts from nothing and is followed but not counted.
        tally.pass(driveMiles: 0, driveGallons: 0)
        tally.pass(driveMiles: 4, driveGallons: 0.3)
        // The truck again, a new drive.
        tally.add(driveMiles: 0, driveGallons: 0, correction: 1)
        tally.add(driveMiles: 2, driveGallons: 0.1, correction: 1)
        XCTAssertEqual(tally.milesSeen, 12, accuracy: 1e-9)
        XCTAssertEqual(tally.rawGallons, 0.6, accuracy: 1e-9)
    }

    func testStartingAgainKeepsFollowingTheDrive() {
        var tally = TankTally()
        tally.add(driveMiles: 50, driveGallons: 3, correction: 1)
        tally.startAgain()
        tally.add(driveMiles: 52, driveGallons: 3.1, correction: 1)
        XCTAssertEqual(tally.milesSeen, 2, accuracy: 1e-9)
        XCTAssertEqual(tally.rawGallons, 0.1, accuracy: 1e-9)
    }

    // MARK: Made-up data

    func testTheSampleLogGivesACorrectionNearOnePointOhSix() throws {
        let log = FillUpLog.sample(now: start)
        XCTAssertEqual(log.fillUps.count, 4)
        XCTAssertEqual(log.fillUps.filter { !$0.isFull }.count, 1)
        XCTAssertEqual(log.tanks.count, 2)
        XCTAssertTrue(log.tanks.allSatisfy { $0.isUsable && $0.shareSeen > 0.8 })
        let correction = try XCTUnwrap(log.correction)
        XCTAssertEqual(correction.factor, 1.06, accuracy: 0.005)
        XCTAssertEqual(correction.tanks, 2)
    }
}
