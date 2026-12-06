import Foundation

/// Where the fuel trims sit across engine speed and load: for each cell of a grid, the
/// time-weighted average long-term, short-term and total trim of each bank, and how many
/// seconds of driving that average rests on.
///
/// A positive trim is the engine computer adding fuel because the mixture read lean
/// there; a negative one is it taking fuel away because it read rich. Only moments with
/// the engine running and warm count: a cold engine runs rich on purpose and its trims
/// say nothing about the tune.
///
/// Values are taken in the rules file's own units (rpm, percent, °C). The map is a plain
/// value, kept between launches by the app as JSON.
public struct TrimMap: Codable, Equatable, Sendable {

    // MARK: The grid

    /// The lower edge of each engine-speed column, in rpm. The first column also takes
    /// anything below its upper edge and the last everything above its lower edge.
    public static let rpmEdges: [Double] = stride(from: 500.0, through: 6000.0, by: 500.0).map { $0 }
    /// The lower edge of each load row, in percent. The last row also takes anything
    /// above 100%.
    public static let loadEdges: [Double] = stride(from: 0.0, through: 90.0, by: 10.0).map { $0 }

    public static var columnCount: Int { rpmEdges.count }
    public static var rowCount: Int { loadEdges.count }

    /// Engine speed at or above which the engine counts as running.
    public static let runningRPM = 400.0
    /// Coolant temperature at or above which the engine counts as warm, in °C.
    public static let warmCoolant = 70.0
    /// The longest a single moment can stand for, in seconds: a longer gap is the link
    /// dropping out, and is not guessed at.
    public static let longestStep: TimeInterval = 1

    /// One cell of the grid: a column of engine speed and a row of load.
    public struct Place: Hashable, Codable, Sendable {
        public var column: Int
        public var row: Int

        public init(column: Int, row: Int) {
            self.column = column
            self.row = row
        }
    }

    /// The column an engine speed falls in.
    public static func column(rpm: Double) -> Int {
        band(of: rpm, edges: rpmEdges)
    }

    /// The row a load falls in.
    public static func row(load: Double) -> Int {
        band(of: load, edges: loadEdges)
    }

    /// The last band whose lower edge is at or below `value`, or the first band.
    private static func band(of value: Double, edges: [Double]) -> Int {
        var index = 0
        for (place, edge) in edges.enumerated() where value >= edge {
            index = place
        }
        return index
    }

    /// A column's engine speeds: its lower edge, and its upper edge or nil for the last.
    public static func rpmRange(column: Int) -> (lower: Double, upper: Double?) {
        range(of: column, edges: rpmEdges, top: nil)
    }

    /// A row's loads: its lower and upper edges.
    public static func loadRange(row: Int) -> (lower: Double, upper: Double) {
        let found = range(of: row, edges: loadEdges, top: 100)
        return (found.lower, found.upper ?? 100)
    }

    private static func range(of index: Int, edges: [Double], top: Double?) -> (lower: Double, upper: Double?) {
        let clamped = min(max(index, 0), edges.count - 1)
        let upper = clamped + 1 < edges.count ? edges[clamped + 1] : top
        return (edges[clamped], upper)
    }

    // MARK: What a cell keeps

    /// One bank's time-weighted sums in a cell.
    public struct BankSums: Codable, Equatable, Sendable {
        /// Seconds with this bank's long-term trim.
        public var seconds: Double = 0
        /// Long-term trim times seconds.
        public var long: Double = 0
        /// Seconds with both this bank's trims, the short-term one too.
        public var shortSeconds: Double = 0
        /// Short-term trim times seconds.
        public var short: Double = 0
        /// Long-term trim times seconds, over the moments that had a short-term trim, so
        /// that the total is long and short of the same moments.
        public var longWithShort: Double = 0

        public init() {}

        mutating func add(long trim: Double, short: Double?, seconds: Double) {
            self.seconds += seconds
            long += trim * seconds
            if let short = short {
                shortSeconds += seconds
                self.short += short * seconds
                longWithShort += trim * seconds
            }
        }

        mutating func merge(_ other: BankSums) {
            seconds += other.seconds
            long += other.long
            shortSeconds += other.shortSeconds
            short += other.short
            longWithShort += other.longWithShort
        }

        /// The sum and the seconds it is over, for one kind of trim.
        func weighted(_ kind: Kind) -> (sum: Double, seconds: Double) {
            switch kind {
            case .long: return (long, seconds)
            case .short: return (short, shortSeconds)
            case .total: return (longWithShort + short, shortSeconds)
            }
        }
    }

    /// One cell's sums, for each bank.
    public struct Cell: Codable, Equatable, Sendable {
        /// Seconds of data in the cell, whichever bank they were for.
        public var seconds: Double = 0
        public var bank1 = BankSums()
        public var bank2 = BankSums()

        public init() {}

        mutating func merge(_ other: Cell) {
            seconds += other.seconds
            bank1.merge(other.bank1)
            bank2.merge(other.bank2)
        }

        func weighted(_ bank: Bank, _ kind: Kind) -> (sum: Double, seconds: Double) {
            switch bank {
            case .one:
                return bank1.weighted(kind)
            case .two:
                return bank2.weighted(kind)
            case .both:
                let first = bank1.weighted(kind)
                let second = bank2.weighted(kind)
                return (first.sum + second.sum, first.seconds + second.seconds)
            }
        }
    }

    /// Which bank to read out.
    public enum Bank: String, CaseIterable, Codable, Sendable {
        case one
        case two
        /// The two banks together, each moment of each counted once.
        case both

        public var title: String {
            switch self {
            case .one: return "Bank 1"
            case .two: return "Bank 2"
            case .both: return "Both"
            }
        }
    }

    /// Which trim to read out.
    public enum Kind: String, CaseIterable, Codable, Sendable {
        /// What the engine computer has learned over time.
        case long
        /// What it is correcting right now.
        case short
        /// The two added: all the correction applied.
        case total

        public var title: String {
            switch self {
            case .long: return "Long"
            case .short: return "Short"
            case .total: return "Total"
            }
        }
    }

    /// An average trim, in percent, and the seconds of data behind it. With both banks the
    /// seconds are the two banks' added, so a screen showing how much driving a cell holds
    /// uses the cell's own `seconds`.
    public struct Average: Equatable, Sendable {
        public var percent: Double
        public var seconds: Double

        public init(percent: Double, seconds: Double) {
            self.percent = percent
            self.seconds = seconds
        }
    }

    // MARK: The map

    /// Every cell, row by row: `row * columnCount + column`.
    public private(set) var cells: [Cell]
    /// When the map built up across drives was started; nil for one recording's map.
    public var since: Date?

    public init(since: Date? = nil) {
        cells = Array(repeating: Cell(), count: Self.columnCount * Self.rowCount)
        self.since = since
    }

    enum CodingKeys: String, CodingKey {
        case cells, since
    }

    /// A map saved by another version with a different grid starts over, rather than
    /// putting its cells in the wrong places.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let saved = try container.decode([Cell].self, forKey: .cells)
        since = try container.decodeIfPresent(Date.self, forKey: .since)
        if saved.count == Self.columnCount * Self.rowCount {
            cells = saved
        } else {
            cells = Array(repeating: Cell(), count: Self.columnCount * Self.rowCount)
        }
    }

    public func cell(at place: Place) -> Cell {
        guard (0..<Self.columnCount).contains(place.column), (0..<Self.rowCount).contains(place.row) else {
            return Cell()
        }
        return cells[place.row * Self.columnCount + place.column]
    }

    /// Seconds of data in the whole map.
    public var totalSeconds: Double {
        cells.reduce(0) { $0 + $1.seconds }
    }

    public var isEmpty: Bool {
        totalSeconds <= 0
    }

    // MARK: Adding

    /// The cell a moment's values fall in, or nil if it does not count: the engine not
    /// running or not warm, or engine speed, load or coolant missing.
    public static func place(for values: [String: Double]) -> Place? {
        guard let rpm = values["rpm"], rpm.isFinite, rpm >= runningRPM,
              let coolant = values["coolant"], coolant.isFinite, coolant >= warmCoolant,
              let load = values["load"], load.isFinite else { return nil }
        return Place(column: column(rpm: rpm), row: row(load: load))
    }

    /// Adds one moment's decoded values, standing for `seconds`. A bank whose long-term
    /// trim is missing is left out; its short-term trim, if missing, is left out of the
    /// short and total averages only. Returns whether anything was added.
    @discardableResult
    public mutating func add(values: [String: Double], seconds: TimeInterval) -> Bool {
        guard seconds > 0, seconds.isFinite, let place = Self.place(for: values) else { return false }
        let long1 = Self.finite(values["trim_b1"])
        let long2 = Self.finite(values["trim_b2"])
        guard long1 != nil || long2 != nil else { return false }

        let index = place.row * Self.columnCount + place.column
        cells[index].seconds += seconds
        if let long = long1 {
            cells[index].bank1.add(long: long, short: Self.finite(values["short_trim_b1"]), seconds: seconds)
        }
        if let long = long2 {
            cells[index].bank2.add(long: long, short: Self.finite(values["short_trim_b2"]), seconds: seconds)
        }
        return true
    }

    private static func finite(_ value: Double?) -> Double? {
        guard let value = value, value.isFinite else { return nil }
        return value
    }

    /// Adds another map's data to this one. The earlier `since` is kept.
    public mutating func merge(_ other: TrimMap) {
        for index in cells.indices where index < other.cells.count {
            cells[index].merge(other.cells[index])
        }
        switch (since, other.since) {
        case let (mine?, theirs?): since = min(mine, theirs)
        case (nil, let theirs?): since = theirs
        default: break
        }
    }

    // MARK: Reading out

    /// A cell's average for one bank and kind of trim, or nil with no data for it.
    public func average(at place: Place, bank: Bank, kind: Kind) -> Average? {
        Self.average(cell(at: place).weighted(bank, kind))
    }

    /// The whole map's average for one bank and kind, weighted by time, or nil with no
    /// data for it.
    public func overall(bank: Bank, kind: Kind) -> Average? {
        var sum = 0.0
        var seconds = 0.0
        for cell in cells {
            let part = cell.weighted(bank, kind)
            sum += part.sum
            seconds += part.seconds
        }
        return Self.average((sum, seconds))
    }

    private static func average(_ weighted: (sum: Double, seconds: Double)) -> Average? {
        guard weighted.seconds > 0 else { return nil }
        return Average(percent: weighted.sum / weighted.seconds, seconds: weighted.seconds)
    }
}

// MARK: Feeding

extension TrimMap {

    /// Turns live values, which arrive at the screens' pace, into `add` calls: each one
    /// stands for the time since the one before (at most `TrimMap.longestStep`), and none
    /// comes sooner than `interval` after the last, so a burst of updates does not weigh
    /// one moment many times.
    public struct Feed: Sendable {
        /// The shortest time between two moments added, in seconds.
        public static let interval: TimeInterval = 0.5

        private var last: Date?

        public init() {}

        /// Adds `values` to `map` if a moment is due. Returns the seconds added, or 0.
        @discardableResult
        public mutating func take(_ values: [String: Double], at time: Date, into map: inout TrimMap) -> TimeInterval {
            guard let before = last else {
                last = time
                return 0
            }
            let elapsed = time.timeIntervalSince(before)
            if elapsed < 0 {
                // The clock went back: start again from here.
                last = time
                return 0
            }
            guard elapsed >= Self.interval else { return 0 }
            last = time
            let seconds = min(elapsed, TrimMap.longestStep)
            return map.add(values: values, seconds: seconds) ? seconds : 0
        }

        /// Forgets the last moment, so that the time across a gap (the link dropping) is
        /// not counted.
        public mutating func reset() {
            last = nil
        }
    }

    /// The fields a map is worked out from.
    public static let sourceFields: Set<String> = [
        "rpm", "load", "coolant", "trim_b1", "trim_b2", "short_trim_b1", "short_trim_b2",
    ]

    /// One recording's map: each row stands for the time to the next one, at most
    /// `longestStep`.
    public init(reading: CaptureReading, rules: Rules) {
        self.init()
        let needed = Rules(fields: rules.fields.filter { Self.sourceFields.contains($0.name) })
        let rows = reading.rows
        guard rows.count >= 2 else { return }
        for index in 0..<(rows.count - 1) {
            let seconds = min(rows[index + 1].elapsed - rows[index].elapsed, Self.longestStep)
            guard seconds > 0 else { continue }
            add(values: needed.decode(rows[index].replies), seconds: seconds)
        }
    }
}

// MARK: Words

extension TrimMap {

    /// The least data a cell needs before a screen shows it, in seconds: a moment or two
    /// says little about where the trims sit.
    public static let minimumShownSeconds: TimeInterval = 2

    /// The trim, either way, at which a cell's colour is at full strength, in percent.
    public static let fullStrengthPercent = 15.0

    /// How strongly a cell is coloured for its trim: 0 at zero, rising with its size to
    /// 1 at `fullStrengthPercent` either way.
    public static func strength(percent: Double) -> Double {
        guard percent.isFinite else { return 0 }
        return min(abs(percent) / fullStrengthPercent, 1)
    }

    /// A trim as "+2.3%", "-4.7%" or "0.0%", to one decimal.
    public static func text(percent: Double) -> String {
        let rounded = (percent * 10).rounded() / 10
        if rounded == 0 {
            return "0.0%"
        }
        return String(format: "%+.1f%%", rounded)
    }

    /// Seconds of data as "45 s", "12 min" or "3.4 h".
    public static func text(seconds: Double) -> String {
        let whole = max(seconds, 0)
        if whole < 60 {
            return "\(Int(whole.rounded(.down))) s"
        }
        if whole < 3600 {
            return "\(Int((whole / 60).rounded())) min"
        }
        return String(format: "%.1f h", whole / 3600)
    }

    /// A column's engine speeds: "2,000–2,500 rpm", or "6,000 rpm and up" for the last.
    public static func rpmText(column: Int) -> String {
        let range = rpmRange(column: column)
        guard let upper = range.upper else {
            return grouped(range.lower) + " rpm and up"
        }
        return grouped(range.lower) + "–" + grouped(upper) + " rpm"
    }

    /// A row's loads: "30–40% load".
    public static func loadText(row: Int) -> String {
        let range = loadRange(row: row)
        return "\(Int(range.lower))–\(Int(range.upper))% load"
    }

    /// A column's short label, in thousands of rpm: "0.5", "1", "1.5".
    public static func rpmLabel(column: Int) -> String {
        let thousands = rpmRange(column: column).lower / 1000
        if thousands == thousands.rounded() {
            return "\(Int(thousands))"
        }
        return String(format: "%.1f", thousands)
    }

    /// A whole number with a comma between thousands: "2,500".
    static func grouped(_ value: Double) -> String {
        let whole = Int(value.rounded())
        let thousands = whole / 1000
        let rest = whole % 1000
        guard thousands > 0 else { return "\(rest)" }
        let padded = rest < 10 ? "00\(rest)" : (rest < 100 ? "0\(rest)" : "\(rest)")
        return "\(thousands),\(padded)"
    }
}
