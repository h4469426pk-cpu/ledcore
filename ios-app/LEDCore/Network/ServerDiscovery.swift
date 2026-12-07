import Foundation
import Network
import Synchronization

/// Recherche Bonjour du serveur, puis résolution en adresse IPv4 utilisable dans une URL.
nonisolated enum ServerDiscovery {
    static func find(timeout: Duration = .seconds(5)) async -> [URL] {
        var urls: [URL] = []
        for endpoint in await browse(timeout: timeout) {
            if let url = await resolve(endpoint, timeout: timeout) { urls.append(url) }
        }
        return urls
    }

    private static func browse(timeout: Duration) async -> [NWEndpoint] {
        let browser = NWBrowser(for: .bonjour(type: "_ledcore._tcp", domain: nil), using: .tcp)
        defer { browser.cancel() }
        let found = AsyncStream<[NWEndpoint]> { stream in
            browser.browseResultsChangedHandler = { results, _ in
                if !results.isEmpty { stream.yield(results.map(\.endpoint)) }
            }
            let limit = Task {
                try? await Task.sleep(for: timeout)
                stream.finish()
            }
            stream.onTermination = { _ in limit.cancel() }
            browser.start(queue: .global())
        }
        for await endpoints in found { return endpoints }
        return []
    }

    private static func resolve(_ endpoint: NWEndpoint, timeout: Duration) async -> URL? {
        let parameters = NWParameters.tcp
        // Une adresse IPv6 locale dépend de l'interface et passe mal dans une URL.
        (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
        let connection = NWConnection(to: endpoint, using: parameters)
        defer { connection.cancel() }
        let result = AsyncStream<URL?> { stream in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if case .hostPort(let host, let port) = connection.currentPath?.remoteEndpoint {
                        let address = "\(host)".prefix { $0 != "%" }
                        stream.yield(URL(string: "http://\(address):\(port)"))
                    }
                    stream.finish()
                case .failed, .cancelled: stream.finish()
                default: break
                }
            }
            let limit = Task {
                try? await Task.sleep(for: timeout)
                stream.finish()
            }
            stream.onTermination = { _ in limit.cancel() }
            connection.start(queue: .global())
        }
        for await url in result { return url }
        return nil
    }

    /// « 192.168.1.40 », « 192.168.1.40:47800 » ou « mac.local ».
    static func manualURL(_ address: String) -> URL? {
        let text = address.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, var parts = URLComponents(string: "http://\(text)"), parts.host?.isEmpty == false,
              parts.path.isEmpty, parts.query == nil, parts.user == nil else { return nil }
        parts.port = parts.port ?? 47800
        return parts.url
    }
}
