import OBDCore
import SwiftUI

/// Full-throttle pulls found in the recordings, each with its report, and two of them
/// side by side. With a recording, only that recording's pulls.
///
/// `launch` opens a screen without a tap, for screenshots: "report" is the first pull's
/// report and "compare" is the first two pulls side by side.
///
/// Pushed inside the Recordings tab's navigation stack, from "From all recordings" and
/// from a recording's Charts and details, so it has none of its own.
struct PullsView: View {
    let recording: Recording?
    let launch: String?

    @EnvironmentObject private var recordings: RecordingStore
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: AppSettings

    @StateObject private var store = PullStore()

    /// Picking two pulls to compare.
    @State private var isPicking = false
    /// The picked pulls' ids, in the order picked; at most two.
    @State private var picked: [String] = []
    @State private var openedReport: FoundPull?
    @State private var openedPair: PullPair?
    @State private var didLaunch = false

    init(recording: Recording? = nil, launch: String? = nil) {
        self.recording = recording
        self.launch = launch
    }

    var body: some View {
        List {
            if !store.hasLoaded {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Looking for pulls")
                            .foregroundStyle(Look.dim)
                    }
                    .frame(minHeight: 44)
                }
            } else if store.recordings.isEmpty {
                emptySection
            } else {
                if isPicking {
                    Section {
                        Text(pickingHint)
                            .font(.subheadline)
                            .foregroundStyle(Look.dim)
                        Button {
                            compareThePicked()
                        } label: {
                            Text("Show side by side")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .disabled(picked.count != 2)
                    }
                }
                ForEach(store.recordings) { (entry: RecordingPulls) in
                    Section {
                        ForEach(entry.pulls) { (pull: FoundPull) in
                            pullRow(pull)
                        }
                    } header: {
                        Text(entry.name + " · " + entry.started)
                    }
                }
            }
            if !store.unreadable.isEmpty {
                Section {
                    Text("Could not be read: " + store.unreadable.joined(separator: ", "))
                        .font(.footnote)
                        .foregroundStyle(Look.dim)
                }
            }
        }
        .navigationTitle(recording == nil ? "Pulls" : "Pulls in this recording")
        .navigationBarTitleDisplayMode(recording == nil ? .automatic : .inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(isPicking ? "Cancel" : "Compare") {
                    isPicking.toggle()
                    picked = []
                }
                .disabled(store.allPulls.count < 2)
            }
        }
        .navigationDestination(item: $openedReport) { (pull: FoundPull) in
            PullReportView(pull: pull)
        }
        .navigationDestination(item: $openedPair) { (pair: PullPair) in
            PullCompareView(a: pair.a, b: pair.b)
        }
        .task(id: loadKey) {
            await load()
        }
        .refreshable {
            recordings.refresh()
            await load()
        }
    }

    // MARK: Rows

    @ViewBuilder
    private func pullRow(_ pull: FoundPull) -> some View {
        if isPicking {
            Button {
                togglePick(pull)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: picked.contains(pull.id) ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(picked.contains(pull.id) ? Look.accent : Look.dim)
                        .accessibilityHidden(true)
                    PullRow(pull: pull)
                }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(picked.contains(pull.id) ? AccessibilityTraits.isSelected : AccessibilityTraits())
        } else {
            NavigationLink {
                PullReportView(pull: pull)
            } label: {
                PullRow(pull: pull)
            }
        }
    }

    private var emptySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Label("No pulls yet", systemImage: "flag.checkered")
                    .font(.headline)
                Text("A pull is the accelerator held at least \(Int(PullFinder.pedalThreshold)) percent of the way down for at least \(String(format: "%.1f", PullFinder.minimumSeconds)) seconds in a recording. Each one gets a report: estimated boost, power and torque, timing, fuel trims, intake air temperature and where it shifted.")
                    .font(.subheadline)
                    .foregroundStyle(Look.dim)
                Text("Recordings made from now on read the engine about seven times a second, which is the detail a pull report needs. Older recordings, at one reading a second, still show their pulls, with less detail.")
                    .font(.subheadline)
                    .foregroundStyle(Look.dim)
            }
            .padding(.vertical, 6)
        }
    }

    private var pickingHint: String {
        switch picked.count {
        case 0: return "Pick two pulls to see them side by side."
        case 1: return "Pick one more."
        default: return "Two picked. Picking another drops the first."
        }
    }

    // MARK: Picking

    private func togglePick(_ pull: FoundPull) {
        if let index = picked.firstIndex(of: pull.id) {
            picked.remove(at: index)
        } else {
            if picked.count >= 2 {
                picked.removeFirst()
            }
            picked.append(pull.id)
        }
    }

    private func compareThePicked() {
        let all = store.allPulls
        let chosen = picked.compactMap { (id: String) -> FoundPull? in
            all.first { $0.id == id }
        }
        guard chosen.count == 2 else { return }
        openedPair = PullPair(a: chosen[0], b: chosen[1])
        isPicking = false
        picked = []
    }

    // MARK: Loading

    private var usesSamples: Bool {
        recording == nil && LaunchOptions().samplePulls
    }

    /// What the list depends on: the recordings shown, the fuel correction and what the
    /// pedal reads released and floored.
    private var loadKey: String {
        let ids: [String] = recording.map { [$0.id] } ?? recordings.recordings.map(\.id)
        return (usesSamples ? "samples|" : "") + ids.joined(separator: ",")
            + "|\(settings.fuelCorrection)|\(settings.pedalReleased)|\(settings.pedalFloored)"
    }

    private func load() async {
        if usesSamples {
            await store.loadSamples(rules: model.rules, fuelCorrection: settings.fuelCorrection)
        } else {
            let list: [Recording] = recording.map { [$0] } ?? recordings.recordings
            await store.load(
                list, rules: model.rules, fuelCorrection: settings.fuelCorrection, pedal: settings.pedalRange
            )
        }
        openAtLaunch()
    }

    /// Opens the screen the launch arguments asked for, once, when the pulls are in.
    private func openAtLaunch() {
        guard !didLaunch, let launch = launch else { return }
        didLaunch = true
        let all = store.allPulls
        if launch == "report", let first = all.first {
            openedReport = first
        } else if launch == "compare", all.count >= 2 {
            openedPair = PullPair(a: all[0], b: all[1])
        }
    }
}

/// Two pulls to show side by side.
struct PullPair: Identifiable, Hashable {
    let a: FoundPull
    let b: FoundPull

    var id: String { a.id + "|" + b.id }
}

/// One pull in a list: what matters at a glance.
struct PullRow: View {
    let pull: FoundPull

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(PullFormat.headline(pull.report))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color.primary)
            HStack(spacing: 8) {
                Text("Pull \(pull.number), " + PullFormat.startText(pull.report))
                if let rpm = pull.report.rpmHighest {
                    Text("to " + PullFormat.text(rpm, .rpm))
                }
                if pull.report.isCoarse {
                    Text("one reading a second")
                }
            }
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(Look.dim)
        }
        .frame(minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
