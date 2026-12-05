import OBDCore
import SwiftUI

/// The acceleration timers: 0-60 mph, the eighth mile and the quarter mile from a stop.
///
/// The timer arms by itself once the truck has stood still for a second and starts when
/// it moves (see `SprintTimer`). The times come from the truck's speed reading, in whole
/// km/h about seven times a second, so they are estimates to about ±0.15 s.
struct TimersView: View {
    @EnvironmentObject private var computer: DriveComputer

    @State private var isConfirmingReset = false

    var body: some View {
        List {
            Section {
                status
            } footer: {
                Text("Stop for a second to arm; the clock starts as the truck moves. A run ends at the quarter mile, or early if the speed drops back by more than 3 mph.")
            }

            if let current = computer.sprintCurrent {
                Section {
                    SprintRows(run: current)
                } header: {
                    Text("This run")
                }
            }

            Section {
                if let last = computer.sprints.last {
                    SprintRows(run: last)
                    DriveValueRow(title: "When", value: last.started.formatted(date: .abbreviated, time: .shortened))
                } else {
                    Text("No run yet.")
                        .foregroundStyle(Color.secondary)
                }
            } header: {
                Text("Last run")
            }

            Section {
                DriveValueRow(title: "0-60 mph", value: seconds(computer.sprints.bestZeroToSixty))
                DriveValueRow(title: "1/8 mile", value: DriveFormat.pass(computer.sprints.bestEighthMile))
                DriveValueRow(title: "1/4 mile", value: DriveFormat.pass(computer.sprints.bestQuarterMile))
                Button(role: .destructive) {
                    isConfirmingReset = true
                } label: {
                    Text("Reset best times")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            } header: {
                Text("Best")
            } footer: {
                Text("Estimates from the truck's speed reading, to about ±0.15 s. Recordings played back show as the last run but never set a best.")
            }
        }
        .navigationTitle("Timers")
        .confirmationDialog("Reset the best times?", isPresented: $isConfirmingReset, titleVisibility: .visible) {
            Button("Reset best times", role: .destructive) {
                computer.resetBests()
            }
        } message: {
            Text("The best 0-60, eighth and quarter mile are cleared. The last run stays.")
        }
    }

    @ViewBuilder
    private var status: some View {
        switch computer.sprintPhase {
        case .waitingForStop:
            StatusRow(symbol: "pause.circle", title: "Waiting for a stop", detail: "Bring the truck to a stop to arm.")
        case .ready:
            StatusRow(symbol: "flag.checkered", title: "Ready", detail: "The clock starts as the truck moves.")
        case .running(let started):
            RunningClock(started: started)
        }
    }

    private func seconds(_ value: Double?) -> String {
        DriveFormat.value(value, decimals: 2, unit: "s")
    }
}

/// The timer's state in words.
private struct StatusRow: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The clock of the run under way, ticking on the phone's own time between replies.
private struct RunningClock: View {
    let started: Date

    var body: some View {
        TimelineView(.periodic(from: started, by: 0.1)) { context in
            HStack(spacing: 12) {
                Image(systemName: "timer")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 44, height: 44)
                Text(DriveFormat.value(context.date.timeIntervalSince(started), decimals: 1, unit: "s"))
                    .font(.largeTitle.weight(.semibold))
                    .monospacedDigit()
            }
        }
        .accessibilityLabel("Running")
    }
}

/// One run's marks.
private struct SprintRows: View {
    let run: SprintResult

    var body: some View {
        DriveValueRow(title: "0-60 mph", value: DriveFormat.value(run.zeroToSixty, decimals: 2, unit: "s"))
        DriveValueRow(title: "1/8 mile", value: DriveFormat.pass(run.eighthMile))
        DriveValueRow(title: "1/4 mile", value: DriveFormat.pass(run.quarterMile))
    }
}
