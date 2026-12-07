/// File d'un appareil. Une écriture fusionnable remplace celles de même clé, mais passe en dernier :
/// l'ordre par rapport à un effet ou un ON/OFF envoyé entre-temps reste juste.
nonisolated struct WriteQueue {
    private(set) var pending: [CoreWrite] = []

    mutating func append(_ write: CoreWrite) {
        if let key = write.coalesce { pending.removeAll { $0.coalesce == key } }
        pending.append(write)
    }

    mutating func next() -> CoreWrite? { pending.isEmpty ? nil : pending.removeFirst() }
    mutating func clear() { pending.removeAll() }
}
