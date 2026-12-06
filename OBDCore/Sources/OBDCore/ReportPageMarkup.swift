import Foundation

/// The small pieces of text the report page is built from: escaping, the start time in
/// words, the notes turned into paragraphs, and the few numbers `DriveSummaryFormat`
/// has no wording for.
enum ReportPageMarkup {

    /// Text made safe to put between tags or inside a quoted attribute. Everything that
    /// comes from data goes through this, so nothing in it can become markup.
    ///
    /// It goes through the text one Unicode scalar at a time, not one character: a quote
    /// followed by a combining mark is a single character that is not equal to a quote,
    /// and would otherwise be let through with the quote still in it.
    static func escape(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": out.append(contentsOf: "&amp;".unicodeScalars)
            case "<": out.append(contentsOf: "&lt;".unicodeScalars)
            case ">": out.append(contentsOf: "&gt;".unicodeScalars)
            case "\"": out.append(contentsOf: "&quot;".unicodeScalars)
            case "'": out.append(contentsOf: "&#39;".unicodeScalars)
            default: out.append(scalar)
            }
        }
        return String(out)
    }

    /// A number to a fixed number of decimals, the same on every machine.
    static func number(_ value: Double, decimals: Int) -> String {
        guard value.isFinite else { return DriveSummaryFormat.none }
        return String(format: "%.\(max(decimals, 0))f", value)
    }

    /// A short length of time in seconds, "5.9 s", for pulls and the parts of a slow
    /// stretch, where a clock reading of "0:05" would hide the tenths. The space does
    /// not break, so the unit never wraps away from its number.
    static func seconds(_ value: Double) -> String {
        number(value, decimals: 1) + "\u{00A0}s"
    }

    /// A gear as it is said: "1st", "2nd", "3rd", "4th".
    static func ordinal(_ gear: Int) -> String {
        let tens = gear % 100
        if tens >= 11 && tens <= 13 {
            return "\(gear)th"
        }
        switch gear % 10 {
        case 1: return "\(gear)st"
        case 2: return "\(gear)nd"
        case 3: return "\(gear)rd"
        default: return "\(gear)th"
        }
    }

    /// "1 time", "2 times".
    static func count(_ value: Int, _ one: String, _ many: String) -> String {
        "\(value) " + (value == 1 ? one : many)
    }

    // MARK: When it started

    private static let monthNames = ["January", "February", "March", "April", "May", "June", "July",
                                     "August", "September", "October", "November", "December"]
    private static let dayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    /// The sidecar's start time as the clock in the truck read it, "Saturday, November 14,
    /// 2026 at 8:15 AM", without its fraction and offset. It is read as written and not
    /// moved to another time zone, so the page says the same wherever it is made. Text
    /// that is not such a time comes back as it is.
    static func started(_ raw: String) -> String {
        let characters = Array(raw)
        guard characters.count >= 16,
              characters[4] == "-", characters[7] == "-",
              characters[10] == "T" || characters[10] == " ",
              characters[13] == ":" else { return raw }
        func field(_ from: Int, _ to: Int) -> Int? {
            let digits = characters[from..<to]
            guard digits.allSatisfy({ (character: Character) -> Bool in character.isASCII && character.isNumber }) else {
                return nil
            }
            return Int(String(digits))
        }
        guard let year = field(0, 4), let month = field(5, 7), let day = field(8, 10),
              let hour = field(11, 13), let minute = field(14, 16),
              (1...12).contains(month), (1...31).contains(day), hour < 24, minute < 60 else { return raw }
        let weekday = dayNames[dayOfWeek(year: year, month: month, day: day)]
        let twelve = hour % 12 == 0 ? 12 : hour % 12
        let paddedMinute = minute < 10 ? "0\(minute)" : "\(minute)"
        let half = hour < 12 ? "AM" : "PM"
        return "\(weekday), \(monthNames[month - 1]) \(day), \(year) at \(twelve):\(paddedMinute) \(half)"
    }

    /// The day of the week of a date in the Gregorian calendar, 0 for Sunday
    /// (Sakamoto's method), so no calendar or time zone is involved.
    static func dayOfWeek(year: Int, month: Int, day: Int) -> Int {
        let offsets = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4]
        let y = month < 3 ? year - 1 : year
        let raw = y + y / 4 - y / 100 + y / 400 + offsets[month - 1] + day
        return ((raw % 7) + 7) % 7
    }

    // MARK: Notes

    /// Plain text as paragraphs. A line starting "- " is an item of a list, a line
    /// starting "## " a small heading, a blank line ends a paragraph, and nothing else
    /// is read as anything: every word is escaped.
    static func notes(_ text: String) -> String {
        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var out = ""
        var paragraph: [String] = []
        var items: [String] = []

        func endParagraph() {
            if !paragraph.isEmpty {
                out += "<p>" + paragraph.map(escape).joined(separator: " ") + "</p>\n"
                paragraph = []
            }
        }
        func endList() {
            if !items.isEmpty {
                out += "<ul>" + items.map { (item: String) -> String in "<li>" + escape(item) + "</li>" }.joined() + "</ul>\n"
                items = []
            }
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                endParagraph()
                endList()
            } else if trimmed.hasPrefix("## ") {
                endParagraph()
                endList()
                let heading = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                if !heading.isEmpty {
                    out += "<h3>" + escape(heading) + "</h3>\n"
                }
            } else if trimmed.hasPrefix("- ") {
                endParagraph()
                let item = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                if !item.isEmpty {
                    items.append(item)
                }
            } else {
                endList()
                paragraph.append(trimmed)
            }
        }
        endParagraph()
        endList()
        return out
    }
}
