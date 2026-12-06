import OBDCore
import SwiftUI
import UIKit

/// The sheet for a new fill-up: gallons, odometer, whether the tank was filled, the
/// price and the date. Save stays off until every field can be used, and a field that
/// cannot says why under it.
struct FillUpEntrySheet: View {
    @EnvironmentObject private var store: FillUpStore
    @Environment(\.dismiss) private var dismiss

    @State private var gallons = ""
    @State private var odometer = ""
    @State private var price = ""
    @State private var isFull = true
    @State private var date = Date()

    private var entry: FillUpEntry {
        store.check(gallons: gallons, odometer: odometer, price: price, date: date)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    FillUpEntryField(label: "Gallons", unit: "gal", text: $gallons, problem: entry.gallonsProblem)
                    FillUpEntryField(label: "Odometer", unit: "mi", text: $odometer, problem: entry.odometerProblem)
                    Toggle("Filled to full", isOn: $isFull)
                        .frame(minHeight: 44)
                } footer: {
                    Text(pumpFooter)
                }

                Section {
                    FillUpEntryField(label: "Price", unit: "$/gal", text: $price, problem: entry.priceProblem)
                    VStack(alignment: .leading, spacing: 4) {
                        DatePicker("Date", selection: $date)
                            .frame(minHeight: 44)
                        if let problem = entry.dateProblem {
                            Text(problem)
                                .font(.footnote)
                                .foregroundStyle(Color.red)
                        }
                    }
                } footer: {
                    Text("The price is optional. With it, the log shows what each fill-up cost and each tank's cost a mile.")
                }
            }
            .navigationTitle("New fill-up")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .disabled(!entry.isValid)
                }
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

    /// How to fill, and the odometer at the last fill-up for reference.
    private var pumpFooter: String {
        var text = "Fill to the first click of the nozzle and turn on Filled to full. A partial fill-up is added into the next full tank."
        if let last = store.log.last {
            text += " Last fill-up: " + FillUpFormat.odometer(last.odometer) + "."
        }
        return text
    }

    private func save() {
        let checked = entry
        guard checked.isValid, let pumped = checked.gallons, let miles = checked.odometer else { return }
        if store.add(gallons: pumped, odometer: miles, isFull: isFull,
                     pricePerGallon: checked.pricePerGallon, date: date) {
            dismiss()
        }
    }
}

/// A label, a number field and its unit on one line, and under them what is wrong with
/// the number, if anything.
private struct FillUpEntryField: View {
    let label: String
    let unit: String
    @Binding var text: String
    let problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(label)
                Spacer(minLength: 8)
                TextField(label, text: $text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(maxWidth: 140)
                Text(unit)
                    .foregroundStyle(Color.secondary)
                    .frame(minWidth: 44, alignment: .leading)
            }
            .frame(minHeight: 44)
            if let problem = problem {
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(Color.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
