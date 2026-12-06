import Foundation

/// What a summary takes from the GPS track recorded beside a capture: its length, and
/// how the truck's speed reading stands against it. Nothing here keeps a coordinate.
enum DriveSummaryGPS {

    /// A fix whose own speed is under this, metres a second (about 1 mph), is the phone
    /// sitting still: its wander is left out of the distance.
    static let parkedSpeed = 0.5
    /// GPS speed at or above which a moment can be used to check the truck's speed,
    /// metres a second (about 15 mph): well above walking pace, where a whole km/h of
    /// the truck's reading is a small share and GPS speed is at its best.
    static let checkSpeed = 6.7
    /// The truck's speed must stay within this many km/h over `steadyWindow` either side
    /// of the fix...
    static let steadyKmh = 3.0
    static let steadyWindow = 1.0
    /// ...and GPS speed within this many metres a second of the fixes either side.
    static let steadyGPS = 0.5
    /// The fewest such moments a ratio is worked out from.
    static let minimumMoments = 10

    /// Miles along the track, leaving out a parked phone's wander: fixes that say they
    /// are standing still, and steps shorter than `TrackThinner`'s spacing. Nil without
    /// a track.
    static func miles(_ track: [RecordedFix]) -> Double? {
        guard !track.isEmpty else { return nil }
        var thinner = TrackThinner()
        for fix in track {
            if let speed = fix.speed, speed >= 0, speed < parkedSpeed { continue }
            thinner.add(TrackPoint(latitude: fix.latitude, longitude: fix.longitude))
        }
        return thinner.distance / (FuelEconomy.kilometresPerMile * 1000)
    }

    /// The truck's speed over GPS speed, as the median over the steady moments. `times`
    /// are the rows' times, in order, and `speeds` the truck's speed in each, km/h.
    static func speedRatio(_ track: [RecordedFix], times: [Double], speeds: [Double?]) -> Double? {
        guard track.count >= 3, !times.isEmpty else { return nil }
        var ratios: [Double] = []
        for index in 1..<(track.count - 1) {
            guard let gps = usable(track[index].speed), gps >= checkSpeed,
                  let before = usable(track[index - 1].speed), let after = usable(track[index + 1].speed),
                  abs(before - gps) <= steadyGPS, abs(after - gps) <= steadyGPS else { continue }
            let at = track[index].elapsed
            var low = Double.infinity
            var high = -Double.infinity
            var sum = 0.0
            var count = 0
            var row = firstIndex(in: times, atOrAfter: at - steadyWindow)
            while row < times.count && times[row] <= at + steadyWindow {
                if let speed = speeds[row] {
                    low = min(low, speed)
                    high = max(high, speed)
                    sum += speed
                    count += 1
                }
                row += 1
            }
            guard count >= 2, high - low <= steadyKmh else { continue }
            ratios.append(sum / Double(count) / 3.6 / gps)
        }
        guard ratios.count >= minimumMoments else { return nil }
        ratios.sort()
        let middle = ratios.count / 2
        return ratios.count % 2 == 1 ? ratios[middle] : (ratios[middle - 1] + ratios[middle]) / 2
    }

    /// A speed the phone knew: CoreLocation gives a negative one when it did not.
    private static func usable(_ speed: Double?) -> Double? {
        guard let speed = speed, speed >= 0, speed.isFinite else { return nil }
        return speed
    }

    /// The first index whose time is at or after `time`.
    static func firstIndex(in times: [Double], atOrAfter time: Double) -> Int {
        var low = 0
        var high = times.count
        while low < high {
            let middle = (low + high) / 2
            if times[middle] < time {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }
}
