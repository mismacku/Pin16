import AppIntents
import Foundation

/// How the Live Activity's Mark button reaches the app's model: `LockScreenController`
/// sets `mark` when it is attached, to a closure that calls
/// `model.mark(at: Date(), source: .phone)` and nothing else.
///
/// In the widget extension it is never set, so a mark cannot be made from there.
enum LockScreenMarkRelay {
    @MainActor static var mark: (() -> Void)?
}

/// The Mark button on the Lock Screen and in the Dynamic Island: marks the moment in the
/// recording under way, exactly as the app's own Mark button does. A mark only adds a
/// line to a file on the phone; this never connects, disconnects, reads or clears codes,
/// or sends anything toward the truck.
///
/// It is a `LiveActivityIntent`, so the system runs `perform()` in the app's process, not
/// the widget extension's (WidgetKit, "Adding interactivity to widgets and Live
/// Activities"). The app is running whenever the Live Activity is up, since there is one
/// only while a recording is under way. On a locked phone the system asks for Face ID or
/// the passcode before it runs the button's intent.
struct MarkIntent: LiveActivityIntent {

    static var title: LocalizedStringResource = "Mark this moment"
    static var description = IntentDescription("Marks the moment in the recording under way in Pin16.")

    init() {}

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            LockScreenMarkRelay.mark?()
        }
        return .result()
    }
}
