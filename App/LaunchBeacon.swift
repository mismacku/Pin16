import Combine
import Foundation

/// Tells the screenshot script when the app has something to show.
///
/// With the launch argument `-beacon`, an empty file is written in the app's temporary
/// folder once the screen is ready: straight away for a launch that connects to
/// nothing, and for a `-demo` launch when the demo adapter's first values have arrived.
/// `ci/screenshots.sh` waits for that file instead of for a fixed number of seconds.
/// Nothing in the app reads it, and without the argument nothing is written.
@MainActor
final class LaunchBeacon: ObservableObject {

    /// The file's name, in the app's temporary folder.
    static let fileName = "pin16-ready"

    private let isOn: Bool
    private let waitsForValues: Bool
    private let url: URL
    private var subscription: AnyCancellable?

    init(options: LaunchOptions = LaunchOptions(), folder: URL = FileManager.default.temporaryDirectory) {
        isOn = options.beacon
        waitsForValues = options.demo
        url = folder.appendingPathComponent(Self.fileName)
    }

    func attach(to model: AppModel) {
        guard isOn, subscription == nil else { return }
        guard waitsForValues else {
            raise()
            return
        }
        subscription = model.$values
            .map { (values: [String: Double]) -> Bool in !values.isEmpty }
            .removeDuplicates()
            .sink { [weak self] (hasValues: Bool) in
                if hasValues {
                    self?.raise()
                }
            }
    }

    /// Writes the file. Writing it again changes nothing.
    private func raise() {
        FileManager.default.createFile(atPath: url.path, contents: Data())
    }
}
