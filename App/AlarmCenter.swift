import AudioToolbox
import AVFoundation
import Combine
import Foundation
import OBDCore
import UIKit

/// Watches the live values against their limits and tells the driver when one goes high.
///
/// The decisions are `AlarmWatch`'s; this feeds it, puts the latest alarm up for the
/// banner for a few seconds, and makes it known the ways the settings ask for: a sound,
/// a voice, a buzz. While a recording is being played back the banner still shows, but
/// the phone stays quiet, since nothing is happening to the truck.
@MainActor
final class AlarmCenter: ObservableObject {

    /// What the banner shows.
    struct Alarm: Equatable, Identifiable {
        let id: Int
        /// The reading and its value, e.g. "Transmission fluid 255 °F".
        let title: String
        let level: GaugeLevel
    }

    /// The alarm on show, or nil. Each clears itself after `shownSeconds`.
    @Published private(set) var current: Alarm?

    private weak var model: AppModel?
    private weak var settings: AppSettings?
    private var watch = AlarmWatch()
    private var subscriptions: Set<AnyCancellable> = []
    private var clearTask: Task<Void, Never>?
    private var count = 0
    private let speech = AVSpeechSynthesizer()

    /// How long a banner stays up, in seconds.
    private static let shownSeconds: Double = 5
    /// The system sound played: the short alert tone iOS uses for alarms.
    private static let sound = SystemSoundID(1005)

    /// Starts watching `model`'s values. Calling it again starts over.
    func attach(to model: AppModel, settings: AppSettings) {
        subscriptions.removeAll()
        self.model = model
        self.settings = settings
        watch = AlarmWatch(isConnected: model.isConnected)

        // `@Published` sends before the property changes, so each uses the value it is sent.
        model.$link
            .sink { [weak self] (link: AppModel.LinkState) in
                self?.linkChanged(link)
            }
            .store(in: &subscriptions)
        model.$values
            .sink { [weak self] (values: [String: Double]) in
                self?.check(values)
            }
            .store(in: &subscriptions)
    }

    /// Takes the banner down before its time.
    func dismiss() {
        clearTask?.cancel()
        clearTask = nil
        current = nil
    }

    private func linkChanged(_ link: AppModel.LinkState) {
        if case .connected = link {
            watch.isConnected = true
        } else {
            watch.isConnected = false
            dismiss()
        }
    }

    private func check(_ values: [String: Double]) {
        guard let model = model, watch.isConnected else { return }
        let now = Date()
        let limits = GaugeLimits.byField
        var loudest: (event: AlarmEvent, field: Field, value: Double)?

        for name in GaugeLimits.fields {
            guard let limit = limits[name] else {
                watch.forget(field: name)
                continue
            }
            guard let value = values[name],
                  let field = model.fields.first(where: { $0.name == name }) else { continue }
            let shown = ImperialUnits.convert(value, unit: field.unit).value
            guard let event = watch.observe(field: name, shown: shown, limit: limit, at: now) else { continue }
            if loudest == nil || event.level > (loudest?.event.level ?? .normal) {
                loudest = (event: event, field: field, value: value)
            }
        }

        if let loudest = loudest {
            raise(loudest.event, field: loudest.field, value: loudest.value)
        }
    }

    private func raise(_ event: AlarmEvent, field: Field, value: Double) {
        let title = Presentation.title(for: field)
        let text = Presentation.text(for: field, value: value)

        count += 1
        current = Alarm(
            id: count,
            title: AlarmWords.banner(title: title, value: text.value, unit: text.unit),
            level: event.level
        )
        clearTask?.cancel()
        let id = count
        clearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.shownSeconds * 1_000_000_000))
            guard let self = self, !Task.isCancelled, self.current?.id == id else { return }
            self.current = nil
        }

        // A recording played back is not the truck: show it, but keep quiet.
        guard model?.replaying == nil, let settings = settings else { return }
        if settings.alarmSound {
            AudioServicesPlaySystemSound(Self.sound)
        }
        if settings.alarmVibration {
            let haptics = UINotificationFeedbackGenerator()
            haptics.notificationOccurred(event.level == .danger ? .error : .warning)
        }
        if settings.alarmVoice {
            let words = AlarmWords.spoken(title: title, level: event.level, value: text.value, unit: text.unit)
            if speech.isSpeaking {
                speech.stopSpeaking(at: .immediate)
            }
            speech.speak(AVSpeechUtterance(string: words))
        }
    }
}
