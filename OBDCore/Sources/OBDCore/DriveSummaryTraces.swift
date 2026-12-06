import Foundation

/// A few values across a whole drive, cut to even steps for a small chart.
enum DriveSummaryTraces {

    /// The most values a trace holds: enough for a chart the width of a phone.
    static let maxValues = 240
    /// The shortest step, seconds: older recordings have a row a second, and a finer step
    /// would leave every other value empty.
    static let shortestStep = 1.0

    /// The step and the number of values for a recording of `seconds`, or nil for one
    /// too short to draw.
    static func layout(seconds: Double) -> (step: Double, count: Int)? {
        guard seconds.isFinite, seconds > 0 else { return nil }
        let step = max(seconds / Double(maxValues - 1), shortestStep)
        // A hair over, so that a division that should be whole is not cut one short.
        let count = min(Int((seconds / step + 1e-9).rounded(.down)) + 1, maxValues)
        return (step, count)
    }

    /// Each value is the mean of the readings within half a step of its moment, or nil
    /// where there are none. `times` are in order, and `values` has one entry for each,
    /// nil where that row has no reading.
    static func values(times: [Double], values: [Double?], step: Double, count: Int, decimals: Int) -> [Double?] {
        var out: [Double?] = []
        out.reserveCapacity(count)
        var row = 0
        for index in 0..<count {
            let middle = Double(index) * step
            let from = middle - step / 2
            let to = middle + step / 2
            while row < times.count && times[row] < from {
                row += 1
            }
            var sum = 0.0
            var found = 0
            var ahead = row
            while ahead < times.count && times[ahead] < to {
                if let value = values[ahead] {
                    sum += value
                    found += 1
                }
                ahead += 1
            }
            out.append(found > 0 ? DriveSummary.rounded(sum / Double(found), decimals) : nil)
        }
        return out
    }
}
