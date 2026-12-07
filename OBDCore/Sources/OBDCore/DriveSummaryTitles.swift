import Foundation

/// What the screen calls each value a summary names, worded as the app's
/// `Presentation.title(for:)` words it, so the summary and the Data tab agree. OBDCore
/// cannot see the app, so the few titles a summary needs are copied here.
///
/// One differs: the app's title for boost ends "(estimated)", and here it does not,
/// because a summary says that with `Extreme.isEstimate` and whatever shows the summary
/// adds the word itself.
enum DriveSummaryTitles {

    static let byField: [String: String] = [
        "rpm": "Engine speed",
        "speed": "Speed",
        "boost": "Boost",
        "coolant": "Coolant",
        "iat": "Intake air",
        "atf_temp": "Transmission fluid",
        "battery": "Battery",
        "cat_temp_1": "Catalyst 1",
        "cat_temp_2": "Catalyst 2",
        "knock_feedback": "Knock feedback",
    ]

    /// The title for a field, or its own name for one not listed, as the app does.
    static func title(for field: String) -> String {
        byField[field] ?? field
    }
}
