import ExportedKotlinPackages
import Foundation
import LlegoShared

enum SessionErrorPolicy {
    static func isCurrent(token: String, generation: UUID, currentToken: String?, currentGeneration: UUID) -> Bool {
        token == currentToken && generation == currentGeneration
    }

    // La política (qué respuestas invalidan la sesión y si una petición usa cierto token) vive en LlegoShared.
    private static var shared: ExportedKotlinPackages.cu.llego.shared.core.SessionErrorPolicy {
        ExportedKotlinPackages.cu.llego.shared.core.SessionErrorPolicy.shared
    }

    static func invalidatesSession(status: Int, data: Data) -> Bool {
        shared.invalidatesSession(status: Int32(status), body: String(decoding: data, as: UTF8.self))
    }

    static func usesToken(_ token: String, request: URLRequest) -> Bool {
        shared.usesToken(
            token: token,
            authorizationHeader: request.value(forHTTPHeaderField: "Authorization"),
            bodyJson: request.httpBody.map { String(decoding: $0, as: UTF8.self) })
    }

    static func isBackend(_ request: URLRequest, baseURL: String) -> Bool {
        guard let url = request.url, let base = URL(string: baseURL),
              let host = url.host, let baseHost = base.host else { return false }
        return url.scheme == base.scheme && host == baseHost && url.port == base.port
    }
}
