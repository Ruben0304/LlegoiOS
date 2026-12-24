//
//  ConversationalSearchRepository.swift
//  LlegoiOS
//
//  Chat con el asistente. Las peticiones (HTTP y WebSocket) viven en LlegoShared (`ChatApi`, `ChatStream`);
//  aquí se decide el respaldo, se avisa a la pantalla y se adapta al modelo de UI.
//

import ExportedKotlinPackages
import Foundation
import LlegoShared

@MainActor
final class ConversationalSearchRepository {
    private typealias Api = ExportedKotlinPackages.cu.llego.shared.api.ChatApi
    private typealias Outcome = ExportedKotlinPackages.cu.llego.shared.chat.ChatOutcome

    private var activeBackendTask: Task<Void, Never>?
    private var activeBackendRequestId: UUID?

    /// Cancela la petición en curso (y con ella el WebSocket de streaming).
    func cancelActiveRequest() {
        activeBackendTask?.cancel()
        activeBackendTask = nil
        activeBackendRequestId = nil
    }

    func sendMessage(
        message: String,
        provider: ConversationalAIProvider,
        onStreamEvent: (@MainActor @Sendable (AIChatStreamEvent) -> Void)? = nil,
        completion: @escaping @Sendable (Result<AIChatData, Error>) -> Void
    ) {
        let deviceId = DeviceIDManager.shared.getDeviceId()
        let requestId = UUID()

        activeBackendTask?.cancel()
        activeBackendRequestId = requestId

        activeBackendTask = Task {
            // Una petición cancelada o sustituida por otra ya no avisa a la pantalla.
            let emit: @MainActor @Sendable (AIChatStreamEvent) -> Void = { event in
                guard self.activeBackendRequestId == requestId else { return }
                onStreamEvent?(event)
            }
            emit(.started)

            let result: Result<AIChatData, Error>
            do {
                result = .success(try await streamMessage(message, deviceId: deviceId, emit: emit))
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                do {
                    // Cualquier fallo del streaming, también al hidratar, se reintenta entero por HTTP. La
                    // respuesta sustituye al texto parcial: la pantalla reutiliza el mismo mensaje.
                    result = .success(try await queryMessage(message, deviceId: deviceId))
                } catch {
                    if Task.isCancelled || error is CancellationError { return }
                    result = .failure(error)
                }
            }

            guard activeBackendRequestId == requestId else { return }
            completion(result)
            activeBackendTask = nil
            activeBackendRequestId = nil
        }
    }

    private func queryMessage(_ message: String, deviceId: String?) async throws -> AIChatData {
        try await reply {
            try await Api.shared.sendMessage(accessToken: $0, tokenType: $1, message: message, deviceId: deviceId)
        }
    }

    private func streamMessage(
        _ message: String, deviceId: String?, emit: @escaping @MainActor @Sendable (AIChatStreamEvent) -> Void
    ) async throws -> AIChatData {
        SharedApi.ensureConfigured()

        // Kotlin avisa desde cualquier hilo: el stream lleva los trozos al hilo principal sin desordenarlos.
        let (texts, continuation) = AsyncStream<String>.makeStream()
        defer { continuation.finish() }
        let forwarding = Task { for await text in texts { emit(.partialText(text)) } }

        let streamed = try await ExportedKotlinPackages.cu.llego.shared.api.ChatStream.shared.listen(
            accessToken: AuthManager.shared.getAccessToken(), message: message, deviceId: deviceId
        ) { @Sendable text in
            continuation.yield(text)
        }
        // Espera a que se pinte el último trozo antes de avisar de lo siguiente.
        continuation.finish()
        await forwarding.value
        try Task.checkCancellation()
        if let message = streamed.errorMessage {
            throw NSError(domain: "AIChat", code: -14, userInfo: [NSLocalizedDescriptionKey: message])
        }

        if !streamed.productIds.isEmpty || !streamed.branchIds.isEmpty { emit(.loadingProducts) }
        return try await reply {
            try await Api.shared.hydrateReply(
                accessToken: $0, tokenType: $1, text: streamed.text, confidence: streamed.confidence,
                productIds: streamed.productIds, branchIds: streamed.branchIds)
        }
    }

    /// `SharedApi` cierra la sesión caducada y lanza un error genérico: si el fallo lo explicó el asistente,
    /// se cambia por el suyo, que lleva el código y la cuota.
    private func reply(_ call: (String?, String?) async throws -> Outcome) async throws -> AIChatData {
        var backendError: AIChatBackendError?
        do {
            let outcome = try await SharedApi.optionallyAuthenticated { jwt, tokenType -> Outcome in
                let outcome = try await call(jwt, tokenType)
                backendError = outcome.backendError.map(AIChatBackendError.init)
                return outcome
            }
            // `ChatApi` informa la respuesta ausente como error, así que sin error siempre la hay.
            return AIChatData(outcome.reply!)
        } catch {
            throw backendError ?? error
        }
    }
}

// MARK: - LlegoShared → modelos de UI

private extension AIChatData {
    init(_ reply: ExportedKotlinPackages.cu.llego.shared.chat.ChatReply) {
        self.init(
            responseType: reply.responseType,
            aiText: reply.text,
            productEntities: reply.products.map(AIChatProductEntity.init),
            branchEntities: reply.branches.map(AIChatBranchEntity.init),
            confidence: reply.confidence
        )
    }
}

private extension AIChatProductEntity {
    init(_ product: ExportedKotlinPackages.cu.llego.shared.chat.ChatProduct) {
        self.init(
            id: product.id,
            branchId: product.branchId,
            name: product.name,
            description: product.details,
            price: product.price,
            currency: product.currency,
            imageUrl: product.lightImageUrl,
            availability: product.available,
            branchName: product.branchName,
            branchAvatarUrl: product.branchAvatarUrl,
            branchAddress: product.branchAddress,
            branchPhone: product.branchPhone,
            reason: product.reason
        )
    }
}

private extension AIChatBranchEntity {
    init(_ branch: ExportedKotlinPackages.cu.llego.shared.chat.ChatBranch) {
        self.init(
            id: branch.id,
            name: branch.name,
            address: branch.address ?? "",
            phone: branch.phone,
            status: branch.status,
            avatarUrl: branch.avatarUrl,
            coordinates: AIChatCoordinates(
                type: "Point",
                coordinates: branch.location.map { [$0.longitude, $0.latitude] } ?? []
            ),
            reason: branch.reason
        )
    }
}

private extension AIChatBackendError {
    init(_ error: ExportedKotlinPackages.cu.llego.shared.chat.ChatError) {
        self.init(
            code: AIChatBackendErrorCode(rawValue: error.code ?? "") ?? .unknown,
            quota: error.quota.map {
                AIChatQuotaInfo(
                    source: $0.source,
                    limit: $0.limit.map(Int.init),
                    used: $0.used.map(Int.init),
                    remaining: $0.remaining.map(Int.init)
                )
            },
            retryAfter: error.retryAfter.map(Int.init),
            fallbackMessage: error.message
        )
    }
}

// MARK: - Models específicos de ConversationalSearchRepository

enum AIChatStreamEvent: Sendable {
    case started
    case partialText(String)
    case loadingProducts
}

struct AIChatData: Sendable {
    let responseType: String
    let aiText: String
    let productEntities: [AIChatProductEntity]
    let branchEntities: [AIChatBranchEntity]
    let confidence: Double
}

enum AIChatBackendErrorCode: String, Sendable {
    case freeQuotaExceeded = "AI_FREE_QUOTA_EXCEEDED"
    case quotaExceeded = "AI_QUOTA_EXCEEDED"
    case deviceIdRequired = "AI_DEVICE_ID_REQUIRED"
    case messageTooLong = "AI_MESSAGE_TOO_LONG"
    case dailyDeviceQuotaExceeded = "AI_DAILY_DEVICE_QUOTA_EXCEEDED"
    case rateLimitExceeded = "AI_RATE_LIMIT_EXCEEDED"
    case serviceError = "AI_SERVICE_ERROR"
    case invalidRequest = "AI_INVALID_REQUEST"
    case unknown = "UNKNOWN"
}

struct AIChatQuotaInfo: Sendable {
    let source: String?
    let limit: Int?
    let used: Int?
    let remaining: Int?
}

struct AIChatBackendError: LocalizedError, Sendable {
    let code: AIChatBackendErrorCode
    let quota: AIChatQuotaInfo?
    let retryAfter: Int?
    let fallbackMessage: String

    var errorDescription: String? {
        fallbackMessage
    }
}

struct AIChatProductEntity: Identifiable, Sendable, Hashable {
    let id: String
    let branchId: String?
    let name: String
    let description: String
    let price: Double
    let currency: String
    let imageUrl: String
    let availability: Bool
    let branchName: String?
    let branchAvatarUrl: String?
    let branchAddress: String?
    let branchPhone: String?
    let reason: String?
}

struct AIChatBranchEntity: Identifiable, Sendable, Hashable {
    let id: String
    let name: String
    let address: String
    let phone: String
    let status: String?
    let avatarUrl: String?
    let coordinates: AIChatCoordinates
    let reason: String?
}

struct AIChatCoordinates: Sendable, Hashable {
    let type: String
    let coordinates: [Double]
}

struct AIChatPaymentEntity: Identifiable, Sendable, Hashable {
    let id: String
    let currency: String
    let method: String
}

// MARK: - Extensions

extension AIChatBranchEntity {
    // Convertir AIChatBranchEntity a Store para navegación
    func toStore() -> Store {
        // Calcular ETA basado en coordenadas (placeholder)
        let etaMinutes = Int.random(in: 15...45)

        // URLs de placeholder para logo y banner
        let logoUrl =
            "https://images.unsplash.com/photo-1556909114-f6e7ad7d3136?w=200&h=200&fit=crop&crop=center"
        let bannerUrl =
            "https://images.unsplash.com/photo-1542838132-92c53300491e?w=500&h=200&fit=crop&crop=center"

        return Store(
            id: id,
            name: name,
            etaMinutes: etaMinutes,
            logoUrl: logoUrl,
            bannerUrl: bannerUrl,
            address: address,
            rating: nil
        )
    }
}
