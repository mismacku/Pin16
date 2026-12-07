import Combine
import Foundation
import OBDCore

/// The trip computer, power estimates and acceleration timers.
///
/// It works everything out from values already read for the screens: it sends nothing.
/// `attach` adds its six values to the model, which runs `take` on every reply from the
/// truck (about fourteen a second). The figures are kept here and handed to the Dash's
/// Trip, Timers and Power pages a few times a second, as `LogStore` does, so a reply does
/// not redraw them.
///
/// The Trip and the timers' records are kept between launches. A recording played back
/// is worked through like a drive, and shown, but never added to the Trip or the bests.
@MainActor
final class DriveComputer: ObservableObject {

    /// The latest worked-out values.
    struct Instant: Equatable {
        var gallonsPerHour: Double?
        var mpg: Double?
        var engineHorsepower: Double?
        var torque: Double?
        var wheelHorsepower: Double?
    }

    /// The values it adds to the model, for the Data tab and the owner's pages.
    static let fields: [Field] = [
        FuelEconomy.instantField,
        FuelEconomy.rateField,
        TripComputer.averageField,
        PowerEstimate.engineField,
        PowerEstimate.torqueField,
        PowerEstimate.wheelField,
    ]

    @Published private(set) var instant = Instant()
    /// "This drive": from the start of the connection.
    @Published private(set) var drive: TripComputer
    /// "Trip": until the owner resets it.
    @Published private(set) var trip: TripComputer
    @Published private(set) var peaks = PowerPeaks()
    @Published private(set) var sprintPhase: SprintTimer.Phase = .waitingForStop
    /// What the run under way has reached so far.
    @Published private(set) var sprintCurrent: SprintResult?
    @Published private(set) var sprints: SprintRecords
    /// The values come from a recording being played back.
    @Published private(set) var isReplay = false

    // What `take` works on; copied to the published values by `refresh`.
    private var liveInstant = Instant()
    private var liveDrive: TripComputer
    private var liveTrip: TripComputer
    private var livePeaks = PowerPeaks()
    private var liveSprints: SprintRecords
    private var liveReplay = false
    /// The records as kept, without any run from a replay.
    private var keptSprints: SprintRecords
    private var timer = SprintTimer()
    private var fit = AccelerationFit()

    private var wasConnected = false
    private var isAttached = false
    private var subscriptions = Set<AnyCancellable>()
    private var refreshScheduled = false
    private var tripSaved = Date()

    private let defaults: UserDefaults
    /// The read values everything here is worked out from.
    private static let sources: Set<String> = ["maf", "rpm", "speed", "throttle", "lambda_b1", "lambda_b2"]
    private static let tripKey = "driveTrip"
    private static let sprintsKey = "driveSprints"
    private static let refreshNanoseconds: UInt64 = 250_000_000
    /// How often the Trip is saved while it runs, in seconds.
    private static let saveInterval: TimeInterval = 5
    /// Engine speed at or above which the engine counts as running, for idle time.
    private static let runningRPM = 400.0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let now = Date()
        let savedTrip = defaults.data(forKey: Self.tripKey)
            .flatMap { try? JSONDecoder().decode(TripComputer.self, from: $0) }
        let savedSprints = defaults.data(forKey: Self.sprintsKey)
            .flatMap { try? JSONDecoder().decode(SprintRecords.self, from: $0) }
        let trip = savedTrip ?? TripComputer(started: now)
        let sprints = savedSprints ?? SprintRecords()
        self.trip = trip
        liveTrip = trip
        drive = TripComputer(started: now)
        liveDrive = TripComputer(started: now)
        self.sprints = sprints
        liveSprints = sprints
        keptSprints = sprints
    }

    /// Adds the worked-out values to the model and follows its link. Call once.
    func attach(to model: AppModel, settings: AppSettings) {
        guard !isAttached else { return }
        isAttached = true

        model.addDerived(fields: Self.fields, from: Self.sources) { [weak self, weak model, weak settings] values, now in
            guard let self = self else { return }
            self.take(
                &values,
                at: now,
                replaying: model?.replaying != nil,
                weightPounds: settings?.vehicleWeightPounds ?? 4700,
                fuelCorrection: settings?.fuelCorrection ?? 1
            )
        }

        // The publisher sends the new state before the model holds it, so it is read
        // from what is sent.
        model.$link
            .sink { [weak self] (link: AppModel.LinkState) in
                self?.linkChanged(connected: DriveComputer.isConnected(link))
            }
            .store(in: &subscriptions)
    }

    // MARK: The owner's resets

    /// Starts the Trip again from now.
    func resetTrip() {
        liveTrip = TripComputer(started: Date())
        trip = liveTrip
        saveTrip()
    }

    func resetPeaks() {
        livePeaks = PowerPeaks()
        peaks = livePeaks
    }

    /// Clears the best times; the last run stays.
    func resetBests() {
        keptSprints.resetBests()
        liveSprints.resetBests()
        sprints = liveSprints
        saveSprints()
    }

    /// Saves the Trip now, for when the app goes out of sight.
    func save() {
        saveTrip()
    }

    // MARK: Every reply

    /// Works out this reply's values and adds them to `values`, and moves the trips,
    /// peaks and timers on. A value that cannot be worked out is removed, so a stale one
    /// is never shown.
    private func take(_ values: inout [String: Double], at now: Date, replaying: Bool,
                      weightPounds: Double, fuelCorrection: Double) {
        liveReplay = replaying
        let speed = values["speed"]
        let rpm = values["rpm"] ?? 0
        let engineRunning = rpm >= Self.runningRPM
        let lambda = FuelEconomy.lambda(from: values)

        let grams = FuelEconomy.gramsPerSecond(from: values, correction: fuelCorrection)
        let gallonsPerHour = grams.map { FuelEconomy.gallonsPerHour(gramsPerSecond: $0) }
        var mpg: Double?
        if let speed = speed, let gallonsPerHour = gallonsPerHour {
            mpg = FuelEconomy.instantMPG(speedKmh: speed, gallonsPerHour: gallonsPerHour)
        }

        var engine: Double?
        if engineRunning, let grams = grams {
            engine = PowerEstimate.engineHorsepower(fuelGramsPerSecond: grams, lambda: lambda)
        }
        let torque = engine.flatMap { PowerEstimate.torque(horsepower: $0, rpm: rpm) }

        var wheel: Double?
        if let speed = speed {
            fit.add(speedKmh: speed, at: now)
            let density = PowerEstimate.airDensity(barometer: values["baro"], intakeTemperature: values["iat"])
            let mass = weightPounds * PowerEstimate.kilogramsPerPound
            wheel = fit.wheelHorsepower(mass: mass, airDensity: density)

            let sample = TripComputer.Sample(
                time: now, speedKmh: speed, gallonsPerHour: gallonsPerHour, engineRunning: engineRunning
            )
            liveDrive.add(sample)
            if !replaying {
                liveTrip.add(sample)
            }

            if let run = timer.add(speedKmh: speed, at: now) {
                if replaying {
                    liveSprints.show(run)
                } else {
                    keptSprints.add(run)
                    liveSprints.add(run)
                    saveSprints()
                }
            }
        }
        livePeaks.note(engineHorsepower: engine, torque: torque, wheelHorsepower: wheel)

        liveInstant = Instant(
            gallonsPerHour: gallonsPerHour,
            mpg: mpg,
            engineHorsepower: engine,
            torque: torque,
            wheelHorsepower: wheel
        )
        values[FuelEconomy.instantField.name] = mpg
        values[FuelEconomy.rateField.name] = gallonsPerHour
        values[TripComputer.averageField.name] = liveTrip.averageMPG
        values[PowerEstimate.engineField.name] = engine
        values[PowerEstimate.torqueField.name] = torque
        values[PowerEstimate.wheelField.name] = wheel

        scheduleRefresh()
    }

    // MARK: The link

    private static func isConnected(_ link: AppModel.LinkState) -> Bool {
        switch link {
        case .connected:
            return true
        case .disconnected, .connecting, .failed:
            return false
        }
    }

    /// A new connection starts "This drive" and the timers afresh; the end of one saves
    /// the Trip and clears the instant values.
    private func linkChanged(connected: Bool) {
        guard connected != wasConnected else { return }
        wasConnected = connected
        if connected {
            liveDrive = TripComputer(started: Date())
            liveSprints = keptSprints
            timer.reset()
            fit.reset()
        } else {
            liveInstant = Instant()
            liveReplay = false
            timer.reset()
            saveTrip()
        }
        refresh()
    }

    // MARK: Publishing and saving

    private func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.refreshNanoseconds)
            guard let self = self else { return }
            self.refreshScheduled = false
            self.refresh()
        }
    }

    /// Hands the latest figures to the screens, each only if it changed, and saves the
    /// Trip every few seconds while it runs.
    private func refresh() {
        if instant != liveInstant { instant = liveInstant }
        if drive != liveDrive { drive = liveDrive }
        if trip != liveTrip { trip = liveTrip }
        if peaks != livePeaks { peaks = livePeaks }
        if sprintPhase != timer.phase { sprintPhase = timer.phase }
        if sprintCurrent != timer.current { sprintCurrent = timer.current }
        if sprints != liveSprints { sprints = liveSprints }
        if isReplay != liveReplay { isReplay = liveReplay }

        if Date().timeIntervalSince(tripSaved) >= Self.saveInterval {
            saveTrip()
        }
    }

    private func saveTrip() {
        tripSaved = Date()
        if let data = try? JSONEncoder().encode(liveTrip) {
            defaults.set(data, forKey: Self.tripKey)
        }
    }

    private func saveSprints() {
        if let data = try? JSONEncoder().encode(keptSprints) {
            defaults.set(data, forKey: Self.sprintsKey)
        }
    }
}
