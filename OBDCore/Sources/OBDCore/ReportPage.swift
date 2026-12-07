import Foundation

/// A drive's report as one page: the summary's numbers, and whatever was written about
/// the drive, laid out for a phone. The page is a single HTML file with nothing to
/// fetch and no script, so it opens anywhere, the Files app included.
public enum ReportPage {

    /// The page's file name for a recording: `<name>.report.html`, beside the recording.
    public static func fileName(for recording: String) -> String {
        recording + ".report.html"
    }

    /// The page. `notes` is plain text written about this drive, shown under the
    /// headline numbers and above the rest. `earlier` is the summaries of drives before this one, oldest first, for
    /// comparing; it may be empty.
    public static func html(summary: DriveSummary, notes: String? = nil, earlier: [DriveSummary] = []) -> String {
        let parts: [String?] = [
            ReportPageSections.tiles(summary),
            ReportPageSections.notes(notes),
            ReportPageSections.comparison(summary, earlier: earlier),
            ReportPageSections.misfires(summary),
            ReportPageSections.peaks(summary),
            ReportPageSections.traces(summary),
            ReportPageSections.pulls(summary),
            ReportPageSections.trims(summary),
            ReportPageSections.time(summary),
            ReportPageSections.switches(summary),
            ReportPageSections.recording(summary),
        ]
        var out = "<!DOCTYPE html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\">\n"
        out += "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
        out += "<meta name=\"color-scheme\" content=\"light dark\">\n"
        out += "<title>" + ReportPageMarkup.escape(summary.name) + "</title>\n"
        out += "<style>\n" + ReportPageStyle.css + "\n</style>\n</head>\n<body>\n<main>\n"
        out += ReportPageSections.header(summary)
        for part in parts {
            if let part = part {
                out += part
            }
        }
        out += "<p class=\"foot\">Made by Pin16 from the recording " + ReportPageMarkup.escape(summary.name) + ".</p>\n"
        out += "</main>\n</body>\n</html>\n"
        return out
    }
}
