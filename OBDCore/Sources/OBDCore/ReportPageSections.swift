import Foundation

/// The report page's parts, each as HTML, in the order they are shown. A part with
/// nothing to show is nil, so the page leaves it out rather than showing it empty.
enum ReportPageSections {

    private typealias M = ReportPageMarkup
    private typealias F = DriveSummaryFormat

    /// The page headings of the parts that are left out when they have nothing to show.
    static let optionalTitles = ["Notes", "Compared with earlier drives", "Misfires", "Peaks", "Across the drive",
                                 "Pulls", "Fuel trims", "Time", "Switches"]

    private static func section(_ title: String, id: String, _ body: String) -> String {
        "<section id=\"" + id + "\">\n<h2>" + title + "</h2>\n" + body + "</section>\n"
    }

    /// One line of a list of names and values. Both must already be escaped.
    static func row(_ key: String, _ value: String) -> String {
        "<div class=\"row\"><dt>" + key + "</dt><dd>" + value + "</dd></div>\n"
    }

    // MARK: 1. The drive

    static func header(_ summary: DriveSummary) -> String {
        var out = "<header>\n<h1>" + M.escape(summary.name) + "</h1>\n"
        var when: [String] = []
        if let started = summary.started, !started.isEmpty {
            when.append(M.escape(M.started(started)))
        }
        when.append(F.duration(summary.seconds) + " long")
        out += "<p class=\"when\">" + when.joined(separator: " · ") + "</p>\n</header>\n"
        if let problem = problem(summary) {
            out += "<p class=\"alert\" role=\"note\"><b>⚠︎ Note:</b> " + problem + "</p>\n"
        }
        return out
    }

    /// What went wrong with the recording itself, if anything, already escaped.
    static func problem(_ summary: DriveSummary) -> String? {
        var parts: [String] = []
        if !summary.finishedCleanly {
            parts.append("This recording did not finish cleanly: the app was closed or the phone died while it ran, so its end may be missing.")
        }
        if let stopped = summary.stoppedBy, !stopped.isEmpty {
            parts.append("It was stopped by " + M.escape(stopped) + ".")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    // MARK: 2. Headline numbers

    static func tiles(_ summary: DriveSummary) -> String? {
        var tiles: [String] = []
        func tile(_ key: String, _ value: String, _ sub: String?) {
            var out = "<div class=\"tile\"><div class=\"k\">" + key + "</div><div class=\"v\">" + value + "</div>"
            if let sub = sub {
                out += "<div class=\"s\">" + sub + "</div>"
            }
            tiles.append(out + "</div>")
        }
        if let miles = summary.miles {
            tile("Distance", F.miles(miles), summary.gpsMiles.map { (gps: Double) -> String in "GPS " + F.miles(gps) })
        }
        if let mpg = summary.mpg {
            tile("Fuel economy", F.mpg(mpg), "estimated" + (summary.gallons.map { (gallons: Double) -> String in ", " + F.gallons(gallons) + " used" } ?? ""))
        }
        if let moving = summary.movingSeconds {
            tile("Time moving", F.duration(moving), summary.movingMph.map { (mph: Double) -> String in "average " + F.mph(mph) })
        }
        if let top = summary.topMph {
            tile("Top speed", F.mph(top), nil)
        }
        guard !tiles.isEmpty else { return nil }
        return "<div class=\"tiles\">\n" + tiles.joined(separator: "\n") + "\n</div>\n"
    }

    // MARK: 3. Notes

    static func notes(_ notes: String?) -> String? {
        guard let notes = notes else { return nil }
        let body = M.notes(notes)
        guard !body.isEmpty else { return nil }
        return section("Notes", id: "notes", "<div class=\"notes\">\n" + body + "</div>\n")
    }

    // MARK: 4. Compared with earlier drives

    static func comparison(_ summary: DriveSummary, earlier: [DriveSummary]) -> String? {
        guard !earlier.isEmpty else { return nil }
        let rows = ReportPageComparison.rows(summary: summary, earlier: earlier)
        guard !rows.isEmpty else { return nil }
        var out = "<p class=\"key dim small\"><span><span class=\"sw this\"></span>This drive</span>"
        out += "<span><span class=\"sw earlier\"></span>Earlier drives</span>"
        out += "<span><span class=\"sw usual\"></span>Usual: the middle of the earlier drives</span></p>\n"
        let few = rows.filter { (row: ReportPageComparison.Row) -> Bool in row.earlier.count < ReportPageComparison.enoughDrives }
        if !few.isEmpty {
            out += "<p class=\"small\"><b>⚠︎ Few to go on.</b> " + (few.count == rows.count ? "These rest" : "Some of these rest")
            out += " on fewer than \(ReportPageComparison.enoughDrives) earlier drives, too few to say what is usual.</p>\n"
        }
        for row in rows {
            let metric = row.metric
            out += "<div class=\"item\">\n<div class=\"head\"><span class=\"name\">" + metric.title + "</span>"
            out += "<span class=\"v\"><b>" + M.escape(metric.text(row.this)) + "</b></span></div>\n"
            out += "<div class=\"dim small\">Usual " + M.escape(metric.text(row.usual)) + ", from "
            out += M.count(row.earlier.count, "earlier drive", "earlier drives") + "</div>\n"
            out += ReportPageCharts.strip(row)
            out += "</div>\n"
        }
        return section("Compared with earlier drives", id: "compared", out)
    }

    // MARK: 5. Misfires

    static func misfires(_ summary: DriveSummary) -> String? {
        guard let misfires = summary.misfires else { return nil }
        return section("Misfires", id: "misfires", ReportPageMisfires.body(misfires))
    }

    // MARK: 6. Peaks

    static func badge(_ level: DriveSummary.Level) -> String {
        switch level {
        case .normal: return "<span class=\"badge normal\">Normal</span>"
        case .caution: return "<span class=\"badge caution\">▲ Caution</span>"
        case .danger: return "<span class=\"badge danger\">◆ Danger</span>"
        }
    }

    static func peaks(_ summary: DriveSummary) -> String? {
        guard !summary.extremes.isEmpty else { return nil }
        var out = ""
        for extreme in summary.extremes {
            let estimate = extreme.isEstimate ? " <span class=\"est\">estimated</span>" : ""
            out += "<div class=\"item\">\n<div class=\"head\"><span class=\"name\">" + M.escape(extreme.title) + estimate
            out += "</span>" + badge(extreme.level) + "</div>\n<div class=\"pair\">"
            out += "<div><span class=\"k\">Lowest</span><span class=\"v\">" + M.escape(F.value(extreme.lowest, unit: extreme.unit))
            out += "</span> <span class=\"dim small\">at " + F.moment(extreme.lowestAt) + "</span></div>"
            out += "<div><span class=\"k\">Highest</span><span class=\"v\">" + M.escape(F.value(extreme.highest, unit: extreme.unit))
            out += "</span> <span class=\"dim small\">at " + F.moment(extreme.highestAt) + "</span></div>"
            out += "</div>\n</div>\n"
        }
        return section("Peaks", id: "peaks", out + "<p class=\"dim small\">Times are minutes and seconds into the recording.</p>\n")
    }

    // MARK: 7. Across the drive

    static func traces(_ summary: DriveSummary) -> String? {
        let charts = summary.traces.compactMap { (trace: DriveSummary.Trace) -> String? in
            ReportPageCharts.trace(trace, marks: summary.marks)
        }
        guard !charts.isEmpty else { return nil }
        return section("Across the drive", id: "across", charts.joined())
    }

    // MARK: 8. Pulls

    static func pulls(_ summary: DriveSummary) -> String? {
        guard !summary.pulls.isEmpty else { return nil }
        var out = ""
        for pull in summary.pulls {
            out += "<div class=\"item\">\n<div class=\"head\"><span class=\"name\">At " + F.moment(pull.start)
            out += "</span><span class=\"dim\">" + M.seconds(pull.seconds) + " long</span></div>\n<dl>\n"
            if pull.mphStart != nil || pull.mphEnd != nil {
                out += row("Speed", F.mph(pull.mphStart) + " to " + F.mph(pull.mphEnd))
            }
            if let low = pull.rpmLowest, let high = pull.rpmHighest {
                out += row("Engine speed", F.grouped(low) + " to " + F.value(high, unit: "rpm"))
            }
            if let boost = pull.peakBoostPsi {
                var text = F.value(boost, unit: "psi")
                if let rpm = pull.peakBoostRPM {
                    text += " at " + F.value(rpm, unit: "rpm")
                }
                out += row("Peak boost, estimated", text)
            }
            if let power = pull.peakPowerHp {
                out += row("Power, estimated", F.value(power, unit: "hp"))
            }
            if let torque = pull.peakTorqueLbFt {
                out += row("Torque, estimated", F.value(torque, unit: "lb-ft"))
            }
            if let low = pull.advanceLowest, let high = pull.advanceHighest {
                out += row("Ignition advance", F.value(low, unit: "°") + " to " + F.value(high, unit: "°"))
            }
            if let rise = pull.intakeRiseF {
                out += row("Intake air rise", (rise > 0 ? "+" : "") + F.value(rise, unit: "°F"))
            }
            out += row("Shifts", "\(pull.shifts)")
            out += "</dl>\n"
            if pull.isCoarse {
                out += "<p class=\"dim small\">⚠︎ Coarse: the rows were too far apart to catch a short peak, so the peaks may be low.</p>\n"
            }
            out += "</div>\n"
        }
        return section("Pulls", id: "pulls", out)
    }

    // MARK: 9. Fuel trims

    static func trims(_ summary: DriveSummary) -> String? {
        let averages = summary.trims.filter { (trim: DriveSummary.Trim) -> Bool in trim.rpm == nil || trim.load == nil }
        guard !averages.isEmpty || !summary.trimsOutOfRange.isEmpty else { return nil }
        var out = ""
        if !averages.isEmpty {
            out += "<p class=\"dim small\">Averages over the whole drive. Above zero the engine computer is adding fuel.</p>\n<dl>\n"
            let sorted = averages.sorted { (a: DriveSummary.Trim, b: DriveSummary.Trim) -> Bool in
                if a.kind != b.kind { return a.kind == .long }
                return a.bank < b.bank
            }
            for trim in sorted {
                out += row((trim.kind == .long ? "Long" : "Short") + ", bank \(trim.bank)", F.percent(trim.percent))
            }
            out += "</dl>\n"
        }
        if !summary.trimsOutOfRange.isEmpty {
            out += "<h3>▲ Out of range</h3>\n<p class=\"dim small\">Places on the fuel trim map where a trim sat well away from zero, worst first.</p>\n"
            for trim in summary.trimsOutOfRange {
                out += "<div class=\"item\"><div class=\"head\"><span class=\"name\">" + (trim.kind == .long ? "Long" : "Short")
                out += ", bank \(trim.bank)</span><span class=\"v\"><b>" + F.percent(trim.percent) + "</b></span></div>"
                out += "<div class=\"dim small\">" + M.escape(F.place(of: trim)) + ", resting on "
                out += TrimMap.text(seconds: trim.seconds) + "</div></div>\n"
            }
        }
        return section("Fuel trims", id: "trims", out)
    }

    // MARK: 10. Time

    static func time(_ summary: DriveSummary) -> String? {
        let parts: [(name: String, value: Double?, style: String)] = [
            ("Moving", summary.movingSeconds, "moving"),
            ("Idling", summary.idleSeconds, "idle"),
            ("Engine off", summary.engineOffSeconds, "off"),
        ]
        let known = parts.filter { (part: (name: String, value: Double?, style: String)) -> Bool in
            part.value.map { (value: Double) -> Bool in value.isFinite && value >= 0 } ?? false
        }
        let gears = summary.gears.filter { (gear: DriveSummary.GearTime) -> Bool in gear.seconds.isFinite && gear.seconds > 0 }
        let modes = (summary.driveModes ?? []).filter { (time: DriveSummary.ModeTime) -> Bool in time.seconds.isFinite && time.seconds > 0 }
        guard !known.isEmpty || !gears.isEmpty || !modes.isEmpty || summary.lockupSeconds != nil else { return nil }
        var out = ""
        if !known.isEmpty {
            let total = known.reduce(0) { (sum: Double, part: (name: String, value: Double?, style: String)) -> Double in sum + (part.value ?? 0) }
            let label = known.map { (part: (name: String, value: Double?, style: String)) -> String in
                part.name + " " + F.duration(part.value)
            }.joined(separator: ", ")
            let bars = known.map { (part: (name: String, value: Double?, style: String)) -> (value: Double, style: String) in
                (part.value ?? 0, part.style)
            }
            out += ReportPageCharts.stackedBar(bars, label: label)
            out += "<div class=\"figs\">"
            for part in known {
                out += "<div><span class=\"v\"><span class=\"sw " + part.style + "\"></span>" + F.duration(part.value)
                out += "</span><span class=\"k\">" + part.name + ", " + F.share(part.value, of: total) + "</span></div>"
            }
            out += "</div>\n"
        }
        if !modes.isEmpty {
            let total = modes.reduce(0) { (sum: Double, time: DriveSummary.ModeTime) -> Double in sum + time.seconds }
            let longest = modes.map { (time: DriveSummary.ModeTime) -> Double in time.seconds }.max() ?? 0
            out += "<h3>In each drive mode</h3>\n<div class=\"gears\">\n"
            for time in modes {
                out += "<span class=\"g\">" + M.escape(time.mode.label) + "</span>" + ReportPageCharts.bar(time.seconds, of: longest)
                out += "<span class=\"t\">" + F.duration(time.seconds) + " <span class=\"dim\">"
                out += F.share(time.seconds, of: total) + "</span></span>\n"
            }
            out += "</div>\n"
        }
        if !gears.isEmpty {
            let total = gears.reduce(0) { (sum: Double, gear: DriveSummary.GearTime) -> Double in sum + gear.seconds }
            let longest = gears.map { (gear: DriveSummary.GearTime) -> Double in gear.seconds }.max() ?? 0
            out += "<h3>In each gear</h3>\n<div class=\"gears\">\n"
            for gear in gears {
                out += "<span class=\"g\">" + M.ordinal(gear.gear) + "</span>" + ReportPageCharts.bar(gear.seconds, of: longest)
                out += "<span class=\"t\">" + F.duration(gear.seconds) + " <span class=\"dim\">"
                out += F.share(gear.seconds, of: total) + "</span></span>\n"
            }
            out += "</div>\n"
        }
        if let lockup = summary.lockupSeconds {
            out += "<h3>Torque converter</h3>\n<p>Locked for " + F.duration(lockup)
            if let moving = summary.movingSeconds, moving > 0 {
                out += ", " + F.share(lockup, of: moving) + " of the time moving.</p>\n"
            } else {
                out += ", " + F.share(lockup, of: summary.seconds) + " of the recording.</p>\n"
            }
        }
        return section("Time", id: "time", out)
    }

    // MARK: 11. Switches

    static func switches(_ summary: DriveSummary) -> String? {
        guard !summary.switches.isEmpty else { return nil }
        var out = "<p class=\"dim small\">These are unnamed bits that changed during the drive, listed so new signals can be found. Naming one is a job for the rules file.</p>\n"
        // A drive can list dozens of bits, so each gets one line of a table, under the
        // block it belongs to, and what is the same for a whole block is said once.
        var blocks: [String] = []
        for bit in summary.switches where !blocks.contains(bit.block) {
            blocks.append(bit.block)
        }
        for block in blocks {
            let bits = summary.switches.filter { (bit: DriveSummary.SwitchBit) -> Bool in bit.block == block }
            let reads = bits.first?.reads ?? 0
            out += "<h3><span class=\"place\">" + M.escape(block) + "</span> <span class=\"dim small\">read "
            out += M.count(reads, "time", "times") + "</span></h3>\n"
            out += "<table class=\"bits\">\n<thead><tr><th>Byte, bit</th><th>Starts</th><th>Changes</th><th>On for</th></tr></thead>\n<tbody>\n"
            for bit in bits {
                out += "<tr><td class=\"place\">" + "\(bit.byte), " + String(format: "0x%02X", bit.mask) + "</td>"
                out += "<td>" + (bit.onAtStart ? "on" : "off") + "</td>"
                out += "<td>" + "\(bit.changes), first " + F.moment(bit.firstChangeAt) + "</td>"
                out += "<td>" + F.duration(bit.secondsOn) + " (" + F.share(bit.secondsOn, of: summary.seconds) + ")</td></tr>\n"
            }
            out += "</tbody>\n</table>\n"
        }
        return section("Switches", id: "switches", out)
    }

    // MARK: 12. How it was recorded

    static func recording(_ summary: DriveSummary) -> String {
        var out = "<dl>\n"
        out += row("Rows", F.grouped(Double(summary.rows)) + ", " + M.number(summary.rowsPerSecond, decimals: 1) + " a second")
        out += row("Blocks", "\(summary.blocks.count)")
        out += row("Paced", summary.paced ? "Yes, at the engine block's pace" : "No")
        if let timing = summary.timing {
            out += row("Reads of the truck", M.number(timing.readsPerSecond, decimals: 1) + " a second")
            out += row("Slow stretches", timing.slowStretches.isEmpty ? "None" : F.duration(timing.slowSeconds) + " in all")
        }
        if summary.speedOverGPS != nil {
            out += row("Truck's speed against GPS", F.speedCheck(summary.speedOverGPS))
        }
        if let gps = summary.gpsMiles {
            out += row("Distance by GPS", F.miles(gps))
        }
        out += row("Pedal readings", M.number(summary.pedalReleased, decimals: 1) + " released, "
                    + M.number(summary.pedalFloored, decimals: 1) + " floored")
        out += row("Fuel correction", "× " + M.number(summary.fuelCorrection, decimals: 2))
        if let made = summary.madeBy, !made.isEmpty {
            out += "<div class=\"row wide\"><dt>Made by</dt><dd>" + M.escape(made) + "</dd></div>\n"
        }
        out += row("Finished cleanly", summary.finishedCleanly ? "Yes" : "⚠︎ No")
        if let stopped = summary.stoppedBy, !stopped.isEmpty {
            out += row("Stopped by", M.escape(stopped))
        }
        out += "</dl>\n"
        if let timing = summary.timing, !timing.slowStretches.isEmpty {
            out += "<h3>Slow stretches</h3>\n"
            for stretch in joined(timing.slowStretches) {
                out += "<div class=\"item\"><div class=\"head\"><span class=\"name\">At " + F.moment(stretch.from)
                out += " for " + F.duration(stretch.seconds) + "</span><span>" + M.number(stretch.readsPerSecond, decimals: 1)
                out += " reads a second</span></div>\n<div class=\"dim small\">" + whose(stretch) + "</div></div>\n"
            }
        }
        return section("How it was recorded", id: "recorded", out)
    }

    /// Slow stretches that follow one another without a gap, as one stretch each: the
    /// recording keeps its timing half a minute at a time, and five slow minutes read
    /// better as one line than as ten.
    static func joined(_ stretches: [DriveSummary.SlowStretch]) -> [DriveSummary.SlowStretch] {
        var out: [DriveSummary.SlowStretch] = []
        for stretch in stretches {
            guard var last = out.last, abs(last.from + last.seconds - stretch.from) < 1 else {
                out.append(stretch)
                continue
            }
            let seconds = last.seconds + stretch.seconds
            let reads = last.readsPerSecond * last.seconds + stretch.readsPerSecond * stretch.seconds
            last.readsPerSecond = seconds > 0 ? reads / seconds : 0
            last.seconds = seconds
            last.adapterSeconds += stretch.adapterSeconds
            last.appSeconds += stretch.appSeconds
            last.pausedSeconds += stretch.pausedSeconds
            out[out.count - 1] = last
        }
        return out
    }

    /// Whose time a slow stretch was, the largest part first.
    static func whose(_ stretch: DriveSummary.SlowStretch) -> String {
        let parts: [(name: String, seconds: Double)] = [
            ("waiting for the adapter", stretch.adapterSeconds),
            ("the app between reads", stretch.appSeconds),
            ("reading paused", stretch.pausedSeconds),
        ]
        let largest = parts.max { (a: (name: String, seconds: Double), b: (name: String, seconds: Double)) -> Bool in a.seconds < b.seconds }
        var out = ""
        if let largest = largest, largest.seconds > 0 {
            out += "Mostly " + largest.name + ". "
        }
        out += "Adapter " + M.seconds(stretch.adapterSeconds) + ", app " + M.seconds(stretch.appSeconds)
        out += ", paused " + M.seconds(stretch.pausedSeconds) + "."
        return out
    }
}
