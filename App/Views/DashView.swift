import OBDCore
import SwiftUI
import UIKit

/// The driving screen: the six values watched most, large enough to read at a glance.
///
/// Upright it stacks them: engine speed, gear and lock-up, load, throttle, boost.
/// Turned sideways on a phone (a dash mount) it lays the same values out in three columns
/// and hides the tab bar. Everything else the app decodes is on the Data tab.
///
/// While a recording is under way both layouts add a large Mark button (`MarkButton`).
struct DashView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var isSideways: Bool { verticalSizeClass == .compact }

    var body: some View {
        Group {
            if isSideways {
                sideways
            } else {
                upright
            }
        }
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .toolbar(isSideways ? .hidden : .visible, for: .tabBar)
    }

    // MARK: Layouts

    private var upright: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if model.isConnected {
                    DashStatusRow()
                } else {
                    LinkCard()
                }

                TachBlock(rpm: model.values["rpm"], text: shown("rpm").value, numberSize: 80, barHeight: 16)

                HStack(spacing: 12) {
                    GearTile(gear: shown("gear_commanded").value, range: range)
                    LockupTile(isOn: lockup)
                }
                .fixedSize(horizontal: false, vertical: true)

                levels(spacing: 14, legend: true)

                HStack(spacing: 0) {
                    StripCell(title: "Coolant", text: reading("coolant"), level: level("coolant"))
                    Divider()
                    StripCell(title: "Trans fluid", text: reading("atf_temp"), level: level("atf_temp"))
                    Divider()
                    StripCell(title: "Intake air", text: reading("iat"), level: level("iat"))
                }
                .frame(height: 56)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Pinned below the gauges, at the thumb's end of the screen and far from
            // Disconnect: the gauges keep their places and scroll clear of it.
            if model.recording != nil {
                MarkButton(size: .dash)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .background(Color(uiColor: .systemBackground))
            }
        }
    }

    private var sideways: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 26) {
                VStack(alignment: .leading, spacing: 8) {
                    GearBlock(gear: shown("gear_commanded").value, range: range, numberSize: 130)
                    LockupPill(isOn: lockup)
                }
                .frame(width: 170)

                TachBlock(rpm: model.values["rpm"], text: shown("rpm").value, numberSize: 96, barHeight: 20)
                    .frame(maxWidth: .infinity)

                // While recording, Mark sits under the levels in their column: the gear
                // and engine speed stay where they are, and the levels rise a little.
                VStack(spacing: 12) {
                    levels(spacing: 16, legend: false)
                        .frame(maxHeight: .infinity)
                    if model.recording != nil {
                        MarkButton(size: .dash)
                    }
                }
                .frame(width: 210)
            }
            .frame(maxHeight: .infinity)

            HStack(spacing: 18) {
                if model.isConnected {
                    DashStatusLabel()
                    if let recording = model.recording {
                        RecordingMark(started: recording.started)
                    }
                } else {
                    DashConnectButtons()
                }
                Spacer(minLength: 0)
                StripItem(title: "Speed", text: reading("speed"))
                StripItem(title: "Coolant", text: reading("coolant"), level: level("coolant"))
                StripItem(title: "Trans fluid", text: reading("atf_temp"), level: level("atf_temp"))
                StripItem(title: "Intake air", text: reading("iat"), level: level("iat"))
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    /// Load, throttle and boost. `legend` names the two ends of the boost bar, where
    /// there is room for a line under it.
    private func levels(spacing: CGFloat, legend: Bool) -> some View {
        VStack(spacing: spacing) {
            LevelRow(title: "Load", text: shown("load").value, unit: "%", bar: .level(percent("load")))
            LevelRow(title: "Throttle", text: shown("throttle").value, unit: "%", bar: .level(percent("throttle")))
            LevelRow(
                title: "Boost",
                tag: "est.",
                text: boostText,
                unit: "psi",
                bar: .centered(boostFraction),
                tint: isInBoost ? DashColor.boost : nil,
                ends: legend ? (leading: "vacuum", trailing: "boost") : nil
            )
        }
    }

    // MARK: Values

    /// The boost bar's reach either side of zero, in psi.
    private static let boostFullScale = 15.0

    /// A field as the Data tab shows it, or `noValue` while it has none.
    private func shown(_ name: String) -> (value: String, unit: String) {
        guard let value = model.values[name],
              let field = model.fields.first(where: { $0.name == name }) else {
            return (noValue, "")
        }
        return Presentation.text(for: field, value: value)
    }

    /// The boost estimate in psi: below zero is vacuum, above it boost.
    private var boostPsi: Double? {
        guard let value = model.values[BoostEstimate.field.name] else { return nil }
        return ImperialUnits.convert(value, unit: BoostEstimate.field.unit).value
    }

    /// The boost estimate as a share of the bar.
    private var boostFraction: Double {
        (boostPsi ?? 0) / Self.boostFullScale
    }

    /// Above atmospheric by enough to show as more than zero.
    private var isInBoost: Bool {
        (boostPsi ?? 0) >= 0.05
    }

    /// The boost reading, with a plus sign once it is above atmospheric.
    private var boostText: String {
        let text = shown("boost").value
        return isInBoost ? "+" + text : text
    }

    /// How a field's reading stands against its limits (see `GaugeLimits`).
    private func level(_ name: String) -> GaugeLevel {
        guard let value = model.values[name],
              let field = model.fields.first(where: { $0.name == name }) else {
            return .normal
        }
        return GaugeLimits.level(for: field, value: value)
    }

    /// A field's number and unit together, e.g. "183 °F".
    private func reading(_ name: String) -> String {
        let text = shown(name)
        return text.unit.isEmpty ? text.value : text.value + " " + text.unit
    }

    /// A percentage field as a fraction of full scale, or 0 while it has no value.
    private func percent(_ name: String) -> Double {
        (model.values[name] ?? 0) / 100
    }

    private var range: String {
        model.values["gear_bits"] == nil ? "" : shown("gear_bits").value
    }

    private var lockup: Bool? {
        guard let value = model.values["lockup"] else { return nil }
        return value >= 0.5
    }
}

/// Shown in place of a value the app does not have yet.
private let noValue = "--"

/// A value in the normal text colour, or the placeholder dimmed.
private func valueColor(_ text: String) -> Color {
    text == noValue ? Color(uiColor: .tertiaryLabel) : Color.primary
}

// MARK: - Engine speed

/// The engine speed: a large number over a twelve-segment bar, 500 rpm to a segment.
/// The top of the bar is tinted where `GaugeLimits` puts the caution and danger zones,
/// and the number takes a zone's colour while the engine is in it.
private struct TachBlock: View {
    let rpm: Double?
    let text: String
    let numberSize: CGFloat
    let barHeight: CGFloat

    /// The right-hand end of the bar. A scale, not a red line.
    private static let fullScale = 6000.0

    private var level: GaugeLevel {
        rpm.map { GaugeLimits.level(field: "rpm", shown: $0) } ?? .normal
    }

    private func scaleColor(_ thousand: Int) -> Color {
        GaugeLimits.level(field: "rpm", shown: Double(thousand) * 1000) == .danger
            ? DashColor.danger
            : Color.secondary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("RPM")
                .font(.footnote.weight(.semibold))
                .kerning(0.6)
                .foregroundStyle(Color.secondary)

            Text(text)
                .font(.system(size: numberSize, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DashColor.text(for: level) ?? valueColor(text))
                .lineLimit(1)
                .minimumScaleFactor(0.5)

            SegmentBar(fraction: (rpm ?? 0) / Self.fullScale, fullScale: Self.fullScale)
                .frame(height: barHeight)

            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { thousand in
                    Text(String(thousand))
                        .foregroundStyle(scaleColor(thousand))
                    if thousand < 6 {
                        Spacer(minLength: 0)
                    }
                }
            }
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(Color.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Engine speed")
        .accessibilityValue(text + " rpm")
    }
}

private struct SegmentBar: View {
    let fraction: Double
    /// The engine speed at the bar's right-hand end, which places the zones.
    let fullScale: Double

    private static let segments = 12

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<Self.segments, id: \.self) { index in
                Segment(lit: Self.lit(index, of: fraction), zone: zone(index))
            }
        }
    }

    /// The zone a segment lies in, judged by the engine speed at its left edge.
    private func zone(_ index: Int) -> GaugeLevel {
        GaugeLimits.level(field: "rpm", shown: fullScale * Double(index) / Double(Self.segments))
    }

    /// How much of one segment is lit, 0 to 1.
    private static func lit(_ index: Int, of fraction: Double) -> Double {
        let total = min(max(fraction, 0), 1) * Double(segments)
        return min(max(total - Double(index), 0), 1)
    }
}

private struct Segment: View {
    let lit: Double
    let zone: GaugeLevel

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                DashColor.unlit(zone)
                DashColor.lit(zone)
                    .frame(width: proxy.size.width * CGFloat(lit))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

// MARK: - Gear and lock-up

/// The commanded gear with the lever's range beside its label.
private struct GearBlock: View {
    let gear: String
    let range: String
    let numberSize: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("GEAR")
                    .font(.caption.weight(.semibold))
                    .kerning(0.6)
                Spacer(minLength: 0)
                if !range.isEmpty {
                    Text("Range " + range)
                        .font(.caption)
                }
            }
            .foregroundStyle(Color.secondary)

            Text(gear)
                .font(.system(size: numberSize, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(valueColor(gear))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Gear")
        .accessibilityValue(range.isEmpty ? gear : gear + ", range " + range)
    }
}

/// The height of the upright Dash's gear and lock-up tiles: one short row between them.
private let compactTileHeight: CGFloat = 64

/// The upright Dash's gear tile: the title and the lever's range at the left, the
/// commanded gear at the right.
private struct GearTile: View {
    let gear: String
    let range: String

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("GEAR")
                    .font(.caption.weight(.semibold))
                    .kerning(0.6)
                if !range.isEmpty {
                    Text("Range " + range)
                        .font(.caption)
                }
            }
            .foregroundStyle(Color.secondary)

            Spacer(minLength: 0)

            Text(gear)
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(valueColor(gear))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .frame(height: compactTileHeight)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Gear")
        .accessibilityValue(range.isEmpty ? gear : gear + ", range " + range)
    }
}

/// Lit while the torque converter clutch is asked to lock; a hollow ring while it is not.
private struct LockupLamp: View {
    let isOn: Bool
    var ring: CGFloat = 4

    var body: some View {
        if isOn {
            Circle().fill(Color.green)
        } else {
            Circle().strokeBorder(Color(uiColor: .systemGray2), lineWidth: ring)
        }
    }
}

private func lockupText(_ isOn: Bool?) -> String {
    guard let isOn = isOn else { return noValue }
    return isOn ? "On" : "Off"
}

/// The upright Dash's lock-up tile: the title at the left, the lamp and its state at the
/// right.
private struct LockupTile: View {
    let isOn: Bool?

    var body: some View {
        HStack(spacing: 8) {
            Text("LOCK-UP")
                .font(.caption.weight(.semibold))
                .kerning(0.6)
                .foregroundStyle(Color.secondary)
                .lineLimit(1)

            Spacer(minLength: 0)

            LockupLamp(isOn: isOn ?? false, ring: 3)
                .frame(width: 24, height: 24)
            Text(lockupText(isOn))
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .foregroundStyle(isOn == true ? Color.primary : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .frame(height: compactTileHeight)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Lock-up")
        .accessibilityValue(lockupText(isOn))
    }
}

private struct LockupPill: View {
    let isOn: Bool?

    var body: some View {
        HStack(spacing: 10) {
            LockupLamp(isOn: isOn ?? false)
                .frame(width: 18, height: 18)
            Text("Lock-up " + lockupText(isOn).lowercased())
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isOn == true ? Color.primary : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .overlay(Capsule().strokeBorder(Color(uiColor: .systemGray3), lineWidth: 2))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Lock-up")
        .accessibilityValue(lockupText(isOn))
    }
}

// MARK: - Bars and small readouts

/// A title, a value and a bar.
private struct LevelRow: View {

    enum Bar {
        /// 0 to 1, filling from the left.
        case level(Double)
        /// -1 to 1, growing from the middle: vacuum to the left, boost to the right.
        case centered(Double)
    }

    let title: String
    var tag: String? = nil
    let text: String
    let unit: String
    let bar: Bar
    /// A colour for the value while it means something, such as being in boost.
    var tint: Color? = nil
    /// Names for the bar's two ends, shown small beneath it.
    var ends: (leading: String, trailing: String)? = nil

    var body: some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                if let tag = tag {
                    Text(tag)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 4))
                }
                Spacer(minLength: 0)
                Text(text)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(tint ?? valueColor(text))
                    .lineLimit(1)
                Text(unit)
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
                    .frame(width: 38, alignment: .leading)
            }

            switch bar {
            case .level(let fraction):
                LevelBar(fraction: fraction)
            case .centered(let fraction):
                CenteredBar(fraction: fraction)
            }

            if let ends = ends {
                HStack {
                    Text(ends.leading)
                    Spacer(minLength: 0)
                    Text(ends.trailing)
                }
                .font(.caption2)
                .foregroundStyle(Color.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tag == nil ? title : title + ", estimated")
        .accessibilityValue(text + " " + unit)
    }
}

private struct LevelBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(uiColor: .tertiarySystemFill))
                Capsule().fill(Color.accentColor)
                    .frame(width: proxy.size.width * CGFloat(min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 10)
    }
}

/// A bar that grows from a mark in the middle: grey to the left for vacuum, the boost
/// colour to the right for boost.
private struct CenteredBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            let half = proxy.size.width / 2
            let clamped = CGFloat(min(max(fraction, -1), 1))
            let length = abs(clamped) * half

            ZStack(alignment: .leading) {
                Color(uiColor: .tertiarySystemFill)
                Rectangle()
                    .fill(clamped >= 0 ? DashColor.boost : Color(uiColor: .systemGray))
                    .frame(width: length)
                    .offset(x: clamped >= 0 ? half : half - length)
                Rectangle()
                    .fill(Color.primary)
                    .frame(width: 2)
                    .offset(x: half - 1)
            }
        }
        .frame(height: 10)
        .clipShape(Capsule())
    }
}

/// A strip reading's title. While the reading is high it takes the level's colour and a
/// warning mark, so the colour is not the only sign.
private struct StripTitle: View {
    let title: String
    let level: GaugeLevel

    var body: some View {
        HStack(spacing: 3) {
            if level != .normal {
                Image(systemName: "exclamationmark.triangle.fill")
                    .accessibilityLabel(level == .danger ? "Too high" : "High")
            }
            Text(title)
        }
        .foregroundStyle(DashColor.text(for: level) ?? Color.secondary)
    }
}

/// One cell of the upright strip: a small title over its reading.
private struct StripCell: View {
    let title: String
    let text: String
    var level: GaugeLevel = .normal

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            StripTitle(title: title, level: level)
                .font(.caption2)
            Text(text)
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(DashColor.text(for: level) ?? valueColor(text))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .accessibilityElement(children: .combine)
    }
}

/// One item of the sideways strip: a small title beside its reading.
private struct StripItem: View {
    let title: String
    let text: String
    var level: GaugeLevel = .normal

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            StripTitle(title: title, level: level)
                .font(.caption)
            Text(text)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(DashColor.text(for: level) ?? valueColor(text))
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Link state

/// The link in one line, while connected. Not connected, the Dash shows `LinkCard`.
private struct DashStatusLabel: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(model.replaying == nil ? Color.green : Color.orange)
                .frame(width: 10, height: 10)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        if let name = model.replaying {
            // A recording played back, which must never be taken for the truck.
            return "Replay: \(name)"
        }
        if case .connected(let demo) = model.link {
            return demo ? "Demo data" : "Connected"
        }
        return "Not connected"
    }
}

/// "REC 1:42" in red while a recording is under way.
struct RecordingMark: View {
    let started: Date

    var body: some View {
        TimelineView(.periodic(from: started, by: 1)) { context in
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 8, height: 8)
                Text("REC " + Self.clock(context.date.timeIntervalSince(started)))
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.red)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Recording")
    }

    /// "1:42", or "1:02:03" past an hour.
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(Int(seconds), 0)
        let minutes = String(format: "%d:%02d", (total / 60) % 60, total % 60)
        return total >= 3600 ? "\(total / 3600):" + String(format: "%02d:%02d", (total / 60) % 60, total % 60) : minutes
    }
}

private struct DashStatusRow: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            DashStatusLabel()
            if let recording = model.recording {
                RecordingMark(started: recording.started)
            } else if model.updatesPerSecond > 0 {
                Text(model.updatesPerSecond.formatted(.number.precision(.fractionLength(1))) + " updates/s")
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button("Disconnect") {
                model.disconnect()
            }
            .font(.subheadline.weight(.medium))
        }
        .frame(minHeight: 44)
    }
}

/// Connect and Demo for the sideways strip, where there is no room for `LinkCard`.
private struct DashConnectButtons: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            if case .connecting = model.link {
                ProgressView()
                Text("Connecting")
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
            } else {
                Button("Connect") {
                    model.connect(demo: false)
                }
                .buttonStyle(.borderedProminent)

                Button("Demo") {
                    model.connect(demo: true)
                }
                .buttonStyle(.bordered)
            }
        }
        .controlSize(.small)
    }
}
