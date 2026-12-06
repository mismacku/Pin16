import Foundation

/// One fill-up as the owner typed it at the pump, with what the app saw of the miles and
/// fuel since the fill-up before it.
///
/// The app's gallons are kept both before the fuel correction was applied and as they
/// were shown. The correction a tank suggests is worked out from the first, so a factor
/// changed by one fill-up does not feed back into the next.
public struct FillUp: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var date: Date
    /// US gallons pumped.
    public var gallons: Double
    /// The truck's odometer, in miles.
    public var odometer: Double
    /// Filled to the first click of the nozzle. Only a full fill-up ends a tank.
    public var isFull: Bool
    /// Dollars a gallon, if the owner gave it.
    public var pricePerGallon: Double?
    /// Miles the app saw since the fill-up before.
    public var milesSeen: Double
    /// Gallons the app estimated over those miles, before the fuel correction.
    public var rawGallonsSeen: Double
    /// The same gallons as the app showed them, with the correction in effect at the time.
    public var shownGallonsSeen: Double

    public init(id: UUID = UUID(), date: Date, gallons: Double, odometer: Double, isFull: Bool,
                pricePerGallon: Double? = nil, milesSeen: Double = 0, rawGallonsSeen: Double = 0,
                shownGallonsSeen: Double = 0) {
        self.id = id
        self.date = date
        self.gallons = gallons
        self.odometer = odometer
        self.isFull = isFull
        self.pricePerGallon = pricePerGallon
        self.milesSeen = milesSeen
        self.rawGallonsSeen = rawGallonsSeen
        self.shownGallonsSeen = shownGallonsSeen
    }

    /// Dollars paid, when the price was given.
    public var cost: Double? {
        pricePerGallon.map { $0 * gallons }
    }
}

/// The miles between two full fill-ups, what the pump says they took, and what the app
/// saw of them.
public struct Tank: Identifiable, Equatable, Sendable {
    /// The fill-up that ends the tank.
    public var id: UUID { end.id }
    public var start: FillUp
    public var end: FillUp

    /// Odometer miles from one full fill-up to the next.
    public var miles: Double
    /// Everything pumped after the earlier full fill-up, up to and including the later
    /// one, so a partial fill-up in between is counted.
    public var gallons: Double
    public var milesSeen: Double
    public var rawGallons: Double
    public var shownGallons: Double
    /// Dollars paid for the tank's gallons, when every fill-up in it has a price.
    public var cost: Double?

    /// The tank's true mpg, from the odometer and the pump.
    public var pumpMPG: Double? {
        guard miles > 0, gallons > 0 else { return nil }
        return miles / gallons
    }

    /// The app's own mpg over the miles it saw, before the correction.
    public var appRawMPG: Double? {
        guard milesSeen > 0, rawGallons > 0 else { return nil }
        return milesSeen / rawGallons
    }

    /// The app's mpg over the miles it saw, as it showed it at the time.
    public var appShownMPG: Double? {
        guard milesSeen > 0, shownGallons > 0 else { return nil }
        return milesSeen / shownGallons
    }

    /// The part of the tank's miles the app saw, 0 to 1.
    public var shareSeen: Double {
        guard miles > 0 else { return 0 }
        return min(max(milesSeen / miles, 0), 1)
    }

    /// The correction this tank suggests: the fuel the truck really burned over the miles
    /// the app saw (those miles at the pump's mpg) over the app's uncorrected gallons.
    /// Nil when there is nothing to divide.
    public var factor: Double? {
        guard let pump = pumpMPG, milesSeen > 0, rawGallons > 0 else { return nil }
        return milesSeen / pump / rawGallons
    }

    /// Why the tank is not used for the correction, in a few words, or nil if it is.
    public var problem: String? {
        guard let factor = factor else {
            return "The app saw none of this tank."
        }
        if milesSeen < FillUpLog.minimumMilesSeen {
            return "The app saw under \(Int(FillUpLog.minimumMilesSeen)) miles."
        }
        if shareSeen < FillUpLog.minimumShareSeen {
            return "The app saw under half the miles."
        }
        if !FillUpLog.usableFactors.contains(factor) {
            return "Too far from the pump to trust (×" + String(format: "%.2f", factor) + ")."
        }
        return nil
    }

    /// Used for the correction.
    public var isUsable: Bool {
        problem == nil
    }

    /// Dollars a mile, when the cost is known.
    public var costPerMile: Double? {
        guard let cost = cost, miles > 0 else { return nil }
        return cost / miles
    }
}

/// The fuel correction the log suggests, and how many tanks it rests on.
public struct FillUpCorrection: Equatable, Sendable {
    public var factor: Double
    public var tanks: Int
}

/// What a new fill-up as typed would be, and what is wrong with each field.
public struct FillUpEntry: Equatable, Sendable {
    public var gallons: Double?
    public var odometer: Double?
    public var pricePerGallon: Double?
    public var gallonsProblem: String?
    public var odometerProblem: String?
    public var priceProblem: String?
    public var dateProblem: String?

    /// Every field can be used.
    public var isValid: Bool {
        gallons != nil && odometer != nil
            && gallonsProblem == nil && odometerProblem == nil && priceProblem == nil && dateProblem == nil
    }
}

/// The owner's fill-ups in odometer order, and the arithmetic that follows from them.
public struct FillUpLog: Codable, Equatable, Sendable {

    /// A tank is only used for the correction when the app saw at least this share of its
    /// miles, and at least this many miles: a few miles say little about a tank.
    public static let minimumShareSeen = 0.5
    public static let minimumMilesSeen = 20.0
    /// A suggested factor outside this is something gone wrong (a missed fill-up, a
    /// mistyped odometer), not the airflow meter.
    public static let usableFactors = 0.7...1.4
    /// How many of the latest usable tanks the correction averages.
    public static let tanksAveraged = 3
    /// The most a fill-up can be: well over the truck's tank, under any mistyped figure.
    public static let mostGallons = 60.0
    /// The most miles from one fill-up to the next before it is taken as a typing slip.
    public static let mostMilesBetween = 1500.0
    /// The most an odometer can read.
    public static let mostOdometer = 999_999.0
    /// The most a gallon can cost, for a price typed in.
    public static let mostPricePerGallon = 20.0

    public private(set) var fillUps: [FillUp]

    public init(_ fillUps: [FillUp] = []) {
        self.fillUps = fillUps.sorted { $0.odometer < $1.odometer }
    }

    /// The fill-up a new one follows.
    public var last: FillUp? {
        fillUps.last
    }

    /// Every tank between two full fill-ups, oldest first.
    public var tanks: [Tank] {
        var result: [Tank] = []
        var start: FillUp?
        var gallons = 0.0
        var milesSeen = 0.0
        var raw = 0.0
        var shown = 0.0
        var cost: Double? = 0
        for fillUp in fillUps {
            if start != nil {
                gallons += fillUp.gallons
                milesSeen += fillUp.milesSeen
                raw += fillUp.rawGallonsSeen
                shown += fillUp.shownGallonsSeen
                if let sum = cost, let paid = fillUp.cost {
                    cost = sum + paid
                } else {
                    cost = nil
                }
            }
            guard fillUp.isFull else { continue }
            if let begin = start {
                result.append(Tank(
                    start: begin, end: fillUp, miles: fillUp.odometer - begin.odometer, gallons: gallons,
                    milesSeen: milesSeen, rawGallons: raw, shownGallons: shown, cost: cost
                ))
            }
            start = fillUp
            gallons = 0
            milesSeen = 0
            raw = 0
            shown = 0
            cost = 0
        }
        return result
    }

    /// The tank a fill-up ends, if it ends one.
    public func tank(endingAt id: UUID) -> Tank? {
        tanks.first { $0.id == id }
    }

    /// The average of the latest usable tanks' factors, or nil with none.
    public var correction: FillUpCorrection? {
        let factors = tanks.filter { $0.isUsable }.compactMap { $0.factor }.suffix(Self.tanksAveraged)
        guard !factors.isEmpty else { return nil }
        return FillUpCorrection(factor: factors.reduce(0, +) / Double(factors.count), tanks: factors.count)
    }

    /// Reads a new fill-up as typed. An empty field has no value and no problem: there
    /// is nothing wrong with it yet, but it cannot be saved. An empty price is no price.
    public func check(gallons: String, odometer: String, price: String, date: Date) -> FillUpEntry {
        var entry = FillUpEntry()
        let gallonsText = gallons.trimmingCharacters(in: .whitespaces)
        if !gallonsText.isEmpty {
            if let value = NumberEntry.parse(gallonsText), value > 0, value <= Self.mostGallons {
                entry.gallons = value
            } else {
                entry.gallonsProblem = "Enter the gallons pumped, more than 0 and no more than \(Int(Self.mostGallons))."
            }
        }

        let odometerText = odometer.trimmingCharacters(in: .whitespaces)
        if !odometerText.isEmpty {
            if let value = NumberEntry.parse(odometerText), value >= 0, value <= Self.mostOdometer {
                entry.odometerProblem = odometerProblem(value)
                if entry.odometerProblem == nil {
                    entry.odometer = value
                }
            } else {
                entry.odometerProblem = "Enter the odometer in miles."
            }
        }

        let priceText = price.trimmingCharacters(in: .whitespaces)
        if !priceText.isEmpty {
            if let value = NumberEntry.parse(priceText), value > 0, value <= Self.mostPricePerGallon {
                entry.pricePerGallon = value
            } else {
                entry.priceProblem = "Enter the price a gallon in dollars, or leave it empty."
            }
        }

        if let before = last, date < before.date {
            entry.dateProblem = "The fill-up before was on "
                + before.date.formatted(date: .abbreviated, time: .omitted) + ": this one cannot be earlier."
        }
        return entry
    }

    /// Why an odometer reading cannot follow the last fill-up, or nil if it can.
    private func odometerProblem(_ value: Double) -> String? {
        guard let before = last else { return nil }
        let previous = NumberEntry.text(before.odometer)
        if value <= before.odometer {
            return "Must be more than the last fill-up's \(previous) miles."
        }
        if value - before.odometer > Self.mostMilesBetween {
            return "That is more than \(Int(Self.mostMilesBetween)) miles past the last fill-up's \(previous). Check the odometer."
        }
        return nil
    }

    /// Adds a fill-up that follows the last one. One that does not (an odometer not
    /// past the last, a date before it, gallons out of range) is refused with false.
    @discardableResult
    public mutating func add(_ fillUp: FillUp) -> Bool {
        guard fillUp.gallons > 0, fillUp.gallons <= Self.mostGallons,
              fillUp.odometer >= 0, fillUp.odometer <= Self.mostOdometer,
              odometerProblem(fillUp.odometer) == nil else { return false }
        if let before = last, fillUp.date < before.date { return false }
        fillUps.append(fillUp)
        return true
    }

    /// Removes a fill-up. What the app saw up to it is not lost: it is added to the
    /// fill-up after it, or, for the last one, handed back for the running tally.
    @discardableResult
    public mutating func remove(id: UUID) -> TankTally? {
        guard let index = fillUps.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = fillUps.remove(at: index)
        if index < fillUps.count {
            fillUps[index].milesSeen += removed.milesSeen
            fillUps[index].rawGallonsSeen += removed.rawGallonsSeen
            fillUps[index].shownGallonsSeen += removed.shownGallonsSeen
            return nil
        }
        return TankTally(milesSeen: removed.milesSeen, rawGallons: removed.rawGallonsSeen,
                         shownGallons: removed.shownGallonsSeen)
    }

    // MARK: Made-up data

    /// A made-up log for screenshots: four fill-ups about 300 miles apart, one of them
    /// partial, with the app having seen most of each tank. Its correction comes to 1.06.
    public static func sample(now: Date = Date()) -> FillUpLog {
        let day = 86_400.0
        /// A fill-up whose app figures give `factor` over `seen` miles at `pump` mpg.
        func fillUp(_ daysAgo: Double, _ gallons: Double, _ odometer: Double, full: Bool, price: Double,
                    seen: Double, pump: Double, factor: Double) -> FillUp {
            let raw = seen > 0 ? seen / pump / factor : 0
            return FillUp(
                date: now.addingTimeInterval(-daysAgo * day), gallons: gallons, odometer: odometer, isFull: full,
                pricePerGallon: price, milesSeen: seen, rawGallonsSeen: raw, shownGallonsSeen: raw
            )
        }
        // Tank one: 304 miles on 20.3 gallons. Tank two: 297 miles on 9.1 + 10.4 gallons,
        // with a partial fill-up part way.
        let firstPump = 304.0 / 20.3
        let secondPump = 297.0 / 19.5
        return FillUpLog([
            fillUp(19, 18.7, 48_212, full: true, price: 3.19, seen: 0, pump: 1, factor: 1),
            fillUp(12, 20.3, 48_516, full: true, price: 3.24, seen: 262, pump: firstPump, factor: 1.05),
            fillUp(7, 9.1, 48_661, full: false, price: 3.29, seen: 131, pump: secondPump, factor: 1.07),
            fillUp(2, 10.4, 48_813, full: true, price: 3.15, seen: 140, pump: secondPump, factor: 1.07),
        ])
    }
}

/// The running totals since the last fill-up: the miles the app saw and the fuel it
/// estimated over them.
///
/// It follows the drive computer's running figures for the current drive, which start
/// again at each connection, and adds only what they grew by since the last call.
public struct TankTally: Codable, Equatable, Sendable {
    public private(set) var milesSeen: Double
    /// Gallons before the fuel correction.
    public private(set) var rawGallons: Double
    /// Gallons as shown, with the correction in effect at the time.
    public private(set) var shownGallons: Double

    /// The drive figures at the last call. Not kept between launches, where the drive
    /// figures start again from nothing.
    private var lastMiles: Double?
    private var lastGallons: Double?

    enum CodingKeys: String, CodingKey {
        case milesSeen, rawGallons, shownGallons
    }

    public init(milesSeen: Double = 0, rawGallons: Double = 0, shownGallons: Double = 0) {
        self.milesSeen = milesSeen
        self.rawGallons = rawGallons
        self.shownGallons = shownGallons
    }

    /// Adds what the current drive grew by since the last call. `driveMiles` and
    /// `driveGallons` are `TripComputer`'s miles and US gallons; its gallons already carry
    /// `correction`, which is taken back out here. A figure that went down means a new
    /// drive started, and all of the new drive's figures are added.
    public mutating func add(driveMiles: Double, driveGallons: Double, correction: Double) {
        let (miles, gallons) = growth(driveMiles: driveMiles, driveGallons: driveGallons)
        milesSeen += miles
        shownGallons += gallons
        if correction > 0 {
            rawGallons += gallons / correction
        }
    }

    /// Follows the drive figures without adding them, for miles that are not the truck's
    /// (the demo, a recording played back).
    public mutating func pass(driveMiles: Double, driveGallons: Double) {
        _ = growth(driveMiles: driveMiles, driveGallons: driveGallons)
    }

    /// Starts the totals again from nothing, from the drive figures as they stand.
    public mutating func startAgain() {
        milesSeen = 0
        rawGallons = 0
        shownGallons = 0
    }

    /// What the drive figures grew by since the last call, and notes them for the next.
    private mutating func growth(driveMiles: Double, driveGallons: Double) -> (Double, Double) {
        let miles = max(driveMiles, 0)
        let gallons = max(driveGallons, 0)
        defer {
            lastMiles = miles
            lastGallons = gallons
        }
        guard let beforeMiles = lastMiles, let beforeGallons = lastGallons,
              miles >= beforeMiles, gallons >= beforeGallons else {
            return (miles, gallons)
        }
        return (miles - beforeMiles, gallons - beforeGallons)
    }

    /// The fill-up with what the tally holds since the one before.
    public func fillUp(id: UUID = UUID(), date: Date, gallons: Double, odometer: Double, isFull: Bool,
                       pricePerGallon: Double?) -> FillUp {
        FillUp(id: id, date: date, gallons: gallons, odometer: odometer, isFull: isFull,
               pricePerGallon: pricePerGallon, milesSeen: milesSeen, rawGallonsSeen: rawGallons,
               shownGallonsSeen: shownGallons)
    }

    /// Adds figures handed back by a removed fill-up.
    public mutating func absorb(_ other: TankTally) {
        milesSeen += other.milesSeen
        rawGallons += other.rawGallons
        shownGallons += other.shownGallons
    }
}
