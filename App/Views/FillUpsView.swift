import SwiftUI

/// The fill-up log: what the pump said at each fill-up, the tank's true mpg beside the
/// app's own, and the correction that follows from them.
///
/// `openNew` shows the sheet for a new fill-up without a tap, for screenshots.
struct FillUpsView: View {
    let openNew: Bool

    init(openNew: Bool = false) {
        self.openNew = openNew
    }

    var body: some View {
        Text("Fill-ups")
            .navigationTitle("Fill-ups")
    }
}
