import Charts
import CoreLocation
import MapKit
import OBDCore
import SwiftUI

/// One recording: what it holds, its values drawn across the whole drive, the moments
/// marked while it was recorded, its route if a GPS track was kept beside it, and a way
/// to play it back on the gauges.
///
/// Pushed from the Log tab's list, so it has no navigation stack of its own.
struct PlaybackView: View {
    let recording: Recording

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var playback: PlaybackController

    /// The fields drawn, by name, comma separated, kept for the next recording opened.
    @AppStorage("playbackChartFields") private var chosenText = "rpm"

    @State private var loaded: Loaded?
    @State private var isAskingToDisconnect = false
    @State private var playFailure: String?

    /// The most fields drawn at once.
    private static let chartLimit = 3

    var body: some View {
        List {
            summarySection
            DriveSummaryCard(recording: recording)
            playSection
            if let loaded = loaded {
                if let failure = loaded.failure {
                    Section {
                        Label(failure, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(DashColor.danger)
                    }
                } else {
                    Section {
                        NavigationLink {
                            PullsView(recording: recording)
                        } label: {
                            Label("Pulls", systemImage: "flag.checkered")
                                .frame(minHeight: 44)
                        }
                        NavigationLink {
                            TrimMapView(recording: recording)
                        } label: {
                            Label("Fuel trims", systemImage: "square.grid.3x3")
                                .frame(minHeight: 44)
                        }
                    } header: {
                        Text("In this recording")
                    }
                    chartSection(loaded)
                    if !loaded.marks.isEmpty {
                        marksSection(loaded)
                    }
                    if !loaded.track.isEmpty {
                        Section {
                            RouteMap(track: loaded.track, position: isThisPlaying ? playback.position : nil)
                                .frame(height: 260)
                                .listRowInsets(EdgeInsets())
                        } header: {
                            Text("Route")
                        }
                    }
                }
            } else {
                Section {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .navigationTitle(recording.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(items: recording.files) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
        }
        .confirmationDialog(
            "Disconnect to play \(recording.name)?",
            isPresented: $isAskingToDisconnect,
            titleVisibility: .visible
        ) {
            Button("Disconnect and play") {
                model.disconnect()
                startPlaying()
            }
        } message: {
            Text(disconnectMessage)
        }
        .task(id: recording.id) {
            loaded = await Loaded.make(recording: recording, rules: model.rules)
        }
    }

    // MARK: Sections

    private var summarySection: some View {
        Section {
            if let meta = recording.meta {
                // started is "2026-12-05T13:40:02.512000-07:00".
                LabeledContent("Started", value: String(meta.started.prefix(10)) + " " + String(meta.started.dropFirst(11).prefix(5)))
                if meta.finished == nil {
                    LabeledContent("Ended", value: "Early, without finishing")
                }
                if let error = meta.error {
                    LabeledContent("Stopped by", value: error)
                }
            } else {
                LabeledContent("Sidecar", value: "No .meta.json beside it")
            }
            if let reading = loaded?.reading {
                LabeledContent("Length", value: RecordingMark.clock(reading.duration))
                LabeledContent("Rows", value: "\(reading.rows.count)")
                LabeledContent("Recorded", value: Self.contents(of: reading))
            }
            if markCount > 0 {
                LabeledContent("Marks", value: "\(markCount)")
            }
        }
    }

    private var playSection: some View {
        Section {
            Button {
                play()
            } label: {
                Label(isThisPlaying ? "Playing on the gauges" : "Play on the gauges", systemImage: "play.circle.fill")
                    .font(.headline)
                    .frame(minHeight: 44)
            }
            .disabled(loaded?.reading == nil || isThisPlaying)

            if let failure = playFailure ?? playback.problem {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(DashColor.danger)
            }
        } footer: {
            Text("Every screen shows the drive as it was recorded, at its own pace. Nothing is sent to the truck while it plays, and nothing can be recorded.")
        }
    }

    private func chartSection(_ loaded: Loaded) -> some View {
        let shown = lines(in: loaded)
        return Section {
            if shown.isEmpty {
                Text("Nothing in this recording can be decoded.")
                    .foregroundStyle(Color.secondary)
            }
            ForEach(shown) { line in
                SeriesChart(
                    line: line,
                    duration: loaded.reading?.duration ?? 0,
                    marks: loaded.marks,
                    position: isThisPlaying ? playback.position : nil,
                    seek: { (seconds: TimeInterval) in
                        playback.seek(to: seconds)
                    }
                )
            }
        } header: {
            HStack {
                Text("Values")
                Spacer(minLength: 0)
                fieldMenu(loaded)
            }
        } footer: {
            Text(isThisPlaying ? "Tap a chart to jump there." : "Shown in the gauges' units.")
        }
    }

    private func marksSection(_ loaded: Loaded) -> some View {
        Section {
            ForEach(loaded.marks) { (shown: ShownMark) in
                if isThisPlaying {
                    Button {
                        playback.seek(to: MarkDisplay.jumpTarget(for: shown.mark, duration: playback.duration))
                    } label: {
                        MarkRow(shown: shown)
                    }
                    .accessibilityHint("Plays from just before it")
                } else {
                    MarkRow(shown: shown)
                }
            }
        } header: {
            Text("Marks")
        } footer: {
            Text(isThisPlaying
                ? "Tap a mark to play from two seconds before it. On the charts, marks are the dashed purple lines."
                : "Marks can be jumped to while this recording plays. On the charts, they are the dashed purple lines.")
        }
    }

    private func fieldMenu(_ loaded: Loaded) -> some View {
        let chosen = chosenNames
        return Menu {
            ForEach(loaded.lines) { line in
                Button {
                    toggle(line.id)
                } label: {
                    if chosen.contains(line.id) {
                        Label(line.title, systemImage: "checkmark")
                    } else {
                        Text(line.title)
                    }
                }
                .disabled(!chosen.contains(line.id) && chosen.count >= Self.chartLimit)
            }
        } label: {
            Label("Fields", systemImage: "slider.horizontal.3")
                .font(.footnote)
                .frame(minHeight: 44)
        }
        .disabled(loaded.lines.isEmpty)
    }

    // MARK: Playing

    /// The marks read from the file, or the list's count until it has been read.
    private var markCount: Int {
        loaded?.marks.count ?? recording.markCount
    }

    private var isThisPlaying: Bool {
        playback.recording?.id == recording.id
    }

    private var disconnectMessage: String {
        let link = model.replaying == nil && model.isConnected ? "the live link" : "the link"
        let recordingNote = model.recording == nil ? "" : " The recording under way is stopped and kept."
        return "The gauges show this recording in place of \(link) until playback is closed." + recordingNote
    }

    private func play() {
        playFailure = nil
        if playback.mustDisconnectFirst {
            isAskingToDisconnect = true
        } else {
            startPlaying()
        }
    }

    private func startPlaying() {
        do {
            try playback.play(recording)
        } catch {
            playFailure = error.localizedDescription
        }
    }

    // MARK: Fields

    private var chosenNames: [String] {
        chosenText.split(separator: ",").map(String.init)
    }

    private func toggle(_ name: String) {
        var names = chosenNames
        if let index = names.firstIndex(of: name) {
            names.remove(at: index)
        } else if names.count < Self.chartLimit {
            names.append(name)
        }
        chosenText = names.joined(separator: ",")
    }

    /// The chosen fields this recording has, in the order chosen; engine speed or the
    /// first it has when it has none of them.
    private func lines(in loaded: Loaded) -> [ChartLine] {
        let picked = chosenNames.compactMap { name in loaded.lines.first { $0.id == name } }
        if !picked.isEmpty {
            return picked
        }
        if let rpm = loaded.lines.first(where: { $0.id == "rpm" }) {
            return [rpm]
        }
        return Array(loaded.lines.prefix(1))
    }

    /// What was recorded, named as the New recording sheet names it: "Engine basics,
    /// Transmission", or the number of blocks when no group fits.
    private static func contents(of reading: CaptureReading) -> String {
        let blocks = Set(reading.blocks)
        let groups = CaptureGroups.all.filter { group in
            Set(group.polls.map(\.key)).isSubset(of: blocks)
        }
        if groups.isEmpty {
            return "\(reading.blocks.count) blocks"
        }
        return groups.map(\.title).joined(separator: ", ")
    }
}

/// One field across a recording, ready to draw: in displayed units, thinned.
private struct ChartLine: Identifiable, Sendable {
    struct Point: Identifiable, Sendable {
        let id: Int
        let seconds: Double
        let value: Double
    }

    /// The field's name.
    let id: String
    let title: String
    let unit: String
    let points: [Point]

    /// About as many points as a phone-wide chart can show.
    static let pointLimit = 400

    init(series: FieldSeries) {
        let field = series.field
        id = field.name
        title = Presentation.title(for: field)
        unit = ImperialUnits.convert(0, unit: field.unit).unit
        let thin = series.thinned(to: Self.pointLimit).points
        var points: [Point] = []
        for (index, point) in thin.enumerated() {
            points.append(Point(id: index, seconds: point.elapsed, value: ImperialUnits.convert(point.value, unit: field.unit).value))
        }
        self.points = points
    }
}

/// A mark as the screen lists and draws it, numbered from 1 in time order.
private struct ShownMark: Identifiable, Sendable {
    let id: Int
    let mark: DriveMark
}

/// What the screen draws from a recording, read off the main thread.
private struct Loaded: Sendable {
    var reading: CaptureReading?
    var lines: [ChartLine] = []
    var marks: [ShownMark] = []
    var track: [RoutePoint] = []
    var failure: String?

    static func make(recording: Recording, rules: Rules) async -> Loaded {
        let csv = recording.csv
        let sidecar = recording.sidecar
        let trackFile = recording.track
        let marksFile = recording.marks
        let task = Task.detached(priority: .userInitiated) { () -> Loaded in
            var loaded = Loaded()
            do {
                let reading = try CaptureReading.load(csv: csv, sidecar: sidecar)
                loaded.reading = reading
                loaded.lines = reading.series(rules: rules).map { (series: FieldSeries) in ChartLine(series: series) }
            } catch {
                loaded.failure = error.localizedDescription
            }
            if let marksFile = marksFile, let marks = try? MarkReader.load(marksFile) {
                for (index, mark) in marks.enumerated() {
                    loaded.marks.append(ShownMark(id: index + 1, mark: mark))
                }
            }
            if let trackFile = trackFile, let points = try? TrackReader.load(trackFile) {
                loaded.track = points.map { (point: RecordedFix) in
                    RoutePoint(seconds: point.elapsed, latitude: point.latitude, longitude: point.longitude)
                }
            }
            return loaded
        }
        return await task.value
    }
}

/// One fix of the route, by seconds into the recording.
private struct RoutePoint: Sendable {
    let seconds: Double
    let latitude: Double
    let longitude: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// One mark in the Marks section: its number, its time into the recording, and where the
/// tap was made.
private struct MarkRow: View {
    let shown: ShownMark

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "flag.fill")
                .foregroundStyle(DashColor.mark)
                .accessibilityHidden(true)
            Text("Mark \(shown.id)")
                .foregroundStyle(Color.primary)
            Spacer(minLength: 0)
            Text(RecordingMark.clock(shown.mark.elapsed))
                .monospacedDigit()
                .foregroundStyle(Color.primary)
            Text(MarkDisplay.source(shown.mark.source))
                .font(.footnote)
                .foregroundStyle(Color.secondary)
                .frame(width: 48, alignment: .trailing)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

/// One field drawn across the whole recording, with a dashed line at each mark and a
/// solid one where playback is.
private struct SeriesChart: View {
    let line: ChartLine
    let duration: TimeInterval
    let marks: [ShownMark]
    /// Seconds in, while this recording is playing.
    let position: TimeInterval?
    let seek: (TimeInterval) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(line.title)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                Text(line.unit)
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
            chart
                .frame(height: 140)
        }
        .padding(.vertical, 4)
    }

    private var chart: some View {
        Chart {
            ForEach(line.points) { (point: ChartLine.Point) in
                LineMark(
                    x: .value("Time", point.seconds),
                    y: .value("Value", point.value)
                )
            }
            ForEach(marks) { (shown: ShownMark) in
                RuleMark(x: .value("Mark", shown.mark.elapsed))
                    .foregroundStyle(DashColor.mark)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
            }
            if let position = position {
                RuleMark(x: .value("Playing", position))
                    .foregroundStyle(Color.orange)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
        }
        .chartXScale(domain: 0...max(duration, 1))
        .chartXAxis {
            AxisMarks { (value: AxisValue) in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    Text(RecordingMark.clock(value.as(Double.self) ?? 0))
                }
            }
        }
        .chartOverlay { (proxy: ChartProxy) in
            GeometryReader { (geometry: GeometryProxy) in
                Rectangle()
                    .fill(Color.clear)
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture()
                            .onEnded { (tap: SpatialTapGesture.Value) in
                                jump(to: tap.location, proxy: proxy, geometry: geometry)
                            }
                    )
            }
        }
        .accessibilityLabel("\(line.title) across the recording")
    }

    /// Seeks to the time under a tap, while this recording is playing.
    private func jump(to location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) {
        guard position != nil, let plot = proxy.plotFrame else { return }
        let x = location.x - geometry[plot].origin.x
        if let seconds = proxy.value(atX: x, as: Double.self) {
            seek(min(max(seconds, 0), duration))
        }
    }
}

/// The route on a map, with the truck's place while it plays.
private struct RouteMap: View {
    let track: [RoutePoint]
    /// Seconds in, while this recording is playing.
    let position: TimeInterval?

    var body: some View {
        let coordinates = track.map(\.coordinate)
        Map(initialPosition: .automatic) {
            MapPolyline(coordinates: coordinates)
                .stroke(Color.blue, lineWidth: 4)
            if let here = here {
                Marker("Now", systemImage: "car.fill", coordinate: here)
            }
        }
    }

    /// The last fix at or before the playback position.
    private var here: CLLocationCoordinate2D? {
        guard let position = position else { return nil }
        let passed = track.last { $0.seconds <= position } ?? track.first
        return passed?.coordinate
    }
}
