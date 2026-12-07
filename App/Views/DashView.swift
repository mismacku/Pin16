import OBDCore
import SwiftUI
import UIKit

/// The driving screen: engine speed on an arc, and under it a grid of nine cells, three
/// to a row. What the truck is doing (speed, gear, lock-up), what the engine is doing
/// (boost, load, throttle), and the three temperatures with how near each is to its
/// limits.
///
/// Turned sideways on a phone (a dash mount) the arc sits beside the grid and the tab bar
/// is hidden. Everything else the app decodes is on the Data tab.
///
/// While a recording is under way both layouts add a Mark button (`MarkButton`).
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
        .background(Look.background.ignoresSafeArea())
        .toolbar(isSideways ? .hidden : .visible, for: .tabBar)
    }

    // MARK: Layouts

    private var upright: some View {
        ScrollView {
            VStack(spacing: 12) {
                if model.isConnected {
                    DashHeader()
                } else {
                    LinkCard()
                }

                TachArc(rpm: model.values["rpm"], text: shown("rpm").value, diameter: 236)

                grid(compact: false)
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Pinned below the gauges, at the thumb's end of the screen: the gauges keep
            // their places and scroll clear of it.
            if model.recording != nil {
                MarkButton(size: .dash)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .background(Look.background)
            }
        }
    }

    private var sideways: some View {
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 20) {
                TachArc(rpm: model.values["rpm"], text: shown("rpm").value, diameter: 228)
                grid(compact: true)
            }
            .frame(maxHeight: .infinity)

            HStack(spacing: 14) {
                if model.isConnected {
                    DashStatusLabel()
                    if let recording = model.recording {
                        RecordingPill(started: recording.started)
                    }
                } else {
                    DashConnectButtons()
                }
                Spacer(minLength: 0)
                if model.isConnected {
                    DashMoreMenu()
                }
                // Under the right thumb, where it can be found without looking.
                if model.recording != nil {
                    MarkButton(size: .row)
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, model.recording != nil ? 4 : 0)
            .frame(height: 52)
            .background(Look.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// A cell's height: its title, its figure, and the bar under the figure if it has
    /// one, with the cell's own padding. Worked out, not guessed, so that a figure is
    /// never squeezed to fit.
    private static func cellHeight(figure: CGFloat, bar: CGFloat) -> CGFloat {
        let title: CGFloat = 14
        let line = (figure * 1.22).rounded(.up)
        return title + 8 + line + (bar > 0 ? 4 + bar : 0) + 22
    }

    /// The nine cells. `compact` is the sideways form: a little smaller, to fit the
    /// height of a phone on its side.
    private func grid(compact: Bool) -> some View {
        let big: CGFloat = compact ? 32 : 38
        let figure: CGFloat = compact ? 24 : 22
        let tall = Self.cellHeight(figure: big, bar: 0)
        let short = Self.cellHeight(figure: figure, bar: FillBar.height)
        let ranged = Self.cellHeight(figure: figure, bar: RangeBar.height)
        return VStack(spacing: compact ? 8 : 12) {
            HStack(spacing: 10) {
                DashCell(title: "Speed", height: tall) {
                    CellFigure(text: shown("speed").value, unit: shown("speed").unit, size: big, weight: .bold)
                }
                DashCell(title: "Gear", trailing: range.isEmpty ? "" : "Range " + range, height: tall) {
                    CellFigure(text: shown("gear_commanded").value, unit: driveMode, size: big, weight: .bold)
                }
                DashCell(title: "Lock-up", height: tall) {
                    LockupState(isOn: lockup, size: compact ? 22 : 26)
                }
            }
            HStack(spacing: 10) {
                DashCell(title: "Boost est.", height: short) {
                    CellFigure(text: boostText, unit: "psi", size: figure, tint: isInBoost ? DashColor.boost : nil)
                    ZeroBar(fraction: boostFraction)
                }
                DashCell(title: "Load", height: short) {
                    CellFigure(text: shown("load").value, unit: "%", size: figure)
                    FillBar(fraction: percent("load"))
                }
                DashCell(title: "Throttle", height: short) {
                    CellFigure(text: shown("throttle").value, unit: "%", size: figure)
                    FillBar(fraction: percent("throttle"))
                }
            }
            HStack(spacing: 10) {
                temperature("Coolant", "coolant", height: ranged, figure: figure)
                temperature("Trans", "atf_temp", height: ranged, figure: figure)
                temperature("Intake", "iat", height: ranged, figure: figure)
            }
        }
    }

    /// A temperature's cell: the reading, in its limit's colour once it is past one, over
    /// a bar that shows how far it is from the caution and danger zones.
    private func temperature(_ title: String, _ name: String, height: CGFloat, figure: CGFloat) -> some View {
        let state = level(name)
        return DashCell(title: title, level: state, height: height) {
            CellFigure(text: shown(name).value, unit: shown(name).unit, size: figure, tint: DashColor.text(for: state))
            RangeBar(hasZones: GaugeLimits.byField[name] != nil, position: rangePosition(name))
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

    /// The boost estimate as a share of the bar's reach, -1 to 1.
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

    /// Where a reading sits on its range bar (see `RangeScale`), or nil while it has no
    /// value or no limits to be measured against.
    private func rangePosition(_ name: String) -> Double? {
        guard let value = model.values[name],
              let field = model.fields.first(where: { $0.name == name }),
              let limit = GaugeLimits.byField[name] else {
            return nil
        }
        let shownValue = ImperialUnits.convert(value, unit: field.unit).value
        return RangeScale.position(shown: shownValue, limit: limit)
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

    /// "2WD", "4H" or "4L", written small beside the gear as a unit is. Empty until the
    /// block that carries it has been read.
    private var driveMode: String {
        DriveMode(values: model.values)?.label ?? ""
    }
}

/// Shown in place of a value the app does not have yet.
private let noValue = "--"

/// A value in the normal text colour, or the placeholder dimmed.
private func valueColor(_ text: String) -> Color {
    text == noValue ? Color(uiColor: .tertiaryLabel) : Color.primary
}

// MARK: - Engine speed

/// The engine speed on an arc that opens at the bottom, with the number in its middle.
/// The arc's upper stretches are tinted where `GaugeLimits` puts the caution and danger
/// zones, and the lit part and the number take a zone's colour while the engine is in it.
private struct TachArc: View {
    let rpm: Double?
    let text: String
    /// Across the middle of the arc's line.
    let diameter: CGFloat

    /// The arc is three quarters of a circle, from half past seven round to half past four.
    private static let sweep = 0.75
    private static let startDegrees = 135.0
    /// The break between two zones of the track, as a share of the scale.
    private static let gap = 0.006

    private var line: CGFloat { diameter >= 220 ? 14 : 12 }
    private var radius: CGFloat { diameter / 2 }

    private var level: GaugeLevel {
        rpm.map { GaugeLimits.level(field: "rpm", shown: $0) } ?? .normal
    }

    private var zones: (caution: Double, danger: Double)? {
        TachScale.zones(limit: GaugeLimits.byField["rpm"])
    }

    var body: some View {
        ZStack {
            track
            Circle()
                .trim(from: 0, to: CGFloat(Self.sweep * TachScale.fraction(rpm: rpm ?? 0)))
                .stroke(DashColor.text(for: level) ?? Look.accent, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(Angle.degrees(Self.startDegrees))
                .animation(.linear(duration: 0.1), value: rpm)
            ticks
            numerals
            middle
        }
        .frame(width: diameter, height: diameter)
        .padding(line / 2)
        // The open bottom of the arc takes no room: what is under it moves up into it.
        .frame(height: (diameter + line) * 0.9, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Engine speed")
        .accessibilityValue(text + " rpm")
    }

    /// The unlit arc, in up to three stretches, with a round end at each end of it.
    private var track: some View {
        ZStack {
            if let zones = zones {
                stretch(from: 0, to: zones.caution - Self.gap, color: Look.arcTrack)
                stretch(from: zones.caution + Self.gap, to: zones.danger - Self.gap, color: DashColor.unlit(.caution))
                stretch(from: zones.danger + Self.gap, to: 1, color: DashColor.unlit(.danger))
                end(atStart: false, color: zones.danger < 1 ? DashColor.unlit(.danger) : Look.arcTrack)
            } else {
                stretch(from: 0, to: 1, color: Look.arcTrack)
                end(atStart: false, color: Look.arcTrack)
            }
            end(atStart: true, color: Look.arcTrack)
        }
    }

    /// One stretch of the track, between two shares of the scale, with square ends.
    private func stretch(from: Double, to: Double, color: Color) -> some View {
        Circle()
            .trim(from: CGFloat(Self.sweep * max(from, 0)), to: CGFloat(Self.sweep * max(to, max(from, 0))))
            .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .butt))
            .rotationEffect(Angle.degrees(Self.startDegrees))
    }

    /// The round end of the track: a dot the width of the line over the arc's last point.
    private func end(atStart: Bool, color: Color) -> some View {
        // Both ends are 45 degrees below the horizontal, either side of the middle.
        let reach = radius * 0.7071
        return Circle()
            .fill(color)
            .frame(width: line, height: line)
            .offset(x: atStart ? -reach : reach, y: reach)
    }

    /// A tick every thousand rpm, just inside the arc.
    private var ticks: some View {
        ForEach(0..<7, id: \.self) { (thousand: Int) in
            Capsule()
                .fill(Look.tick)
                .frame(width: 2, height: 7)
                .offset(y: -(radius - line / 2 - 9))
                .rotationEffect(Angle.degrees(Self.startDegrees + 90 + 45 * Double(thousand)))
        }
    }

    /// 0, 2, 4 and 6 inside the ticks, the last in the danger colour where the zone is.
    private var numerals: some View {
        ForEach([0, 2, 4, 6], id: \.self) { (thousand: Int) in
            Text(String(thousand))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(numeralColor(thousand))
                .offset(numeralOffset(thousand))
        }
    }

    private func numeralColor(_ thousand: Int) -> Color {
        GaugeLimits.level(field: "rpm", shown: Double(thousand) * 1000) == .danger ? DashColor.danger : Look.dim
    }

    private func numeralOffset(_ thousand: Int) -> CGSize {
        let degrees = Self.startDegrees + 45 * Double(thousand)
        let radians = degrees * Double.pi / 180
        let reach = Double(radius - line / 2 - 24)
        return CGSize(width: CGFloat(reach * cos(radians)), height: CGFloat(reach * sin(radians)))
    }

    private var middle: some View {
        VStack(spacing: 0) {
            Text("RPM")
                .font(.system(size: 12, weight: .semibold))
                .kerning(0.8)
                .foregroundStyle(Look.dim)
            Text(text)
                .font(.system(size: diameter * 0.26, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DashColor.text(for: level) ?? valueColor(text))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if diameter >= 220, let limit = GaugeLimits.byField["rpm"] {
                Text("red zone from " + limit.danger.formatted(.number.precision(.fractionLength(0))))
                    .font(.system(size: 12))
                    .foregroundStyle(Look.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(width: diameter * 0.72)
    }
}

// MARK: - Cells

/// One cell of the grid: a small title over what it shows, on a card.
private struct DashCell<Content: View>: View {
    let title: String
    let trailing: String
    let level: GaugeLevel
    let height: CGFloat
    let content: () -> Content

    /// `trailing` is a few quiet words at the title's right (the gear's range); `level`
    /// puts a warning sign there instead while the reading is past a limit, so that the
    /// state does not rest on colour alone.
    init(
        title: String,
        trailing: String = "",
        level: GaugeLevel = .normal,
        height: CGFloat,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.trailing = trailing
        self.level = level
        self.height = height
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title.uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .kerning(0.7)
                    .foregroundStyle(Look.dim)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if level != .normal {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(DashColor.text(for: level) ?? Look.dim)
                } else if !trailing.isEmpty {
                    Text(trailing)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Look.dim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            Spacer(minLength: 0)
            content()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
        .background(Look.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A cell's number with its unit after it, in figures that do not jump about as they
/// change. `tint` is a colour that means something (boost, a limit passed).
private struct CellFigure: View {
    let text: String
    let unit: String
    let size: CGFloat
    var weight: Font.Weight = .semibold
    var tint: Color?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(text)
                .font(.system(size: size, weight: weight, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint ?? valueColor(text))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if !unit.isEmpty {
                Text(unit)
                    .font(.system(size: size >= 30 ? 13 : 12, weight: .medium))
                    .foregroundStyle(Look.dim)
                    .lineLimit(1)
            }
        }
    }
}

/// Lit while the torque converter clutch is asked to lock; a hollow ring while it is not.
private struct LockupLamp: View {
    let isOn: Bool

    var body: some View {
        if isOn {
            Circle().fill(Color.green)
        } else {
            Circle().strokeBorder(Look.tick, lineWidth: 3)
        }
    }
}

/// The lock-up cell's content: the lamp and "On" or "Off".
private struct LockupState: View {
    let isOn: Bool?
    let size: CGFloat

    private var text: String {
        guard let isOn = isOn else { return noValue }
        return isOn ? "On" : "Off"
    }

    var body: some View {
        HStack(spacing: 8) {
            LockupLamp(isOn: isOn ?? false)
                .frame(width: size - 4, height: size - 4)
            Text(text)
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .foregroundStyle(isOn == true ? Color.primary : Color.secondary)
                .lineLimit(1)
        }
        .frame(height: size + 12)
    }
}

// MARK: - Bars

/// A share of full scale, lit from the left.
private struct FillBar: View {
    static let height: CGFloat = 5

    let fraction: Double

    var body: some View {
        GeometryReader { (proxy: GeometryProxy) in
            ZStack(alignment: .leading) {
                Capsule().fill(Look.track)
                Capsule()
                    .fill(Look.accent)
                    .frame(width: proxy.size.width * CGFloat(min(max(fraction, 0), 1)))
            }
        }
        .frame(height: Self.height)
        .accessibilityHidden(true)
    }
}

/// Boost either side of atmospheric: vacuum grows to the left of the middle in grey,
/// boost to the right in the boost colour. `fraction` is -1 to 1.
private struct ZeroBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { (proxy: GeometryProxy) in
            let half = proxy.size.width / 2
            let reach = half * CGFloat(min(abs(fraction), 1))
            ZStack(alignment: .leading) {
                Rectangle().fill(Look.track)
                Rectangle()
                    .fill(fraction >= 0 ? DashColor.boost : Look.vacuum)
                    .frame(width: reach)
                    .offset(x: fraction >= 0 ? half : half - reach)
                Rectangle()
                    .fill(Color.primary)
                    .frame(width: 2)
                    .offset(x: half - 1)
            }
            .clipShape(Capsule())
        }
        .frame(height: FillBar.height)
        .accessibilityHidden(true)
    }
}

/// How near a reading is to its limits: a track whose last two stretches are the caution
/// and danger zones, with a marker where the reading is (see `RangeScale`). Without
/// limits it is a plain track.
private struct RangeBar: View {
    static let height: CGFloat = 11

    let hasZones: Bool
    let position: Double?

    var body: some View {
        GeometryReader { (proxy: GeometryProxy) in
            let width = proxy.size.width
            let zone = width * CGFloat(RangeScale.zoneShare)
            ZStack(alignment: .leading) {
                HStack(spacing: 2) {
                    if hasZones {
                        Rectangle().fill(Look.track).frame(width: max(width - zone * 2 - 4, 0))
                        Rectangle().fill(DashColor.unlit(.caution)).frame(width: zone)
                        Rectangle().fill(DashColor.unlit(.danger)).frame(width: zone)
                    } else {
                        Rectangle().fill(Look.track)
                    }
                }
                .frame(height: 5)
                .clipShape(Capsule())

                if let position = position {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color.primary)
                        .frame(width: 3, height: Self.height)
                        .offset(x: min(max(width * CGFloat(position) - 1.5, 0), max(width - 3, 0)))
                }
            }
            .frame(height: Self.height)
        }
        .frame(height: Self.height)
        .accessibilityHidden(true)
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

/// "REC 1:42" in red while a recording is under way. `tint` is for the words where they
/// sit on a tinted pill.
struct RecordingMark: View {
    let started: Date
    var tint = Color.red

    var body: some View {
        TimelineView(.periodic(from: started, by: 1)) { context in
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 8, height: 8)
                Text("REC " + Self.clock(context.date.timeIntervalSince(started)))
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(tint)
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

/// The top of the upright Dash while connected: what the app is connected to, how fast
/// the gauges are refreshing, the recording's clock, and the menu (`DashMoreMenu`).
private struct DashHeader: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            DashStatusLabel()
            if model.updatesPerSecond > 0 {
                Text(model.updatesPerSecond.formatted(.number.precision(.fractionLength(1))) + "/s")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Look.dim)
                    .lineLimit(1)
                    .accessibilityLabel("\(model.updatesPerSecond.formatted(.number.precision(.fractionLength(1)))) updates a second")
            }
            Spacer(minLength: 0)
            if let recording = model.recording {
                RecordingPill(started: recording.started)
            }
            DashMoreMenu()
        }
        .frame(minHeight: 44)
    }
}

/// The Dash's menu: the adapter and the voltage at the port as its heading, and
/// Disconnect, kept here so that a stray touch while driving does not find it.
private struct DashMoreMenu: View {
    @EnvironmentObject private var model: AppModel

    private var adapter: String {
        var parts: [String] = []
        if !model.adapterName.isEmpty {
            parts.append(model.adapterName)
        }
        if let voltage = model.voltage {
            parts.append(voltage.formatted(.number.precision(.fractionLength(1))) + " V at the port")
        }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        Menu {
            Section {
                Button(role: .destructive) {
                    model.disconnect()
                } label: {
                    Label("Disconnect", systemImage: "xmark.circle")
                }
            } header: {
                Text(adapter.isEmpty ? "Link" : adapter)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More")
    }
}

/// The recording's clock on a red-tinted pill.
private struct RecordingPill: View {
    let started: Date

    var body: some View {
        RecordingMark(started: started, tint: Look.recordingText)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Look.recordingFill, in: Capsule())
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
