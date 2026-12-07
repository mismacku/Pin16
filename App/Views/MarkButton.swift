import OBDCore
import SwiftUI
import UIKit

extension DashColor {
    /// Marks: the Mark button and the rules that show marks on a recording's charts.
    /// Unlike the orange of the playback position and the red of a recording under way.
    static let mark = Color.purple
}

/// Marks the moment in the recording under way, for something felt or heard that is
/// worth finding afterwards (see `AppModel.mark`). Shown only while recording.
///
/// At rest it is a quiet button, close to the cards around it, so that it does not pull
/// the eye from the gauges. Each tap is felt as a firm tap and seen as the button turning
/// green with "Marked" for a moment, so it can be pressed without looking; the count so
/// far is always on it.
struct MarkButton: View {

    enum Size {
        /// Large, for the Dash on a mount: a full-width bar at the foot of every upright
        /// page.
        case dash
        /// Smaller, in a row of other controls: the strip along the bottom of a sideways
        /// page of the Dash.
        case row
    }

    let size: Size

    @EnvironmentObject private var model: AppModel

    /// What the last tap did, shown until it fades.
    @State private var flash: Flash?
    /// Counts taps, so each one starts its own fade.
    @State private var taps = 0

    private enum Flash {
        case marked
        case failed
    }

    private static let flashNanoseconds: UInt64 = 1_200_000_000

    private var marks: Int {
        model.recording?.marks ?? 0
    }

    var body: some View {
        Button(action: tap) {
            label
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.15), value: flash)
        .task(id: taps) {
            guard taps > 0 else { return }
            try? await Task.sleep(nanoseconds: Self.flashNanoseconds)
            if !Task.isCancelled {
                flash = nil
            }
        }
        .accessibilityLabel("Mark this moment")
        .accessibilityValue(MarkDisplay.count(marks))
    }

    private var label: some View {
        HStack(spacing: size == .dash ? 10 : 6) {
            Image(systemName: symbol)
                .font(titleFont)
            Text(title)
                .font(titleFont)
                .lineLimit(1)
            Text(String(marks))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .padding(.horizontal, 7)
                .frame(minWidth: 24, minHeight: 24)
                .background(flash == nil ? Look.markBadge : Color.white.opacity(0.25), in: Capsule())
        }
        .foregroundStyle(flash == nil ? Look.markText : Color.white)
        .padding(.horizontal, size == .dash ? 20 : 12)
        .frame(maxWidth: size == .dash ? CGFloat.infinity : nil)
        .frame(height: size == .dash ? 56 : 44)
        .background(background, in: shape)
        .overlay {
            // At rest the button is close to the cards around it; the outline keeps it
            // a button.
            if flash == nil {
                shape.strokeBorder(Look.markBorder, lineWidth: 1)
            }
        }
        .contentShape(shape)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: size == .dash ? 18 : 12, style: .continuous)
    }

    private var titleFont: Font {
        switch size {
        case .dash:
            return Font.system(.title3, design: .rounded).weight(.semibold)
        case .row:
            return Font.headline
        }
    }

    private var symbol: String {
        switch flash {
        case .marked:
            return "checkmark.circle.fill"
        case .failed:
            return "exclamationmark.triangle.fill"
        case nil:
            return "flag.fill"
        }
    }

    private var title: String {
        switch flash {
        case .marked:
            return "Marked"
        case .failed:
            return "Not saved"
        case nil:
            return "Mark"
        }
    }

    private var background: Color {
        switch flash {
        case .marked:
            return Color.green
        case .failed:
            return DashColor.danger
        case nil:
            return Look.markFill
        }
    }

    private func tap() {
        if model.mark(source: .phone) {
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            flash = .marked
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            flash = .failed
        }
        taps += 1
    }
}
