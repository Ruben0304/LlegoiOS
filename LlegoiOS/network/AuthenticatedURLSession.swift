import Foundation

enum AuthenticatedURLSession {
    static func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let session = await MainActor.run {
            (AuthManager.shared.getAccessToken(), AuthManager.shared.sessionGeneration)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        if let response = response as? HTTPURLResponse {
            await inspect(request: request, token: session.0, generation: session.1,
                          status: response.statusCode, data: data)
        }
        return (data, response)
    }

    static func inspect(request: URLRequest, token: String?, generation: UUID, status: Int, data: Data) async {
        if let token, SessionErrorPolicy.isBackend(request, baseURL: ApolloClientManager.baseURL),
           SessionErrorPolicy.usesToken(token, request: request),
           SessionErrorPolicy.invalidatesSession(status: status, data: data) {
            await invalidateSession(token: token, generation: generation)
        }
    }

    /// Cierra la sesión y limpia el estado local si `token`/`generation` siguen siendo los vigentes.
    /// Lo usan tanto el interceptor de Apollo iOS como las llamadas que hace LlegoShared (Kotlin),
    /// que informan `sessionInvalidated` en vez de pasar por este interceptor.
    static func invalidateSession(token: String, generation: UUID) async {
        await MainActor.run {
            guard SessionErrorPolicy.isCurrent(token: token, generation: generation,
                currentToken: AuthManager.shared.getAccessToken(),
                currentGeneration: AuthManager.shared.sessionGeneration) else { return }
            AuthManager.shared.signOut()
            OrderManager.shared.stopOrder()
            ProfileLocalCache.clear()
            FavoritesManager.shared.clearFavorites()
            CartManager.shared.clearCart()
            UserLocationManager.shared.clearLocation()
            ApolloClientManager.shared.clearDataCache()
        }
    }
}
