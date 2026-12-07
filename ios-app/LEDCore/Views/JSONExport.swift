import CoreTransferable
import SwiftUI

/// Fichier JSON produit au moment du partage.
struct JSONExport: Transferable {
    let name: String
    let data: @MainActor @Sendable () throws -> Data

    static func report(_ name: String, _ value: @escaping @MainActor @Sendable () -> some Encodable) -> JSONExport {
        JSONExport(name: name) {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            return try encoder.encode(value())
        }
    }

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { try await $0.data() }
            .suggestedFileName { "\($0.name).json" }
    }
}

extension ShareLink where PreviewImage == Never, PreviewIcon == Never, Data == CollectionOfOne<JSONExport>, Label == SwiftUI.Label<Text, Image> {
    init(_ title: String, export: JSONExport) {
        self.init(item: export, preview: SharePreview(export.name)) { SwiftUI.Label(title, systemImage: "square.and.arrow.up") }
    }
}
