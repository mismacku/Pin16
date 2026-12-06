import Foundation

/// The report page's charts, each as inline SVG with no script. Colours come from the
/// page's style sheet by class, so light and dark need nothing here. Labels are HTML
/// beside the charts rather than SVG text, so they keep their size when a chart is
/// stretched to the width of the phone.
enum ReportPageCharts {

    private static func n(_ value: Double) -> String {
        ReportPageMarkup.number(value, decimals: 1)
    }

    // MARK: A value across the drive

    /// The drawing area of a trace chart, in the SVG's own units. The SVG is stretched
    /// to the column's width, and its strokes keep their width while it is.
    static let traceWidth = 300.0
    static let traceHeight = 100.0
    /// Room above the highest and below the lowest, so the line is never cut in half.
    static let tracePad = 5.0

    /// The line's path. A nil value ends the line and the next value starts a new one,
    /// so a stretch with no readings shows as a gap and never as a drop to zero. A value
    /// alone between two gaps is drawn as a dot.
    static func linePath(values: [Double?], lowest: Double, highest: Double) -> String {
        guard values.count > 0 else { return "" }
        let span = highest - lowest
        let xStep = values.count > 1 ? traceWidth / Double(values.count - 1) : 0
        var out = ""
        var drawing = false
        var segmentLength = 0
        for (index, value) in values.enumerated() {
            guard let value = value, value.isFinite else {
                if drawing && segmentLength == 1 {
                    out += "l0 0"
                }
                drawing = false
                continue
            }
            let x = values.count > 1 ? Double(index) * xStep : traceWidth / 2
            let share = span > 0 ? (value - lowest) / span : 0.5
            let y = traceHeight - tracePad - share * (traceHeight - 2 * tracePad)
            if drawing {
                out += "L" + n(x) + " " + n(y)
                segmentLength += 1
            } else {
                out += (out.isEmpty ? "" : " ") + "M" + n(x) + " " + n(y)
                drawing = true
                segmentLength = 1
            }
        }
        if drawing && segmentLength == 1 {
            out += "l0 0"
        }
        return out
    }

    /// One trace as a small line chart: its title and unit, the lowest and highest with
    /// when they came, the time along the bottom, and the marks as ticks on it. Nil when
    /// the trace has no value to draw.
    static func trace(_ trace: DriveSummary.Trace, marks: [Double]) -> String? {
        var low: (value: Double, index: Int)?
        var high: (value: Double, index: Int)?
        for (index, value) in trace.values.enumerated() {
            guard let value = value, value.isFinite else { continue }
            if low == nil || value < low!.value { low = (value, index) }
            if high == nil || value > high!.value { high = (value, index) }
        }
        guard let lowest = low, let highest = high else { return nil }
        let step = trace.step.isFinite && trace.step > 0 ? trace.step : 0
        let length = Double(max(trace.values.count - 1, 0)) * step
        let unit = trace.unit
        let title = ReportPageMarkup.escape(trace.title)
        let lowText = ReportPageMarkup.escape(DriveSummaryFormat.value(lowest.value, unit: unit))
        let highText = ReportPageMarkup.escape(DriveSummaryFormat.value(highest.value, unit: unit))

        var out = "<figure class=\"trace\">\n"
        out += "<figcaption><span class=\"name\">" + title + "</span> <span class=\"unit\">"
        out += ReportPageMarkup.escape(unit) + "</span><br><span class=\"dim small\">Lowest " + lowText
        out += " at " + DriveSummaryFormat.moment(Double(lowest.index) * step)
        out += ", highest " + highText + " at " + DriveSummaryFormat.moment(Double(highest.index) * step)
        out += "</span></figcaption>\n"
        out += "<div class=\"chart\"><div class=\"yl\" aria-hidden=\"true\"><span>" + highText
        out += "</span><span>" + lowText + "</span></div>\n"
        out += "<svg viewBox=\"0 0 " + n(traceWidth) + " " + n(traceHeight)
        out += "\" preserveAspectRatio=\"none\" role=\"img\" aria-label=\"" + title + " across the drive, from "
        out += lowText + " to " + highText + "\">\n"
        let top = tracePad
        let bottom = traceHeight - tracePad
        out += "<line class=\"grid\" vector-effect=\"non-scaling-stroke\" x1=\"0\" x2=\"" + n(traceWidth)
        out += "\" y1=\"" + n(top) + "\" y2=\"" + n(top) + "\"/>\n"
        out += "<line class=\"axis\" vector-effect=\"non-scaling-stroke\" x1=\"0\" x2=\"" + n(traceWidth)
        out += "\" y1=\"" + n(bottom) + "\" y2=\"" + n(bottom) + "\"/>\n"
        let shown = marks.filter { (mark: Double) -> Bool in mark.isFinite && mark >= 0 && mark <= length && length > 0 }
        for mark in shown {
            let x = mark / length * traceWidth
            out += "<line class=\"mark\" vector-effect=\"non-scaling-stroke\" x1=\"" + n(x) + "\" x2=\"" + n(x)
            out += "\" y1=\"0\" y2=\"" + n(traceHeight) + "\"/>\n"
        }
        let path = linePath(values: trace.values, lowest: lowest.value, highest: highest.value)
        out += "<path class=\"line\" vector-effect=\"non-scaling-stroke\" d=\"" + path + "\"/>\n"
        out += "</svg>\n"
        out += "<div class=\"xl\" aria-hidden=\"true\"><span>0:00</span>"
        if length > 0 {
            out += "<span>" + DriveSummaryFormat.moment(length / 2) + "</span><span>"
            out += DriveSummaryFormat.moment(length) + "</span>"
        }
        out += "</div></div>\n"
        if !shown.isEmpty {
            let times = shown.map { (mark: Double) -> String in DriveSummaryFormat.moment(mark) }
            out += "<p class=\"dim small legend\"><span class=\"tick\" aria-hidden=\"true\"></span> "
            out += (shown.count == 1 ? "Mark at " : "Marks at ") + list(times) + "</p>\n"
        }
        out += "</figure>\n"
        return out
    }

    /// "a", "a and b", "a, b and c".
    static func list(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
    }

    // MARK: This drive among earlier ones

    static let stripWidth = 300.0
    static let stripHeight = 28.0

    /// A strip from the lowest to the highest of all the drives: each earlier drive as
    /// a hollow dot, the usual figure as a line across, and this drive as a filled dot
    /// over them. The ends are labelled when the drives differ at all.
    static func strip(_ row: ReportPageComparison.Row) -> String {
        let all = row.earlier + [row.this]
        let low = all.min() ?? row.this
        let high = all.max() ?? row.this
        let pad = 10.0
        func x(_ value: Double) -> Double {
            guard high > low else { return stripWidth / 2 }
            return pad + (value - low) / (high - low) * (stripWidth - 2 * pad)
        }
        let middle = stripHeight / 2
        let label = row.metric.title + ": this drive " + row.metric.text(row.this) + ", usual "
            + row.metric.text(row.usual) + ", earlier drives from " + row.metric.text(row.earlier.min() ?? row.usual)
            + " to " + row.metric.text(row.earlier.max() ?? row.usual)
        var out = "<div class=\"stripbox\">\n<svg class=\"strip\" viewBox=\"0 0 " + n(stripWidth) + " " + n(stripHeight)
        out += "\" role=\"img\" aria-label=\"" + ReportPageMarkup.escape(label) + "\">\n"
        out += "<line class=\"axis\" x1=\"" + n(pad) + "\" x2=\"" + n(stripWidth - pad) + "\" y1=\"" + n(middle)
        out += "\" y2=\"" + n(middle) + "\"/>\n"
        for value in row.earlier {
            out += "<circle class=\"earlier\" cx=\"" + n(x(value)) + "\" cy=\"" + n(middle) + "\" r=\"5\"/>\n"
        }
        out += "<line class=\"usual\" x1=\"" + n(x(row.usual)) + "\" x2=\"" + n(x(row.usual))
        out += "\" y1=\"3\" y2=\"" + n(stripHeight - 3) + "\"/>\n"
        out += "<circle class=\"this\" cx=\"" + n(x(row.this)) + "\" cy=\"" + n(middle) + "\" r=\"7\"/>\n"
        out += "</svg>\n"
        if high > low {
            out += "<div class=\"ends dim small\" aria-hidden=\"true\"><span>" + ReportPageMarkup.escape(row.metric.text(low))
            out += "</span><span>" + ReportPageMarkup.escape(row.metric.text(high)) + "</span></div>\n"
        }
        return out + "</div>\n"
    }

    // MARK: Bars

    /// One horizontal bar made of parts laid end to end, each with its style class.
    /// The parts' lengths are shares of their total.
    static func stackedBar(_ parts: [(value: Double, style: String)], label: String) -> String {
        let total = parts.reduce(0) { (sum: Double, part: (value: Double, style: String)) -> Double in sum + max(part.value, 0) }
        var out = "<svg class=\"stack\" viewBox=\"0 0 100 10\" preserveAspectRatio=\"none\" role=\"img\" aria-label=\""
        out += ReportPageMarkup.escape(label) + "\">\n"
        guard total > 0 else { return out + "</svg>\n" }
        var x = 0.0
        let gap = 0.6
        let shown = parts.filter { (part: (value: Double, style: String)) -> Bool in part.value > 0 }
        for (index, part) in shown.enumerated() {
            let width = part.value / total * 100
            let drawn = index < shown.count - 1 ? max(width - gap, 0) : width
            out += "<rect class=\"" + part.style + "\" x=\"" + n(x) + "\" y=\"0\" width=\"" + n(drawn) + "\" height=\"10\"/>\n"
            x += width
        }
        return out + "</svg>\n"
    }

    /// One bar as a share of the longest of its kind, on a faint track.
    static func bar(_ value: Double, of longest: Double) -> String {
        let share = longest > 0 ? min(max(value / longest, 0), 1) : 0
        var out = "<svg class=\"bar\" viewBox=\"0 0 100 10\" preserveAspectRatio=\"none\" aria-hidden=\"true\">"
        out += "<rect class=\"track\" x=\"0\" y=\"0\" width=\"100\" height=\"10\"/>"
        out += "<rect class=\"fill\" x=\"0\" y=\"0\" width=\"" + n(share * 100) + "\" height=\"10\"/></svg>"
        return out
    }
}
