import SwiftUI
import WidgetKit

/// The widget extension's entry point. It holds one thing: the Live Activity shown while
/// a recording is under way. There are no Home Screen widgets.
@main
struct Pin16WidgetsBundle: WidgetBundle {
    var body: some Widget {
        RecordingLiveActivity()
    }
}
