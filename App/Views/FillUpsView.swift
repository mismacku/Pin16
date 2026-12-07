import OBDCore
import SwiftUI

/// The fill-up log: what the pump said at each fill-up, the tank's true mpg beside the
/// app's own, and the correction that follows from them.
///
/// `openNew` shows the sheet for a new fill-up without a tap, for screenshots.
struct FillUpsView: View {
    @EnvironmentObject private var store: FillUpStore

    let openNew: Bool

    @State private var isAdding = false
    @State private var hasOpened = false
    /// The fill-up waiting for the owner to confirm its deletion.
    @State private var pendingDelete: FillUp?

    init(openNew: Bool = false) {
        self.openNew = openNew
    }

    var body: some View {
        List {
            Section {
                FillUpSummaryCard()
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
            }

            Section {
                Toggle("Set the fuel correction from fill-ups", isOn: $store.setsCorrection)
                    .frame(minHeight: 44)
            } footer: {
                Text("While this is on, each fill-up sets the fuel correction in Settings › Truck to the average of the last three tanks the app saw most of.")
            }

            if store.log.fillUps.isEmpty {
                Section {
                    Text("Fill to the first click of the nozzle each time, then tap + and enter the gallons and the odometer. After the second full fill-up the app has a tank to measure, and shows its true mpg beside its own estimate.")
                        .foregroundStyle(Look.dim)
                        .padding(.vertical, 6)
                }
            } else {
                Section {
                    ForEach(newestFirst) { (fillUp: FillUp) in
                        FillUpRow(fillUp: fillUp, tank: tanksByEnd[fillUp.id], isFirst: fillUp.id == firstID)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button {
                                    pendingDelete = fillUp
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                .tint(Color.red)
                            }
                    }
                } header: {
                    Text("Fill-ups")
                } footer: {
                    Text("Swipe left on a fill-up to delete it.")
                }
            }
        }
        .navigationTitle("Fill-ups")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    isAdding = true
                } label: {
                    Image(systemName: "plus")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("New fill-up")
            }
        }
        .sheet(isPresented: $isAdding) {
            FillUpEntrySheet()
                .environmentObject(store)
        }
        .confirmationDialog(
            "Delete this fill-up?",
            isPresented: isConfirmingDelete,
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { (fillUp: FillUp) in
            Button("Delete fill-up", role: .destructive) {
                store.delete(fillUp.id)
                pendingDelete = nil
            }
        } message: { (_: FillUp) in
            Text("Its gallons and odometer are removed, and the tanks around it are measured again. This cannot be undone.")
        }
        .onAppear {
            if openNew && !hasOpened {
                hasOpened = true
                isAdding = true
            }
        }
    }

    private var newestFirst: [FillUp] {
        Array(store.log.fillUps.reversed())
    }

    private var firstID: UUID? {
        store.log.fillUps.first?.id
    }

    private var tanksByEnd: [UUID: Tank] {
        var result: [UUID: Tank] = [:]
        for tank in store.tanks {
            result[tank.id] = tank
        }
        return result
    }

    private var isConfirmingDelete: Binding<Bool> {
        Binding<Bool>(
            get: { pendingDelete != nil },
            set: { (shown: Bool) in
                if !shown {
                    pendingDelete = nil
                }
            }
        )
    }
}

/// The correction in use and what the app has seen since the last fill-up.
private struct FillUpSummaryCard: View {
    @EnvironmentObject private var store: FillUpStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Fuel correction")
                    .font(.subheadline)
                    .foregroundStyle(Look.dim)
                Text(String(format: "%.2f ×", store.correctionInUse))
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Look.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            Text("Since the last fill-up")
                .font(.subheadline)
                .foregroundStyle(Look.dim)
            HStack(alignment: .top, spacing: 24) {
                FillUpStat(
                    title: "Miles the app saw",
                    value: String(format: "%.0f", store.tally.milesSeen),
                    unit: "mi"
                )
                FillUpStat(
                    title: "Fuel (est.)",
                    value: String(format: "%.1f", store.tally.shownGallons),
                    unit: "gal"
                )
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Look.card)
        )
    }

    /// Where the correction in use comes from.
    private var note: String {
        let needed = "It needs two full fill-ups with the app connected for at least half the miles between them."
        guard store.setsCorrection else {
            if let suggestion = store.suggestion {
                return "Set by hand in Settings › Truck. The fill-ups suggest " + FillUpFormat.factor(suggestion.factor) + "."
            }
            return "Set by hand in Settings › Truck."
        }
        guard let suggestion = store.suggestion else {
            if abs(store.correctionInUse - 1) < 0.0005 {
                return "Still the starting 1.00. " + needed
            }
            return "Set in Settings › Truck until fill-ups can set it. " + needed
        }
        let tanks = suggestion.tanks == 1 ? "the last tank" : "the last \(suggestion.tanks) tanks"
        if abs(store.correctionInUse - suggestion.factor) < 0.0005 {
            return "From " + tanks + "."
        }
        return "The fill-ups suggest " + FillUpFormat.factor(suggestion.factor) + ", from " + tanks
            + ". It is set again at the next fill-up."
    }
}

/// A figure on the summary card.
private struct FillUpStat: View {
    let title: String
    let value: String
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(unit)
                    .font(.subheadline)
                    .foregroundStyle(Look.dim)
            }
            Text(title)
                .font(.caption)
                .foregroundStyle(Look.dim)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One fill-up, and the tank it ends if it ends one.
private struct FillUpRow: View {
    let fillUp: FillUp
    let tank: Tank?
    /// The oldest fill-up, which starts the log and ends no tank.
    let isFirst: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(fillUp.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.headline)
                Spacer(minLength: 8)
                if !fillUp.isFull {
                    Text("Partial")
                        .font(.subheadline)
                        .foregroundStyle(Look.dim)
                }
            }
            Text(String(format: "%.2f gal", fillUp.gallons) + "  ·  " + FillUpFormat.odometer(fillUp.odometer))
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Color.secondary)

            if let tank = tank, let pump = tank.pumpMPG {
                TankFigures(tank: tank, pumpMPG: pump)
            } else if !fillUp.isFull {
                Text("Counted in the next full tank.")
                    .font(.footnote)
                    .foregroundStyle(Look.dim)
            } else if isFirst {
                Text("The start of the first tank. The next full fill-up measures it.")
                    .font(.footnote)
                    .foregroundStyle(Look.dim)
            }

            if let cost = costLine {
                Text(cost)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Look.dim)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    /// "$65.77 at $3.24/gal · $0.22 a mile", or nil without a price.
    private var costLine: String? {
        guard let cost = fillUp.cost, let price = fillUp.pricePerGallon else { return nil }
        var line = FillUpFormat.dollars(cost) + " at " + FillUpFormat.price(price) + "/gal"
        if let perMile = tank?.costPerMile {
            line += "  ·  " + FillUpFormat.dollars(perMile) + " a mile"
        }
        return line
    }
}

/// A tank's pump mpg, large, the app's beside it, and how much of it the app saw.
private struct TankFigures: View {
    let tank: Tank
    let pumpMPG: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 20) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(String(format: "%.1f", pumpMPG))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text("mpg at the pump")
                        .font(.caption)
                        .foregroundStyle(Look.dim)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(appMPG)
                        .font(.system(size: 22, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.secondary)
                    Text("app's mpg (est.)")
                        .font(.caption)
                        .foregroundStyle(Look.dim)
                }
            }
            Text("The app saw " + String(format: "%.0f", tank.milesSeen) + " of "
                 + String(format: "%.0f", tank.miles) + " miles.")
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Look.dim)
            if let problem = tank.problem {
                Text("Not used for the correction: " + problem)
                    .font(.footnote)
                    .foregroundStyle(Look.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var appMPG: String {
        guard let mpg = tank.appShownMPG else { return DriveFormat.none }
        return String(format: "%.1f", mpg)
    }
}

/// Text for the fill-up screens.
enum FillUpFormat {

    /// "$65.77".
    static func dollars(_ value: Double) -> String {
        String(format: "$%.2f", value)
    }

    /// A price a gallon: "$3.24", or "$3.199" where the pump shows a tenth of a cent.
    static func price(_ value: Double) -> String {
        let cents = (value * 100).rounded()
        if abs(value * 100 - cents) < 0.001 {
            return String(format: "$%.2f", value)
        }
        return String(format: "$%.3f", value)
    }

    /// "48,516 mi".
    static func odometer(_ miles: Double) -> String {
        Int(miles.rounded()).formatted() + " mi"
    }

    /// "1.06".
    static func factor(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}
