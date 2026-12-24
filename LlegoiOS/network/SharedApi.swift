import ExportedKotlinPackages
import Foundation
import LlegoShared

/// Puerta de entrada a la red de LlegoShared (Kotlin): configura el cliente, aporta el token, cierra la
/// sesión cuando el backend la da por caducada y convierte los errores en excepciones de Swift.
enum SharedApi {
    typealias Outcome = ExportedKotlinPackages.cu.llego.shared.api.ApiOutcome

    static let baseURL = ProcessInfo.processInfo.environment["LLEGO_TEST_MODE"] == "1"
        ? "https://llego-test.invalid" : "https://llego-dev.suncarsrl.com"

    /// Vacía los datos guardados en memoria (tirar para refrescar, cierre de sesión), no las imágenes.
    static func clearCache() { ExportedKotlinPackages.cu.llego.shared.api.LlegoApi.shared.clearCache() }

    /// `static let` se inicializa una sola vez, de forma perezosa y segura entre hilos.
    private static let configured: Void = {
        ExportedKotlinPackages.cu.llego.shared.api.LlegoApi.shared.configure(baseUrl: baseURL)
    }()

    static func ensureConfigured() { _ = configured }

    /// Llamada que exige sesión: `body` recibe el token y su tipo.
    @MainActor
    static func authenticated<O: Outcome>(_ body: (String, String?) async throws -> O) async throws -> O {
        guard let jwt = AuthManager.shared.getAccessToken() else {
            throw NSError(domain: "SharedApi", code: 401, userInfo: [NSLocalizedDescriptionKey: "No autenticado"])
        }
        return try await run(jwt: jwt) { try await body(jwt, $0) }
    }

    /// Llamada que funciona con o sin sesión; si la hay, envía el token.
    @MainActor
    static func optionallyAuthenticated<O: Outcome>(
        _ body: (String?, String?) async throws -> O
    ) async throws -> O {
        let jwt = AuthManager.shared.getAccessToken()
        return try await run(jwt: jwt) { try await body(jwt, $0) }
    }

    /// Llamada con un token que ya tiene quien llama; `body` recibe su tipo.
    @MainActor
    static func run<O: Outcome>(jwt: String?, _ body: (String?) async throws -> O) async throws -> O {
        ensureConfigured()
        let generation = AuthManager.shared.sessionGeneration
        let outcome = try await body(AuthManager.shared.tokenType)
        if outcome.sessionInvalidated, let jwt {
            await AuthenticatedURLSession.invalidateSession(token: jwt, generation: generation)
        }
        if let message = outcome.errorMessage {
            print("❌ GraphQL: \(message)")
            // Los ViewModels distinguen "sin conexión" por este dominio.
            if outcome.networkFailure {
                throw NSError(
                    domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet,
                    userInfo: [NSLocalizedDescriptionKey: "No hay conexión a internet"])
            }
            throw NSError(domain: "GraphQL", code: -1, userInfo: [NSLocalizedDescriptionKey: message])
        }
        return outcome
    }

    /// Adapta una llamada `async` a las APIs con `completion` que usan los ViewModels.
    @MainActor
    static func deliver<T>(
        to completion: @escaping @Sendable (Result<T, Error>) -> Void, _ body: @escaping @MainActor () async throws -> T
    ) {
        Task { @MainActor in
            do { completion(.success(try await body())) } catch { completion(.failure(error)) }
        }
    }
}
