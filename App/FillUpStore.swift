import Combine
import Foundation
import OBDCore

/// The fill-ups the owner has entered, kept between launches, and what the app saw of
/// each tank.
///
/// Between fill-ups it keeps a running tally of the miles the app saw and the fuel it
/// estimated over them, from the drive computer's figures for the current drive. Only
/// the truck's miles count: nothing is added while the link is the demo adapter or a
/// recording being played back. A new fill-up takes the tally with it, and, while
/// `setsCorrection` is on, sets the fuel correction in Settings from the log.
///
/// The log, the tally and the switch are kept in one JSON file in Application Support.
@MainActor
final class FillUpStore: ObservableObject {

    /// What is kept between launches.
    private struct Saved: Codable {
        var log: FillUpLog
        var tally: TankTally
        var setsCorrection: Bool
    }

    @Published private(set) var log: FillUpLog {
        didSet { refreshFigures() }
    }
    /// Since the last fill-up.
    @Published private(set) var tally: TankTally
    /// Fill-ups set the fuel correction in Settings by themselves.
    @Published var setsCorrection: Bool {
        didSet {
            guard setsCorrection != oldValue else { return }
            if setsCorrection {
                applyCorrection()
            }
            save()
        }
    }
    /// Every tank, oldest first.
    @Published private(set) var tanks: [Tank] = []
    /// The correction the log suggests, if it suggests one.
    @Published private(set) var suggestion: FillUpCorrection?
    /// The fuel correction the app is using.
    @Published private(set) var correctionInUse: Double = 1

    /// Made-up fill-ups for screenshots: shown, never saved, never sent to Settings.
    let isSample: Bool

    private weak var settings: AppSettings?
    private var isAttached = false
    private var subscriptions = Set<AnyCancellable>()
    private var link: AppModel.LinkState = .disconnected
    private var replaying: String?
    private var lastSave = Date.distantPast

    private let file: URL
    /// How often the tally is saved while a drive adds to it, in seconds.
    private static let saveInterval: TimeInterval = 20

    init() {
        file = Self.defaultFile()
        isSample = LaunchOptions().sampleFillUps
        if isSample {
            let log = FillUpLog.sample()
            self.log = log
            // A tank part used since the last fill-up, at the sample's own mpg.
            tally = TankTally(milesSeen: 84, rawGallons: 84 / 16.4, shownGallons: 84 / 16.4 * 1.06)
            setsCorrection = true
            correctionInUse = log.correction?.factor ?? 1
        } else {
            let saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
            log = saved?.log ?? FillUpLog()
            tally = saved?.tally ?? TankTally()
            setsCorrection = saved?.setsCorrection ?? true
        }
        refreshFigures()
    }

    /// Follows the drive computer's distance and fuel from here on, and sets the
    /// settings' fuel correction as fill-ups are entered. The model says what the link
    /// is to: a demo's or a played-back recording's miles are not the truck's.
    func attach(to drive: DriveComputer, settings: AppSettings, model: AppModel) {
        guard !isAttached else { return }
        isAttached = true
        self.settings = settings
        guard !isSample else { return }

        // Each publisher sends the new value before its object holds it, so the values
        // are kept from what is sent.
        model.$link
            .sink { [weak self] (link: AppModel.LinkState) in
                self?.linkChanged(link)
            }
            .store(in: &subscriptions)
        model.$replaying
            .sink { [weak self] (name: String?) in
                self?.replaying = name
            }
            .store(in: &subscriptions)
        settings.$fuelCorrection
            .sink { [weak self] (factor: Double) in
                self?.correctionInUse = factor
            }
            .store(in: &subscriptions)
        drive.$drive
            .sink { [weak self] (figures: TripComputer) in
                self?.follow(figures)
            }
            .store(in: &subscriptions)
    }

    // MARK: The owner's entries

    /// Reads a new fill-up as typed, field by field.
    func check(gallons: String, odometer: String, price: String, date: Date) -> FillUpEntry {
        log.check(gallons: gallons, odometer: odometer, price: price, date: date)
    }

    /// Adds a fill-up with what the app saw since the one before, starts the tally
    /// again, and sets the fuel correction if that is on. False if the entry is refused.
    @discardableResult
    func add(gallons: Double, odometer: Double, isFull: Bool, pricePerGallon: Double?, date: Date) -> Bool {
        let fillUp = tally.fillUp(date: date, gallons: gallons, odometer: odometer, isFull: isFull,
                                  pricePerGallon: pricePerGallon)
        var changed = log
        guard changed.add(fillUp) else { return false }
        log = changed
        var fresh = tally
        fresh.startAgain()
        tally = fresh
        if setsCorrection {
            applyCorrection()
        }
        save()
        return true
    }

    /// Removes a fill-up. What the app saw up to it moves on to the next fill-up, or back
    /// to the tally if it was the last.
    func delete(_ id: UUID) {
        var changed = log
        let handedBack = changed.remove(id: id)
        log = changed
        if let handedBack = handedBack {
            var kept = tally
            kept.absorb(handedBack)
            tally = kept
        }
        if setsCorrection {
            applyCorrection()
        }
        save()
    }

    // MARK: Following the drive

    private func linkChanged(_ new: AppModel.LinkState) {
        let wasConnected = link != .disconnected
        link = new
        if wasConnected && new == .disconnected {
            save()
        }
    }

    /// The truck's own miles: a real adapter, and no recording playing.
    private var countsAsTruck: Bool {
        link == .connected(demo: false) && replaying == nil
    }

    private func follow(_ figures: TripComputer) {
        var next = tally
        if countsAsTruck {
            next.add(driveMiles: figures.miles, driveGallons: figures.gallons,
                     correction: settings?.fuelCorrection ?? 1)
        } else {
            next.pass(driveMiles: figures.miles, driveGallons: figures.gallons)
        }
        // The baseline inside the tally moves on every call, so it is always kept.
        let grew = next.milesSeen != tally.milesSeen || next.shownGallons != tally.shownGallons
        tally = next
        if grew, Date().timeIntervalSince(lastSave) >= Self.saveInterval {
            save()
        }
    }

    // MARK: The correction

    /// Sets the fuel correction to the one the log suggests, if it suggests one.
    private func applyCorrection() {
        guard let factor = log.correction?.factor else { return }
        if isSample {
            correctionInUse = factor
            return
        }
        if let settings = settings, abs(settings.fuelCorrection - factor) > 0.0005 {
            settings.fuelCorrection = factor
        }
    }

    private func refreshFigures() {
        tanks = log.tanks
        suggestion = log.correction
    }

    // MARK: Saving

    private func save() {
        guard !isSample else { return }
        lastSave = Date()
        let saved = Saved(log: log, tally: tally, setsCorrection: setsCorrection)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? data.write(to: file, options: .atomic)
    }

    private static func defaultFile() -> URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return folder.appendingPathComponent("FillUps.json")
    }
}
