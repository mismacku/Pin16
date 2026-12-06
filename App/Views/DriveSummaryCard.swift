import OBDCore
import SwiftUI

/// The recording's summary, near the top of its page: one section of the list.
///
/// It leads with distance, estimated mpg, time moving and top speed, then the highest of
/// each value worth watching (anything at caution or danger in colour and in a word),
/// then a short line for each part of the drive that has something to say. What is
/// chosen and how it is worded is `DriveSummaryCardRows`. While the summary is being
/// made the section holds a quiet progress row; when none can be made it holds nothing.
struct DriveSummaryCard: View {
    let recording: Recording

    @EnvironmentObject private var summaries: SummaryStore

    @State private var rows: DriveSummaryCardRows?
    @State private var isMaking = true

    private let columns: [GridItem] = [
        GridItem(.flexible(), spacing: 12, alignment: .topLeading),
        GridItem(.flexible(), spacing: 12, alignment: .topLeading),
    ]

    var body: some View {
        Section {
            if isMaking {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Summing up the drive")
                        .font(.subheadline)
                        .foregroundStyle(Look.dim)
                }
                .frame(minHeight: 44)
            } else if let rows = rows {
                if !rows.figures.isEmpty {
                    figuresGrid(rows.figures)
                }
                if !rows.peaks.isEmpty {
                    peaksGrid(rows.peaks)
                }
                ForEach(rows.notes) { (note: DriveSummaryCardRows.Note) in
                    DriveSummaryNoteRow(note: note)
                }
            }
        } header: {
            if hasContent {
                Text("Drive summary")
            }
        } footer: {
            if hasContent {
                Text("Mpg, fuel and boost are estimated. Peaks are the highest reached.")
            }
        }
        .task(id: recording.id) {
            await load()
        }
    }

    private var hasContent: Bool {
        guard !isMaking, let rows = rows else { return false }
        return !rows.isEmpty
    }

    private func load() async {
        if rows == nil {
            isMaking = true
        }
        let summary = await summaries.summary(for: recording)
        if let summary = summary {
            rows = DriveSummaryCardRows(summary: summary)
        } else {
            rows = nil
        }
        isMaking = false
    }

    // MARK: Parts

    private func figuresGrid(_ figures: [DriveSummaryCardRows.Figure]) -> some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
            ForEach(figures) { (figure: DriveSummaryCardRows.Figure) in
                DriveSummaryFigureCell(figure: figure)
            }
        }
        .padding(.vertical, 6)
    }

    private func peaksGrid(_ peaks: [DriveSummaryCardRows.Peak]) -> some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            ForEach(peaks) { (peak: DriveSummaryCardRows.Peak) in
                DriveSummaryPeakCell(peak: peak)
            }
        }
        .padding(.vertical, 6)
    }
}

/// The colour for a summary's level, or nil where it is normal and keeps its own.
private func driveSummaryColor(_ level: DriveSummary.Level) -> Color? {
    switch level {
    case .normal:
        return nil
    case .caution:
        return DashColor.caution
    case .danger:
        return DashColor.danger
    }
}

/// One headline number: its name, the number, and a quieter line under it.
private struct DriveSummaryFigureCell: View {
    let figure: DriveSummaryCardRows.Figure

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(figure.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Look.dim)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(figure.value)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let detail = figure.detail {
                Text(detail)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Look.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The highest one value reached, coloured and worded when it reached caution or danger.
private struct DriveSummaryPeakCell: View {
    let peak: DriveSummaryCardRows.Peak

    var body: some View {
        let color: Color = driveSummaryColor(peak.level) ?? Color.primary
        VStack(alignment: .leading, spacing: 2) {
            Text(peak.title)
                .font(.caption)
                .foregroundStyle(Look.dim)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(peak.value)
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let word = peak.levelWord {
                    Label(word, systemImage: peak.level == .danger ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(color)
                        .labelStyle(.titleAndIcon)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A short line about one part of the drive, with a sign when it is worth a look.
private struct DriveSummaryNoteRow: View {
    let note: DriveSummaryCardRows.Note

    var body: some View {
        let color: Color? = driveSummaryColor(note.level)
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: note.level == .normal ? "info.circle" : "exclamationmark.triangle.fill")
                .font(.subheadline)
                .foregroundStyle(color ?? Look.dim)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(note.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(color ?? Color.primary)
                Text(note.text)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Look.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}
