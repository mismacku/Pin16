import CoreBluetooth
import Foundation
import OBDCore

/// The Bluetooth LE link to an ELM327-style adapter.
///
/// Built for the Veepeak OBDCheck BLE: it advertises as "VEEPEAK" (newer batches as
/// "VEEPEAK-xxxxxxxx") and exposes one serial service, FFF0, with FFF1 for notifications
/// and FFF2 for writes. The characteristics are picked by what they can do, not by UUID,
/// so an adapter with a different layout (FFE0/FFE1, 18F0) works too.
///
/// A Bluetooth LE adapter is not paired in iOS Settings; the app connects to it directly.
final class BLETransport: NSObject, OBDTransport, @unchecked Sendable {

    /// Advertised names this app will connect to (upper case, matched by prefix).
    static let namePrefixes = ["VEEPEAK", "OBDII", "OBD2", "OBDBLE", "VLINK", "IOS-VLINK"]

    /// Serial services, most likely first. Standard GATT services are never used.
    static let serialServices = [CBUUID(string: "FFF0"), CBUUID(string: "FFE0"), CBUUID(string: "18F0")]

    let incoming: AsyncStream<Data>

    private let incomingContinuation: AsyncStream<Data>.Continuation
    private let queue = DispatchQueue(label: "TacomaOBD.BLETransport")
    private let connectTimeout: TimeInterval

    // Everything below is touched only on `queue`.
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var connectContinuation: CheckedContinuation<Void, Error>?
    private var servicesPending = 0

    init(connectTimeout: TimeInterval = 20) {
        let (stream, continuation) = AsyncStream.makeStream(of: Data.self)
        self.incoming = stream
        self.incomingContinuation = continuation
        self.connectTimeout = connectTimeout
        super.init()
    }

    // MARK: OBDTransport

    func connect() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async { [self] in
                self.connectContinuation = continuation
                // Creating the manager starts Bluetooth; scanning begins once it reports poweredOn.
                self.central = CBCentralManager(delegate: self, queue: self.queue)
                self.queue.asyncAfter(deadline: .now() + self.connectTimeout) { [weak self] in
                    self?.finishConnect(throwing: OBDError.transport(
                        "No adapter found. Check that it is plugged in, the ignition is on, and no other app is connected to it."))
                }
            }
        }
    }

    func write(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                guard let peripheral = self.peripheral, peripheral.state == .connected,
                      let characteristic = self.writeCharacteristic else {
                    continuation.resume(throwing: OBDError.notConnected)
                    return
                }
                let type: CBCharacteristicWriteType =
                    characteristic.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
                let limit = max(1, peripheral.maximumWriteValueLength(for: type))
                var offset = 0
                while offset < data.count {
                    let end = min(offset + limit, data.count)
                    peripheral.writeValue(data.subdata(in: offset..<end), for: characteristic, type: type)
                    offset = end
                }
                continuation.resume()
            }
        }
    }

    func disconnect() {
        queue.async {
            if let central = self.central, central.state == .poweredOn {
                central.stopScan()
                if let peripheral = self.peripheral {
                    central.cancelPeripheralConnection(peripheral)
                }
            }
            self.finishConnect(throwing: OBDError.notConnected)
            self.incomingContinuation.finish()
        }
    }

    // MARK: Connecting

    /// Ends the `connect()` call, once. Later calls do nothing.
    private func finishConnect(throwing error: Error? = nil) {
        guard let continuation = connectContinuation else { return }
        connectContinuation = nil
        if let error = error {
            if let central = central, central.state == .poweredOn {
                central.stopScan()
                if let peripheral = peripheral {
                    central.cancelPeripheralConnection(peripheral)
                }
            }
            continuation.resume(throwing: error)
        } else {
            continuation.resume()
        }
    }

    /// Picks the serial service's notify and write characteristics and subscribes.
    private func selectCharacteristics(on peripheral: CBPeripheral) {
        let services = peripheral.services ?? []
        let preferred = Self.serialServices.compactMap { uuid in services.first { $0.uuid == uuid } }
        let others = services.filter { service in
            !Self.serialServices.contains(service.uuid) && service.uuid.uuidString.count > 4
        }

        for service in preferred + others {
            let characteristics = service.characteristics ?? []
            let notify = characteristics.first {
                $0.properties.contains(.notify) || $0.properties.contains(.indicate)
            }
            let write = characteristics.first {
                $0.properties.contains(.writeWithoutResponse) || $0.properties.contains(.write)
            }
            if let notify = notify, let write = write {
                writeCharacteristic = write
                peripheral.setNotifyValue(true, for: notify)
                return // connect() finishes when the subscription is confirmed
            }
        }
        finishConnect(throwing: OBDError.transport("This adapter has no serial service the app can use."))
    }
}

// MARK: - CBCentralManagerDelegate

extension BLETransport: CBCentralManagerDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            guard connectContinuation != nil, peripheral == nil else { return }
            // No service filter: not every adapter advertises its serial service.
            central.scanForPeripherals(withServices: nil, options: nil)
        case .poweredOff:
            finishConnect(throwing: OBDError.transport("Bluetooth is off."))
        case .unauthorized:
            finishConnect(throwing: OBDError.transport("Bluetooth access is not allowed. Turn it on for this app in Settings."))
        case .unsupported:
            finishConnect(throwing: OBDError.transport("This device does not support Bluetooth LE."))
        default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard self.peripheral == nil else { return }
        let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = (peripheral.name ?? advertisedName ?? "").uppercased()
        guard Self.namePrefixes.contains(where: { name.hasPrefix($0) }) else { return }

        self.peripheral = peripheral
        peripheral.delegate = self
        central.stopScan()
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        finishConnect(throwing: OBDError.transport(error?.localizedDescription ?? "Could not connect to the adapter."))
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        finishConnect(throwing: OBDError.notConnected)
        incomingContinuation.finish()
    }
}

// MARK: - CBPeripheralDelegate

extension BLETransport: CBPeripheralDelegate {

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let services = peripheral.services ?? []
        guard error == nil, !services.isEmpty else {
            finishConnect(throwing: OBDError.transport(error?.localizedDescription ?? "The adapter exposes no services."))
            return
        }
        servicesPending = services.count
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        servicesPending -= 1
        if servicesPending == 0 {
            selectCharacteristics(on: peripheral)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if let error = error {
            finishConnect(throwing: OBDError.transport(error.localizedDescription))
        } else if characteristic.isNotifying {
            finishConnect()
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let value = characteristic.value, !value.isEmpty else { return }
        incomingContinuation.yield(value)
    }
}
