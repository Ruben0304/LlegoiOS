import ExportedKotlinPackages
import Foundation
import LlegoShared
import os

/// Autenticación y perfil. Las peticiones viven en LlegoShared (`AuthApi`, `ProfileApi`); aquí solo se
/// adaptan al modelo de UI. La sesión se guarda en el Keychain (`AuthManager`), nunca en Kotlin.
@MainActor
final class ProfileRepository {
    private typealias Auth = ExportedKotlinPackages.cu.llego.shared.api.AuthApi
    private typealias Api = ExportedKotlinPackages.cu.llego.shared.api.ProfileApi

    // MARK: - Sesión

    func login(email: String, password: String) async throws -> AuthSession {
        try await session { try await Auth.shared.login(email: email, password: password) }
    }

    func register(name: String, email: String, password: String, phone: String?) async throws -> AuthSession {
        try await session {
            try await Auth.shared.register(name: name, email: email, password: password, phone: phone)
        }
    }

    func loginWithGoogle(idToken: String, authorizationCode: String?, nonce: String?) async throws -> AuthSession {
        try await session {
            try await Auth.shared.loginWithGoogle(
                idToken: idToken, authorizationCode: authorizationCode, nonce: nonce)
        }
    }

    func loginWithApple(
        identityToken: String, authorizationCode: String?, nonce: String?, fullName: String? = nil
    ) async throws -> AuthSession {
        try await session {
            try await Auth.shared.loginWithApple(
                identityToken: identityToken, authorizationCode: authorizationCode, nonce: nonce,
                fullName: fullName)
        }
    }

    // MARK: - Perfil

    func fetchCurrentUser(jwt: String) async throws -> User {
        try await user(jwt: jwt) { try await Api.shared.fetchMe(accessToken: jwt, tokenType: $0) }
    }

    func updateUser(jwt: String, name: String?, username: String?, phone: String?) async throws -> User {
        let updated = try await user(jwt: jwt) {
            try await Api.shared.updateUser(
                accessToken: jwt, tokenType: $0, name: name, username: username, phone: phone)
        }
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.llego", category: "Profile").info("Usuario actualizado")
        return updated
    }

    func searchUsers(jwt: String, query: String) async throws -> [SearchUserResult] {
        try await SharedApi.run(jwt: jwt) { tokenType in
            try await Api.shared.searchUsers(accessToken: jwt, tokenType: tokenType, query: query)
        }.users.map {
            SearchUserResult(
                id: $0.id, name: $0.name, username: $0.username, email: $0.email, avatarUrl: $0.avatarUrl)
        }
    }

    // MARK: - Eliminación de cuenta (programada, 30 días de gracia)

    /// Programa el borrado de la cuenta. Es la misma mutación que usan Android, mensajeros
    /// y negocios: el backend marca `scheduledDeletionAt` a 30 días y un worker hace el
    /// borrado definitivo; mientras tanto el usuario puede cancelarlo. Devuelve la fecha.
    func requestAccountDeletion(jwt: String) async throws -> Date? {
        try await SharedApi.run(jwt: jwt) { tokenType in
            try await Api.shared.requestAccountDeletion(accessToken: jwt, tokenType: tokenType)
        }.scheduledDeletionAtMillis.map(Date.init(millis:))
    }

    /// Cancela una eliminación programada. Devuelve la fecha que queda (nil = cancelada).
    func cancelAccountDeletion(jwt: String) async throws -> Date? {
        try await SharedApi.run(jwt: jwt) { tokenType in
            try await Api.shared.cancelAccountDeletion(accessToken: jwt, tokenType: tokenType)
        }.scheduledDeletionAtMillis.map(Date.init(millis:))
    }

    // MARK: - Adaptación al modelo de UI

    // Las APIs compartidas informan la respuesta vacía como error, así que sin error siempre hay dato.

    private func session(
        _ request: () async throws -> ExportedKotlinPackages.cu.llego.shared.account.AuthOutcome
    ) async throws -> AuthSession {
        let outcome = try await SharedApi.run(jwt: nil) { _ in try await request() }
        guard let session = outcome.session else { throw URLError(.badServerResponse) }
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.llego", category: "Auth").info("Sesión abierta")
        return AuthSession(
            user: Self.user(session.user), accessToken: session.accessToken, tokenType: session.tokenType)
    }

    private func user(
        jwt: String,
        _ request: (String?) async throws -> ExportedKotlinPackages.cu.llego.shared.account.AccountUserOutcome
    ) async throws -> User {
        let outcome = try await SharedApi.run(jwt: jwt, request)
        guard let user = outcome.user else { throw URLError(.badServerResponse) }
        return Self.user(user)
    }

    private static func user(_ user: ExportedKotlinPackages.cu.llego.shared.account.AccountUser) -> User {
        User(
            id: user.id,
            email: user.email,
            fullName: user.name,
            username: user.username ?? "",
            phone: user.phone,
            role: user.role,
            appleUserId: user.providerUserId,
            avatar: user.avatar,
            avatarUrl: user.avatarUrl,
            savedAddresses: user.savedAddresses?.map(SavedAddress.init(shared:)),
            defaultAddressId: user.defaultAddressId,
            scheduledDeletionAt: user.scheduledDeletionAtMillis.map(Date.init(millis:))
        )
    }
}

// MARK: - Search User Result Model
struct SearchUserResult {
    let id: String
    let name: String
    let username: String
    let email: String
    let avatarUrl: String?
}
