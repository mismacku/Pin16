import OBDCore
import SwiftUI
import UIKit

/// A number setting typed in, kept once it is a number within `range`.
struct SettingsNumberRow: View {
    let label: String
    let unit: String
    let value: Double
    let range: ClosedRange<Double>
    let set: (Double) -> Void

    @State private var text = ""

    private var typed: Double? {
        guard let number = NumberEntry.parse(text), range.contains(number) else { return nil }
        return number
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            SettingsEntryField(label: label, unit: unit, text: $text)
            if typed == nil {
                Text("Enter a number from \(NumberEntry.text(range.lowerBound)) to \(NumberEntry.text(range.upperBound)).")
                    .font(.footnote)
                    .foregroundStyle(Color.red)
            }
        }
        .onAppear {
            text = NumberEntry.text(value)
        }
        .onChange(of: text) { (_: String, _: String) in
            if let number = typed, number != value {
                set(number)
            }
        }
    }
}

/// A label, a number field and its unit, on one line.
struct SettingsEntryField: View {
    let label: String
    let unit: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
            Spacer(minLength: 8)
            TextField(label, text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 110)
            Text(unit)
                .foregroundStyle(Color.secondary)
                .frame(minWidth: 36, alignment: .leading)
        }
        .frame(minHeight: 44)
    }
}

/// For the pages with numbers to type: the number pad has no return key, so a Done
/// button sits over it, and scrolling the page puts it away.
struct SettingsNumberKeyboard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        _ = UIApplication.shared.sendAction(
                            #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
                        )
                    }
                }
            }
    }
}
