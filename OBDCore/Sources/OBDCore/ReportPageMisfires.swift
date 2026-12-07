import Foundation

/// The report page's misfire section: how many the engine computer counted this drive,
/// each cylinder's counts, and when the ones counted during the recording came, with
/// what the truck was doing then. It says the numbers and does not judge them.
enum ReportPageMisfires {

    private typealias M = ReportPageMarkup
    private typealias F = DriveSummaryFormat
    typealias Misfires = DriveSummary.Misfires

    /// The section's body, under its heading.
    static func body(_ misfires: Misfires) -> String {
        let counts = table(misfires)
        var out = "<p>" + sentence(misfires) + "</p>\n"
        out += "<p class=\"dim small\">The engine computer counts misfires from key-on and starts again at 0 at the next."
        if counts != nil && hasAverages(misfires) {
            out += " The ten-drive average is its own average over its last ten drives."
        }
        out += "</p>\n"
        if let counts = counts {
            out += counts
        }
        if !misfires.added.isEmpty {
            out += when(misfires.added)
        }
        return out
    }

    /// The count in one sentence: the total, and how many of it came before the
    /// recording began and how many during.
    static func sentence(_ misfires: Misfires) -> String {
        let total = misfires.atEnd
        let before = min(misfires.atStart, total)
        let during = total - before
        if total == 0 {
            return "None counted this drive."
        }
        let counted = "\(total) counted this drive"
        if during == 0 {
            return counted + (total == 1 ? ", before the recording began." : ", all before the recording began.")
        }
        if before == 0 {
            return counted + (total == 1 ? ", during the recording." : ", all during the recording.")
        }
        return counted + ": \(before) before the recording began and \(during) during it."
    }

    /// Each cylinder's counts and then all of them together, or nil when every count is
    /// 0: the sentence has said so. The cylinders run across and the counts down, so
    /// seven narrow columns of numbers fit a phone's width with the words beside them
    /// whole. The lines for before and during the recording are there only when
    /// something was counted before it began; otherwise this drive's count is the count
    /// during it.
    static func table(_ misfires: Misfires) -> String? {
        let cylinders = misfires.cylinders
        let anything = misfires.atEnd > 0 || (misfires.tenDriveAverage ?? 0) > 0
            || cylinders.contains { (cylinder: Misfires.Cylinder) -> Bool in
                cylinder.atEnd > 0 || (cylinder.tenDriveAverage ?? 0) > 0
            }
        guard anything else { return nil }
        let split = misfires.atStart > 0 || cylinders.contains { (cylinder: Misfires.Cylinder) -> Bool in cylinder.atStart > 0 }

        // Each column: a cylinder's figures, and all of them together last.
        typealias Column = (name: String, atStart: Int, atEnd: Int, average: Int?)
        let columns: [Column] = cylinders.map { (cylinder: Misfires.Cylinder) -> Column in
            ("\(cylinder.number)", cylinder.atStart, cylinder.atEnd, cylinder.tenDriveAverage)
        } + [("All", misfires.atStart, misfires.atEnd, misfires.tenDriveAverage)]

        var out = "<table class=\"bits\">\n<thead><tr><th>Cylinder</th>"
        for column in columns {
            out += "<th>" + column.name + "</th>"
        }
        out += "</tr></thead>\n<tbody>\n"
        func line(_ name: String, _ value: (Column) -> String) {
            // A cell like the numbers', so the line between rows runs under it too.
            out += "<tr><td class=\"dim\">" + name + "</td>"
            for column in columns {
                out += "<td>" + value(column) + "</td>"
            }
            out += "</tr>\n"
        }
        if split {
            line("Before the recording") { (column: Column) -> String in "\(column.atStart)" }
            line("During it") { (column: Column) -> String in "\(max(column.atEnd - column.atStart, 0))" }
        }
        line("This drive") { (column: Column) -> String in "\(column.atEnd)" }
        if hasAverages(misfires) {
            line("Ten-drive average") { (column: Column) -> String in
                column.average.map { (value: Int) -> String in "\(value)" } ?? F.none
            }
        }
        out += "</tbody>\n</table>\n"
        return out
    }

    /// When each one counted during the recording came, oldest first.
    static func when(_ added: [Misfires.Added]) -> String {
        var out = "<h3>When they were counted</h3>\n"
        out += "<p class=\"dim small\">Each count is read every few seconds, so a misfire is known to have come between two reads. "
        out += "Times are minutes and seconds into the recording.</p>\n"
        for rise in added {
            // How many and where is a line of its own and not beside the window, so
            // neither is squeezed onto two lines on a narrow screen.
            out += "<div class=\"item\">\n<div class=\"head\"><span class=\"name\">Between " + F.moment(rise.since)
            out += " and " + F.moment(rise.seconds) + "</span></div>\n<dl>\n"
            out += ReportPageSections.row("Counted", which(rise)) + conditions(rise)
            out += "</dl>\n</div>\n"
        }
        return out
    }

    /// How many, and on which cylinder: "2 on cylinder 3".
    static func which(_ rise: Misfires.Added) -> String {
        rise.cylinder >= 1 ? "\(rise.count) on cylinder \(rise.cylinder)" : "\(rise.count), cylinder unknown"
    }

    /// What the truck was doing between the two reads, as rows. Empty when nothing was read.
    static func conditions(_ rise: Misfires.Added) -> String {
        var out = ""
        if let text = range(rise.mphLowest, rise.mphHighest, { (value: Double) -> String in M.number(value, decimals: 0) },
                            { (value: Double) -> String in F.mph(value) }) {
            out += ReportPageSections.row("Speed", text)
        }
        if let text = range(rise.rpmLowest, rise.rpmHighest, { (value: Double) -> String in F.grouped(value) },
                            { (value: Double) -> String in F.value(value, unit: "rpm") }) {
            out += ReportPageSections.row("Engine speed", text)
        }
        if !rise.gears.isEmpty {
            // Lowest first: which gears, not the order they came in.
            out += ReportPageSections.row(rise.gears.count == 1 ? "Gear" : "Gears",
                                          rise.gears.sorted().map { (gear: Int) -> String in M.ordinal(gear) }.joined(separator: ", "))
        }
        if let load = rise.loadHighest {
            out += ReportPageSections.row("Highest load", F.value(load, unit: "%"))
        }
        // Only boost itself: a "highest boost" below zero is vacuum, and says less than
        // the load does.
        if let boost = rise.boostHighestPsi, boost > 0 {
            out += ReportPageSections.row("Highest boost, estimated", F.value(boost, unit: "psi"))
        }
        return out
    }

    /// "28 to 34 mph", or "30 mph" when both ends read the same. Nil without either.
    private static func range(_ low: Double?, _ high: Double?, _ bare: (Double) -> String,
                              _ full: (Double) -> String) -> String? {
        switch (low, high) {
        case let (low?, high?):
            return bare(low) == bare(high) ? full(high) : bare(low) + " to " + full(high)
        case let (low?, nil):
            return full(low)
        case let (nil, high?):
            return full(high)
        case (nil, nil):
            return nil
        }
    }

    private static func hasAverages(_ misfires: Misfires) -> Bool {
        misfires.tenDriveAverage != nil || misfires.cylinders.contains { (cylinder: Misfires.Cylinder) -> Bool in
            cylinder.tenDriveAverage != nil
        }
    }
}
