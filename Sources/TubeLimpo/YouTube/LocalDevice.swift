import Foundation

/// Pedidos às TVs da rede. O endereço é a própria TV que o diz: sem isto, um aparelho qualquer podia pôr o Lumen
/// a pedir páginas da internet ou programas deste Mac.
final class LocalDevice: NSObject, URLSessionTaskDelegate, Sendable {
    private static let shared = LocalDevice()

    static func isAllowed(_ url: URL) -> Bool {
        if TestMode.isOn, url.host() == "127.0.0.1" { return true }   // TVs simuladas
        return url.scheme?.lowercased() == "http" && isLocal(url.host() ?? "")
    }

    /// Um IPv4 das redes de casa (a procura só usa IPv4), nunca o próprio Mac
    static func isLocal(_ host: String) -> Bool {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let n = parts.compactMap { $0.allSatisfy(\.isNumber) ? UInt8($0) : nil }
        guard parts.count == 4, n.count == 4, n.map(String.init).joined(separator: ".") == host else { return false }
        switch (n[0], n[1]) {
        case (10, _), (192, 168), (172, 16...31), (169, 254), (100, 64...127): return true
        default: return false
        }
    }

    static func data(for req: URLRequest) async throws -> (Data, URLResponse) {
        guard let u = req.url, isAllowed(u) else { throw URLError(.unsupportedURL) }
        return try await LimitedData.load(req, limit: 1_000_000, delegate: shared)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        request.url.map(Self.isAllowed) == true ? request : nil
    }
}

/// Lê uma resposta até um tamanho máximo: uma que nunca acabasse enchia a memória do Mac
enum LimitedData {
    static func load(_ req: URLRequest, limit: Int, delegate: (any URLSessionTaskDelegate)? = nil) async throws -> (Data, URLResponse) {
        let (bytes, resp) = try await SessionRequests.session.bytes(for: req, delegate: delegate)
        guard resp.expectedContentLength <= Int64(limit) else { bytes.task.cancel(); throw URLError(.dataLengthExceedsMaximum) }
        // o tempo limite do pedido só conta as pausas: a pingar um byte de cada vez, não acabava nunca
        let end = Date().addingTimeInterval(max(10, req.timeoutInterval * 2))
        var out = Data()
        for try await b in bytes {
            out.append(b)
            if out.count > limit { bytes.task.cancel(); throw URLError(.dataLengthExceedsMaximum) }
            if out.count % 64 == 0, Date() > end { bytes.task.cancel(); throw URLError(.timedOut) }
        }
        return (out, resp)
    }
}
