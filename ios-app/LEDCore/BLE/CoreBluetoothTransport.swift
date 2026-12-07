import CoreBluetooth
import Foundation

final class CoreBluetoothTransport: NSObject, BLETransport {
    var onEvent: ((BLEEvent) -> Void)?
    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var services: [UUID: CBUUID] = [:]
    /// Services dont les caractéristiques restent à découvrir.
    private var remaining: [UUID: Int] = [:]
    /// Écriture sans réponse en attente de place dans le tampon d'iOS.
    private var waiting: [UUID: (Data, CBCharacteristic)] = [:]

    /// Crée le gestionnaire, ce qui déclenche la demande d'autorisation Bluetooth.
    func start() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func setScanning(_ scanning: Bool) {
        guard let central, central.state == .poweredOn else { return }
        if scanning {
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        } else {
            central.stopScan()
        }
    }

    func connect(_ id: UUID, service: String?) {
        services[id] = service.flatMap { $0.isEmpty ? nil : CBUUID(string: $0) }
        guard let central, central.state == .poweredOn else { return }
        guard let peripheral = peripherals[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first else {
            onEvent?(.disconnected(id, error: "Appareil inconnu de cet iPhone : relancez une recherche"))
            return
        }
        peripherals[id] = peripheral
        peripheral.delegate = self
        // Sans limite de temps : iOS connecte l'appareil dès qu'il revient à portée.
        central.connect(peripheral)
    }

    func disconnect(_ id: UUID) {
        guard let central, let peripheral = peripherals[id] else { return }
        central.cancelPeripheralConnection(peripheral)
    }

    func subscribe(_ id: UUID, characteristic: String, enabled: Bool) {
        guard let (peripheral, target) = find(id, characteristic) else {
            onEvent?(.subscribed(id, characteristic: characteristic, enabled: false, error: "\(characteristic) introuvable"))
            return
        }
        peripheral.setNotifyValue(enabled, for: target)
    }

    func read(_ id: UUID, characteristic: String) {
        guard let (peripheral, target) = find(id, characteristic) else { return }
        peripheral.readValue(for: target)
    }

    func readRSSI(_ id: UUID) {
        guard let peripheral = peripherals[id], peripheral.state == .connected else { return }
        peripheral.readRSSI()
    }

    func mtu(_ id: UUID) -> Int? {
        guard let peripheral = peripherals[id], peripheral.state == .connected else { return nil }
        // L'en-tête ATT d'une écriture prend 3 octets.
        return peripheral.maximumWriteValueLength(for: .withoutResponse) + 3
    }

    func write(_ bytes: [UInt8], to id: UUID, characteristic: String, withResponse: Bool) {
        guard let (peripheral, target) = find(id, characteristic) else {
            onEvent?(.written(id, error: "\(characteristic) introuvable"))
            return
        }
        let data = Data(bytes)
        if withResponse {
            peripheral.writeValue(data, for: target, type: .withResponse)
            return
        }
        // Au-delà de cette taille, iOS abandonnerait la trame sans le signaler.
        let limit = peripheral.maximumWriteValueLength(for: .withoutResponse)
        guard data.count <= limit else {
            onEvent?(.written(id, error: "Trame de \(data.count) octets, maximum \(limit) sans réponse"))
            return
        }
        waiting[id] = (data, target)
        flush(peripheral)
    }

    private func flush(_ peripheral: CBPeripheral) {
        let id = peripheral.identifier
        guard peripheral.canSendWriteWithoutResponse, let (data, target) = waiting.removeValue(forKey: id) else { return }
        peripheral.writeValue(data, for: target, type: .withoutResponse)
        onEvent?(.written(id, error: nil))
    }

    private func find(_ id: UUID, _ uuid: String) -> (CBPeripheral, CBCharacteristic)? {
        guard let peripheral = peripherals[id], peripheral.state == .connected else { return nil }
        let same = (peripheral.services ?? []).flatMap { $0.characteristics ?? [] }.filter { $0.uuid == CBUUID(string: uuid) }
        return (same.first { $0.service?.uuid == services[id] } ?? same.first).map { (peripheral, $0) }
    }

    private func ended(_ peripheral: CBPeripheral, _ error: (any Error)?) {
        remaining[peripheral.identifier] = nil
        waiting[peripheral.identifier] = nil
        onEvent?(.disconnected(peripheral.identifier, error: error?.localizedDescription))
    }
}

extension CoreBluetoothTransport: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let availability: BLEAvailability = switch central.state {
        case .poweredOn: .ready
        case .poweredOff: .poweredOff
        case .unauthorized: .unauthorized
        case .unsupported: .unsupported
        default: .unknown
        }
        onEvent?(.availability(availability))
    }

    func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi RSSI: NSNumber
    ) {
        peripherals[peripheral.identifier] = peripheral
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        onEvent?(.discovered(Discovery(
            id: peripheral.identifier,
            name: advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name,
            rssi: RSSI.intValue,
            serviceUUIDs: services.map(\.uuidString),
            manufacturerData: (advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data).map { [UInt8]($0) }
        )))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        ended(peripheral, error)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        ended(peripheral, error)
    }
}

extension CoreBluetoothTransport: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        let services = peripheral.services ?? []
        guard error == nil, !services.isEmpty else {
            central?.cancelPeripheralConnection(peripheral)
            return
        }
        remaining[peripheral.identifier] = services.count
        services.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        let id = peripheral.identifier
        guard let count = remaining[id] else { return }
        remaining[id] = count > 1 ? count - 1 : nil
        guard count == 1 else { return }
        let names: [(CBCharacteristicProperties, String)] = [
            (.read, "read"), (.write, "write"), (.writeWithoutResponse, "writeWithoutResponse"),
            (.notify, "notify"), (.indicate, "indicate"), (.broadcast, "broadcast"),
            (.authenticatedSignedWrites, "authenticatedSignedWrites"), (.extendedProperties, "extendedProperties"),
            (.notifyEncryptionRequired, "notifyEncryptionRequired"), (.indicateEncryptionRequired, "indicateEncryptionRequired"),
        ]
        onEvent?(.connected(id, (peripheral.services ?? []).flatMap { service in
            (service.characteristics ?? []).map { characteristic in
                GATTCharacteristic(
                    service: service.uuid.uuidString,
                    uuid: characteristic.uuid.uuidString,
                    properties: names.filter { characteristic.properties.contains($0.0) }.map(\.1)
                )
            }
        }))
    }

    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        // Les caractéristiques connues ne sont plus valables : repartir d'une connexion neuve.
        central?.cancelPeripheralConnection(peripheral)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        onEvent?(.written(peripheral.identifier, error: error?.localizedDescription))
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) { flush(peripheral) }

    func peripheral(
        _ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?
    ) {
        onEvent?(.subscribed(
            peripheral.identifier, characteristic: characteristic.uuid.uuidString, enabled: characteristic.isNotifying,
            error: error?.localizedDescription
        ))
    }

    func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: (any Error)?) {
        if error == nil { onEvent?(.rssi(peripheral.identifier, RSSI.intValue)) }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard error == nil, let value = characteristic.value else { return }
        onEvent?(.received(peripheral.identifier, characteristic: characteristic.uuid.uuidString, [UInt8](value)))
    }
}
