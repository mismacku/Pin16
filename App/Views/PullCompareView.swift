import OBDCore
import SwiftUI

/// Two pulls side by side: each named at the top, then the same lines for both with the
/// difference, B less A.
///
/// Pushed from the Pulls list, so it has no navigation stack of its own.
struct PullCompareView: View {
    let a: FoundPull
    let b: FoundPull

    /// The width of each value column, in points: room for "5,400 rpm" in the footnote
    /// font.
    private static let valueWidth: CGFloat = 78
    private static let differenceWidth: CGFloat = 64

    var body: some View {
        let rows = PullComparison.rows(a.report, b.report)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    PullCompareName(letter: "A", pull: a)
                    PullCompareName(letter: "B", pull: b)
                }

                if a.report.isCoarse || b.report.isCoarse {
                    Label("One reading a second in at least one of them: short peaks can be missed.", systemImage: "info.circle")
                        .font(.subheadline)
                        .foregroundStyle(Look.dim)
                }

                VStack(spacing: 0) {
                    header
                    Divider()
                    ForEach(rows) { (row: PullComparison.Row) in
                        PullCompareLine(
                            row: row,
                            valueWidth: Self.valueWidth,
                            differenceWidth: Self.differenceWidth
                        )
                        if row.id != rows.last?.id {
                            Divider()
                                .padding(.leading, 14)
                        }
                    }
                }
                .background(Look.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                Text("The difference is B less A. Boost, power and torque are estimates, best compared from pull to pull.")
                    .font(.footnote)
                    .foregroundStyle(Look.dim)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(Look.background.ignoresSafeArea())
        .navigationTitle("Side by side")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            Text("A")
                .frame(width: Self.valueWidth, alignment: .trailing)
            Text("B")
                .frame(width: Self.valueWidth, alignment: .trailing)
            Text("B − A")
                .frame(width: Self.differenceWidth, alignment: .trailing)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(Look.dim)
        .padding(.horizontal, 14)
        .frame(minHeight: 36)
    }
}

/// A pull named at the top of the comparison.
private struct PullCompareName: View {
    let letter: String
    let pull: FoundPull

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(letter)
                .font(.caption.weight(.bold))
                .foregroundStyle(Look.accent)
            Text(pull.recordingName)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
            Text(pull.started)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(Look.dim)
            Text("Pull \(pull.number), " + PullFormat.startText(pull.report))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(Look.dim)
            Text(PullFormat.headline(pull.report))
                .font(.caption)
                .monospacedDigit()
                .lineLimit(3)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(12)
        .background(Look.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// One line of the comparison: its title, both values and the difference.
private struct PullCompareLine: View {
    let row: PullComparison.Row
    let valueWidth: CGFloat
    let differenceWidth: CGFloat

    var body: some View {
        HStack(spacing: 8) {
            Text(row.title)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(row.a)
                .frame(width: valueWidth, alignment: .trailing)
            Text(row.b)
                .frame(width: valueWidth, alignment: .trailing)
            Text(row.difference)
                .foregroundStyle(Look.dim)
                .frame(width: differenceWidth, alignment: .trailing)
        }
        .font(.footnote)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.title): A \(row.a), B \(row.b), difference \(row.difference)")
    }
}
