import os
//
//  ConversationalSearchViewModel.swift
//  LlegoiOS
//
//  ViewModel para manejar el estado de la búsqueda conversacional con IA
//

import Combine
import CoreLocation
import Foundation
import SwiftUI

enum ConversationalSearchState {
    case idle
    case loading
    case success
    case error(String)
}

@MainActor
class ConversationalSearchViewModel: ObservableObject {
    @Published var state: ConversationalSearchState = .idle
    @Published var messages: [ConversationalChatMessage] = []
    @Published var isTyping: Bool = false
    @Published var errorMessage: String?
    /// Id del mensaje del asistente que está hidratando sus productos (tras el streaming).
    @Published var loadingProductsMessageId: UUID?
    let selectedProvider: ConversationalAIProvider = .llegoAI

    private let repository = ConversationalSearchRepository()
    private let locationManager = UserLocationManager.shared
    private var activeStreamingAssistantMessageId: UUID?
    private var sessionObserver: AnyCancellable?

    init() {
        sessionObserver = NotificationCenter.default.publisher(for: .authSessionInvalidated)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.repository.cancelActiveRequest()
                self?.isTyping = false
                self?.loadingProductsMessageId = nil
                self?.state = .idle
            }
    }
    private var streamedChunkCount = 0
    private var lastUserText: String?

    var isGenerating: Bool {
        if case .loading = state { return true }
        return false
    }

    /// Corta la respuesta en curso. Cancelar no llama al completion del repositorio, así que se limpia aquí.
    func stopGenerating() {
        repository.cancelActiveRequest()
        isTyping = false
        loadingProductsMessageId = nil
        state = .idle
        removeStreamingAssistantMessageIfNeeded(onlyIfEmpty: true)
        activeStreamingAssistantMessageId = nil
    }

    func retryLastMessage() {
        guard let text = lastUserText, !isGenerating else { return }
        messages.removeAll { $0.isRetryable }
        sendMessage(text, appendUserMessage: false)
    }

    func sendMessage(_ text: String, appendUserMessage: Bool = true) {
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.llego", category: "Chat").debug("Mensaje: \(text, privacy: .private)")
        lastUserText = text
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        if appendUserMessage {
            messages.append(ConversationalChatMessage(text: text, isFromUser: true, timestamp: Date()))
        }

        // Mostrar indicador de escritura
        isTyping = true
        state = .loading

        // Enviar según proveedor seleccionado
        activeStreamingAssistantMessageId = nil
        streamedChunkCount = 0
        loadingProductsMessageId = nil

        repository.sendMessage(
            message: text,
            provider: selectedProvider,
            onStreamEvent: { [weak self] event in
                // Ya estamos en el MainActor (el repo invoca dentro de MainActor.run).
                // Sin Task por chunk: se aplican en orden estricto, sin race.
                guard let self else { return }

                switch event {
                case .started:
                    // Mantener typing visible hasta recibir el primer chunk real.
                    break
                case .partialText(let text):
                    self.streamedChunkCount += 1
                    // Un toque suave cuando empieza a llegar la respuesta.
                    if self.streamedChunkCount == 1 { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6) }
                    self.isTyping = false
                    self.updateStreamingAssistantMessageText(text)
                case .loadingProducts:
                    // Terminó el streaming de texto; se están hidratando los productos.
                    self.isTyping = false
                    self.ensureStreamingAssistantMessage()
                    self.loadingProductsMessageId = self.activeStreamingAssistantMessageId
                }
            }
        ) { [weak self] result in
            guard let self = self else { return }

            Task { @MainActor in

                self.isTyping = false
                self.loadingProductsMessageId = nil

                switch result {
                case .success(let chatData):
                    Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.llego", category: "Chat").debug("Respuesta: \(chatData.aiText, privacy: .private)")
                    self.finalizeAssistantMessage(with: chatData)
                    self.state = .success


                case .failure(let error):

                    if let backendError = error as? AIChatBackendError {
                        self.errorMessage = backendError.fallbackMessage
                        self.state = .error(backendError.fallbackMessage)
                        self.removeStreamingAssistantMessageIfNeeded()
                        let assistantErrorMessage = self.makeAssistantErrorMessage(
                            from: backendError)
                        self.messages.append(assistantErrorMessage)
                        return
                    }

                    self.errorMessage = error.localizedDescription
                    self.state = .error(error.localizedDescription)
                    self.removeStreamingAssistantMessageIfNeeded()

                    let fallbackText = NetworkMonitor.shared.isConnected
                        ? "Lo siento, hubo un error al procesar tu mensaje. Por favor intenta de nuevo."
                        : "Necesitas conexión a internet para usar el asistente. Revisa tu conexión e inténtalo de nuevo."
                    let errorMessage = ConversationalChatMessage(
                        text: fallbackText,
                        isFromUser: false,
                        timestamp: Date(),
                        isRetryable: true
                    )
                    self.messages.append(errorMessage)

                }
            }
        }
    }

    private func ensureStreamingAssistantMessage() {
        if let activeStreamingAssistantMessageId,
            messages.contains(where: { $0.id == activeStreamingAssistantMessageId })
        {
            return
        }

        let streamId = UUID()
        let streamingMessage = ConversationalChatMessage(
            id: streamId,
            text: "",
            isFromUser: false,
            timestamp: Date()
        )
        activeStreamingAssistantMessageId = streamId
        messages.append(streamingMessage)
    }

    private func updateStreamingAssistantMessageText(_ text: String) {
        ensureStreamingAssistantMessage()
        guard let activeStreamingAssistantMessageId else { return }
        guard let index = messages.firstIndex(where: { $0.id == activeStreamingAssistantMessageId }) else {
            return
        }

        let current = messages[index]
        let updated = ConversationalChatMessage(
            id: current.id,
            text: text,
            isFromUser: current.isFromUser,
            timestamp: current.timestamp,
            responseType: current.responseType,
            productEntities: current.productEntities,
            branchEntities: current.branchEntities,
            confidence: current.confidence
        )
        messages[index] = updated
    }

    private func finalizeAssistantMessage(with chatData: AIChatData) {
        let assistantMessage = ConversationalChatMessage(
            text: chatData.aiText,
            isFromUser: false,
            timestamp: Date(),
            responseType: chatData.responseType,
            productEntities: chatData.productEntities.isEmpty
                ? nil : chatData.productEntities,
            branchEntities: chatData.branchEntities.isEmpty
                ? nil : chatData.branchEntities,
            confidence: chatData.confidence
        )

        if let activeStreamingAssistantMessageId,
            let index = messages.firstIndex(where: { $0.id == activeStreamingAssistantMessageId })
        {
            let updated = ConversationalChatMessage(
                id: activeStreamingAssistantMessageId,
                text: chatData.aiText,
                isFromUser: false,
                timestamp: messages[index].timestamp,
                responseType: chatData.responseType,
                productEntities: chatData.productEntities.isEmpty
                    ? nil : chatData.productEntities,
                branchEntities: chatData.branchEntities.isEmpty
                    ? nil : chatData.branchEntities,
                confidence: chatData.confidence
            )
            messages[index] = updated
        } else {
            messages.append(assistantMessage)
        }

        self.activeStreamingAssistantMessageId = nil
    }

    /// Con `onlyIfEmpty` conserva lo que ya llegó de la respuesta (al parar a medias) y solo borra un mensaje vacío.
    private func removeStreamingAssistantMessageIfNeeded(onlyIfEmpty: Bool = false) {
        guard let activeStreamingAssistantMessageId else { return }
        messages.removeAll { $0.id == activeStreamingAssistantMessageId && (!onlyIfEmpty || $0.text.isEmpty) }
        self.activeStreamingAssistantMessageId = nil
    }

    func sendWelcomeMessage(mode: SearchMode) {

        let welcomeText: String
        switch mode {
        case .search:
            welcomeText = "Hola. Dime qué producto buscas y te ayudo a encontrarlo."
        case .purchase:
            welcomeText = "Modo compra activado. Dime qué quieres comprar y te ayudo."
        }


        let welcomeMessage = ConversationalChatMessage(
            text: welcomeText,
            isFromUser: false,
            timestamp: Date()
        )
        messages.append(welcomeMessage)

    }

    private func makeAssistantErrorMessage(from backendError: AIChatBackendError)
        -> ConversationalChatMessage
    {
        let quotaSummary = quotaSummaryText(backendError.quota)
        switch backendError.code {
        case .freeQuotaExceeded:
            return ConversationalChatMessage(
                text: """
                    Se acabó tu cuota gratuita.
                    Ya usaste tus consultas gratis en este dispositivo. Pásate a Plan Pro para seguir usando AI Chat.\(quotaSummary)
                    """,
                isFromUser: false,
                timestamp: Date()
                // Suscripciones ocultas para revisión App Store (sin venta de planes por ahora)
                // actionTitle: "Ir a Planes",
                // action: .openPlans
            )
        case .quotaExceeded:
            return ConversationalChatMessage(
                text: """
                    Alcanzaste tu límite de consultas.
                    Llegaste al máximo de consultas de tu plan actual. Mejora tu plan para continuar.\(quotaSummary)
                    """,
                isFromUser: false,
                timestamp: Date()
                // Suscripciones ocultas para revisión App Store (sin venta de planes por ahora)
                // actionTitle: "Ver planes",
                // action: .openPlans
            )
        case .deviceIdRequired:
            return ConversationalChatMessage(
                text:
                    "No pudimos validar tu dispositivo.\nActualiza la app o inténtalo de nuevo para continuar con AI Chat.",
                isFromUser: false,
                timestamp: Date()
            )
        case .messageTooLong:
            return ConversationalChatMessage(
                text:
                    "Tu mensaje es muy largo. Envíalo en menos palabras para que pueda ayudarte mejor.",
                isFromUser: false,
                timestamp: Date()
            )
        case .dailyDeviceQuotaExceeded:
            return ConversationalChatMessage(
                text:
                    "Llegaste al límite diario de consultas para este dispositivo. Vuelve mañana.\(quotaSummary)",
                isFromUser: false,
                timestamp: Date()
            )
        case .rateLimitExceeded:
            let retryText: String
            if let retryAfter = backendError.retryAfter {
                retryText = "\n\nInténtalo de nuevo en \(retryAfter)s."
            } else {
                retryText = ""
            }
            return ConversationalChatMessage(
                text: "Espera un momento antes de enviar otro mensaje.\(retryText)",
                isFromUser: false,
                timestamp: Date()
            )
        case .serviceError:
            return ConversationalChatMessage(
                text: "El servicio de AI no está disponible temporalmente. Intenta de nuevo en breve.",
                isFromUser: false,
                timestamp: Date()
            )
        case .invalidRequest:
            return ConversationalChatMessage(
                text:
                    "No pudimos procesar esta solicitud. Verifica tu sesión e inténtalo de nuevo.",
                isFromUser: false,
                timestamp: Date()
            )
        case .unknown:
            return ConversationalChatMessage(
                text: backendError.fallbackMessage,
                isFromUser: false,
                timestamp: Date()
            )
        }
    }

    private func quotaSummaryText(_ quota: AIChatQuotaInfo?) -> String {
        guard quota != nil else { return "" }
        var lines: [String] = []
        if let used = quota?.used, let limit = quota?.limit {
            lines.append("Usadas \(used) de \(limit)")
        }
        if let remaining = quota?.remaining {
            lines.append("Restantes \(remaining)")
        }
        guard !lines.isEmpty else { return "" }
        return "\n\n" + lines.joined(separator: "\n")
    }
}
