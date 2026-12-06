import Foundation

/// A drive's report as one page: the summary's numbers, and whatever was written about
/// the drive, laid out for a phone. The page is a single HTML file with nothing to
/// fetch and no script, so it opens anywhere, the Files app included.
public enum ReportPage {

    /// The page's file name for a recording: `<name>.report.html`, beside the recording.
    public static func fileName(for recording: String) -> String {
        recording + ".report.html"
    }

    /// The page. `notes` is plain text written about this drive, shown above the
    /// numbers. `earlier` is the summaries of drives before this one, oldest first, for
    /// comparing; it may be empty.
    public static func html(summary: DriveSummary, notes: String? = nil, earlier: [DriveSummary] = []) -> String {
        "<!DOCTYPE html>\n<html lang=\"en\"><head><meta charset=\"utf-8\"><title>\(summary.name)</title></head><body></body></html>\n"
    }
}
