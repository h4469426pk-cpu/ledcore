import Foundation

nonisolated struct Discovery: Codable, Equatable, Identifiable, Sendable {
    /// Identifiant attribué par iOS, propre à cet iPhone : la MAC n'est pas accessible.
    var id: UUID
    var name: String?
    var rssi: Int
    var serviceUUIDs: [String]
    /// Identifiant constructeur inclus (2 premiers octets).
    var manufacturerData: [UInt8]?
}

nonisolated struct GATTCharacteristic: Codable, Equatable, Sendable {
    var service: String
    var uuid: String
    /// read, write, writeWithoutResponse, notify, indicate… : voir `CoreBluetoothTransport`.
    var properties: [String]
}

nonisolated enum BLEAvailability: Equatable, Sendable {
    case unknown, ready, poweredOff, unauthorized, unsupported
}

nonisolated enum BLEEvent: Sendable {
    case availability(BLEAvailability)
    case discovered(Discovery)
    /// Connecté et services entièrement découverts.
    case connected(UUID, [GATTCharacteristic])
    case disconnected(UUID, error: String?)
    /// Écriture confirmée, ou acceptée par iOS si elle est sans réponse.
    case written(UUID, error: String?)
    case subscribed(UUID, characteristic: String, enabled: Bool, error: String?)
    case received(UUID, characteristic: String, [UInt8])
    case rssi(UUID, Int)
}

/// La seule couche qui touche au Bluetooth réel. Les tests la remplacent.
protocol BLETransport: AnyObject {
    var onEvent: ((BLEEvent) -> Void)? { get set }
    func start()
    func setScanning(_ scanning: Bool)
    /// `service` départage deux caractéristiques de même UUID.
    func connect(_ id: UUID, service: String?)
    func disconnect(_ id: UUID)
    func subscribe(_ id: UUID, characteristic: String, enabled: Bool)
    /// La valeur arrive par `received`.
    func read(_ id: UUID, characteristic: String)
    func readRSSI(_ id: UUID)
    /// MTU ATT négocié par iOS ; nil hors connexion.
    func mtu(_ id: UUID) -> Int?
    func write(_ bytes: [UInt8], to id: UUID, characteristic: String, withResponse: Bool)
}
