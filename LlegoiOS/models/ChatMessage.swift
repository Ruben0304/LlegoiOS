//
//  ChatMessage.swift
//  LlegoiOS
//
//  Modelo de mensaje para el chat conversacional con IA
//

import Foundation

struct ConversationalChatMessage: Identifiable, Equatable {
    let id: UUID
    let text: String
    let isFromUser: Bool
    let timestamp: Date
    var responseType: String?
    var productEntities: [AIChatProductEntity]?
    var branchEntities: [AIChatBranchEntity]?
    var confidence: Double?
    /// Error que tiene sentido reintentar (red o fallo general), a diferencia de un límite de cuota.
    var isRetryable: Bool

    init(
        id: UUID = UUID(),
        text: String,
        isFromUser: Bool,
        timestamp: Date,
        responseType: String? = nil,
        productEntities: [AIChatProductEntity]? = nil,
        branchEntities: [AIChatBranchEntity]? = nil,
        confidence: Double? = nil,
        isRetryable: Bool = false
    ) {
        self.id = id
        self.text = text
        self.isFromUser = isFromUser
        self.timestamp = timestamp
        self.responseType = responseType
        self.productEntities = productEntities
        self.branchEntities = branchEntities
        self.confidence = confidence
        self.isRetryable = isRetryable
    }
}
