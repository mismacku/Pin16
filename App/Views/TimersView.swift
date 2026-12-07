import OBDCore
import SwiftUI

/// The acceleration timers as a page of the Dash: 0-60 mph, the eighth mile and the
/// quarter mile from a stop, for the run under way, the last run and the best.
///
/// The timer arms by itself once the truck has stood still for a second and starts when
/// it moves (see `SprintTimer`). The times come from the truck's speed reading, in whole
/// km/h about seven times a second, so they are estimates to about ±0.15 s. The best
/// times are cleared from the page's ··· menu, which asks first.
struct TimersView: View {
    @EnvironmentObject private var computer: DriveComputer

    @State private var isConfirmingReset = false

    var body: some View {
        DashPageFrame {
            Button(role: .destructive) {
                isConfirmingReset = true
            } label: {
                Label("Reset best times", systemImage: "arrow.counterclockwise")
            }
        } upright: {
            upright
        } sideways: {
            sideways
        }
        .confirmationDialog("Reset the best times?", isPresented: $isConfirmingReset, titleVisibility: .visible) {
            Button("Reset best times", role: .destructive) {
                computer.resetBests()
            }
        } message: {
            Text("The best 0-60, eighth and quarter mile are cleared. The last run stays.")
        }
    }

    // MARK: Layouts

    private var upright: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                DashPageTitle(title: "Timers")
                SprintStatusCard(phase: computer.sprintPhase, clock: 64)
                table(figure: 22)
                lastRun
                notes
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
    }

    private var sideways: some View {
        HStack(alignment: .top, spacing: 12) {
            SprintStatusCard(phase: computer.sprintPhase, clock: 56)
                .frame(width: 260)
                .frame(maxHeight: .infinity, alignment: .top)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    table(figure: 20)
                    lastRun
                    notes
                }
            }
        }
    }

    // MARK: Times

    /// This run while one is under way, the last run, and the best.
    private func table(figure: CGFloat) -> some View {
        let current = computer.sprintCurrent
        let last = computer.sprints.last
        let records = computer.sprints
        var columns: [String] = []
        var zeroToSixty: [DashTableFigure] = []
        var eighth: [DashTableFigure] = []
        var quarter: [DashTableFigure] = []
        if let current = current {
            columns.append("This run")
            zeroToSixty.append(Self.seconds(current.zeroToSixty))
            eighth.append(Self.pass(current.eighthMile))
            quarter.append(Self.pass(current.quarterMile))
        }
        columns.append("Last run")
        zeroToSixty.append(Self.seconds(last?.zeroToSixty))
        eighth.append(Self.pass(last?.eighthMile))
        quarter.append(Self.pass(last?.quarterMile))

        columns.append("Best")
        zeroToSixty.append(Self.seconds(records.bestZeroToSixty))
        eighth.append(Self.pass(records.bestEighthMile))
        quarter.append(Self.pass(records.bestQuarterMile))

        return DashFigureTable(
            columns: columns,
            lines: [
                DashTableLine(title: "0-60 mph", figures: zeroToSixty),
                DashTableLine(title: "1/8 mile", figures: eighth),
                DashTableLine(title: "1/4 mile", figures: quarter),
            ],
            figure: figure
        )
    }

    private static func seconds(_ value: Double?) -> DashTableFigure {
        DashTableFigure(value: DashFigure.number(value, decimals: 2), unit: DashFigure.unit("s", for: value))
    }

    /// A timed pass: its time, and under it the speed at its end.
    private static func pass(_ pass: SprintResult.Pass?) -> DashTableFigure {
        guard let pass = pass else { return DashTableFigure(value: DriveFormat.none) }
        return DashTableFigure(
            value: DashFigure.number(pass.seconds, decimals: 2),
            unit: "s",
            detail: "at " + DriveFormat.value(pass.trapMPH, decimals: 1, unit: "mph")
        )
    }

    /// When the last run was, or that there has been none.
    private var lastRun: some View {
        let text: String
        if let last = computer.sprints.last {
            text = "Last run " + last.started.formatted(date: .abbreviated, time: .shortened)
        } else {
            text = "No run yet."
        }
        return Text(text)
            .font(.subheadline)
            .foregroundStyle(Color.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 6) {
            DashNote("Stop for a second to arm; the clock starts as the truck moves. A run ends at the quarter mile, or early if the speed drops back by more than 3 mph.")
            DashNote("Estimates from the truck's speed reading, to about ±0.15 s. Recordings played back show as the last run but never set a best.")
        }
    }
}

/// The timer's state, large: waiting for a stop, ready, or the clock of the run under way.
private struct SprintStatusCard: View {
    let phase: SprintTimer.Phase
    /// The size of the running clock's figures.
    let clock: CGFloat

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
            .background(Look.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .waitingForStop:
            SprintState(
                symbol: "pause.circle",
                title: "Waiting for a stop",
                detail: "Bring the truck to a stop to arm.",
                tint: Look.dim
            )
        case .ready:
            SprintState(
                symbol: "flag.checkered",
                title: "Ready",
                detail: "The clock starts as the truck moves.",
                tint: Look.accent
            )
        case .running(let started):
            RunningClock(started: started, size: clock)
        }
    }
}

/// The timer's state in words, with its symbol.
private struct SprintState: View {
    let symbol: String
    let title: String
    let detail: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(Look.dim)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The clock of the run under way, ticking on the phone's own time between replies.
private struct RunningClock: View {
    let started: Date
    let size: CGFloat

    var body: some View {
        TimelineView(.periodic(from: started, by: 0.1)) { context in
            VStack(alignment: .leading, spacing: 4) {
                DashCellTitle("Running")
                CellFigure(
                    text: DashFigure.number(context.date.timeIntervalSince(started), decimals: 1),
                    unit: "s",
                    size: size,
                    weight: .bold
                )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Running")
    }
}
