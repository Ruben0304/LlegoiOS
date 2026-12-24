import ExportedKotlinPackages
import Foundation
import LlegoShared

enum CashKycEvalStatus: Equatable {
    case notRequired
    case pendingEvidence
    case submitted
    case approved
    case rejected
    case needsReview
    case insufficientData
    case error
    case expired
    case unknown(String)

    init(rawValue: String?) {
        let value = (rawValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch value {
        case "not_required": self = .notRequired
        case "pending_evidence": self = .pendingEvidence
        case "submitted": self = .submitted
        case "approved": self = .approved
        case "rejected": self = .rejected
        case "needs_review": self = .needsReview
        case "insufficient_data": self = .insufficientData
        case "error": self = .error
        case "expired": self = .expired
        default: self = .unknown(value.isEmpty ? "unknown" : value)
        }
    }
}

enum CashCoverageStatus: Equatable {
    case eligibleCovered
    case eligibleUncovered
    case blocked
    case unknown(String)

    init(rawValue: String?) {
        let value = (rawValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch value {
        case "eligible_covered": self = .eligibleCovered
        case "eligible_uncovered": self = .eligibleUncovered
        case "blocked": self = .blocked
        default: self = .unknown(value.isEmpty ? "unknown" : value)
        }
    }
}

struct CashKycDecisionSnapshot: Equatable {
    let allowCash: Bool
    let appCoversCash: Bool
    let kycEvalStatus: CashKycEvalStatus
    let cashCoverageStatus: CashCoverageStatus
    let reasonCodes: [String]
    let expiresAt: Date?
    let nextAction: String?
    let correlationId: String?
    let verificationId: String?
    let backendMessage: String?
    let providerErrorCode: String?
    let providerError: String?
    let evidenceRefs: CashKycEvidenceRefs?
}

struct CashKycEvidenceRefs: Equatable {
    let selfieWithId: String?
    let identityDocumentFront: String?
}

struct CashKycAccountContext: Equatable {
    let merchantId: String
    let branchId: String?
}

@MainActor
final class PaymentRepository {
    private typealias Api = ExportedKotlinPackages.cu.llego.shared.api.PaymentsApi
    private typealias Checkout = ExportedKotlinPackages.cu.llego.shared.checkout

    // MARK: - Pagos

    func initiatePayment(
        orderId: String,
        paymentMethodId: String,
        jwt: String,
        includeDeliveryFee: Bool = true,
        sendsSmsNotification: Bool = false
    ) async throws -> InitiatePaymentResultModel {
        let outcome = try await SharedApi.run(jwt: jwt) {
            try await Api.shared.initiatePayment(
                accessToken: jwt, tokenType: $0, orderId: orderId, paymentMethodId: paymentMethodId,
                includeDeliveryFee: includeDeliveryFee, sendsSmsNotification: sendsSmsNotification)
        }
        return InitiatePaymentResultModel(paymentAttempt: try attempt(outcome), instructions: outcome.instructions)
    }

    func confirmPaymentSent(paymentAttemptId: String, proofUrl: String, jwt: String) async throws -> PaymentAttemptModel {
        try attempt(await SharedApi.run(jwt: jwt) {
            try await Api.shared.confirmPaymentSent(
                accessToken: jwt, tokenType: $0, paymentAttemptId: paymentAttemptId, proofUrl: proofUrl)
        })
    }

    func confirmTransferByShortcut(
        paymentAttemptId: String, jwt: String, transferId: String? = nil
    ) async throws -> PaymentAttemptModel {
        try attempt(await SharedApi.run(jwt: jwt) {
            try await Api.shared.confirmTransferByShortcut(
                accessToken: jwt, tokenType: $0, paymentAttemptId: paymentAttemptId, transferId: transferId)
        })
    }

    private func attempt(_ outcome: Checkout.PaymentAttemptOutcome) throws -> PaymentAttemptModel {
        guard let attempt = outcome.attempt else { throw paymentError("No se recibió respuesta del servidor") }
        return PaymentAttemptModel(
            id: attempt.id, totalAmount: attempt.totalAmount, currency: attempt.currency, status: attempt.status)
    }

    // MARK: - Verificación para pagar en efectivo

    func cashKycPolicy(orderId: String, jwt: String) async throws -> CashKycDecisionSnapshot {
        try decision(await SharedApi.run(jwt: jwt) {
            try await Api.shared.fetchCashPolicy(accessToken: jwt, tokenType: $0, orderId: orderId)
        })
    }

    func cashKycPolicyByMerchant(merchantId: String, branchId: String?, jwt: String) async throws
        -> CashKycDecisionSnapshot
    {
        try decision(await SharedApi.run(jwt: jwt) {
            try await Api.shared.fetchCashPolicyByMerchant(
                accessToken: jwt, tokenType: $0, merchantId: merchantId, branchId: branchId)
        })
    }

    func cashKycStatus(paymentAttemptId: String, jwt: String) async throws -> CashKycDecisionSnapshot {
        try decision(await SharedApi.run(jwt: jwt) {
            try await Api.shared.fetchCashStatus(accessToken: jwt, tokenType: $0, paymentAttemptId: paymentAttemptId)
        })
    }

    func cashKycStatusByAccount(merchantId: String, branchId: String?, jwt: String) async throws
        -> CashKycDecisionSnapshot
    {
        try decision(await SharedApi.run(jwt: jwt) {
            try await Api.shared.fetchCashStatusByAccount(
                accessToken: jwt, tokenType: $0, merchantId: merchantId, branchId: branchId)
        })
    }

    func globalCashKycStatus(jwt: String) async throws -> CashKycDecisionSnapshot {
        try decision(await SharedApi.run(jwt: jwt) {
            try await Api.shared.fetchGlobalCashStatus(accessToken: jwt, tokenType: $0)
        })
    }

    func startCashKycEvaluation(
        paymentAttemptId: String,
        identityDocumentFrontBase64: String,
        selfieLiveBase64: String,
        deviceContext: [String: Any],
        jwt: String
    ) async throws -> CashKycDecisionSnapshot {
        let documentRef = try await uploadKycEvidenceRef(
            jpegBase64: identityDocumentFrontBase64, jwt: jwt, label: "identity_document_front")
        let selfieRef = try await uploadKycEvidenceRef(jpegBase64: selfieLiveBase64, jwt: jwt, label: "selfie_live")
        nonisolated(unsafe) let device = kycDevice(deviceContext)  // Inmutable en Kotlin.
        return try decision(await SharedApi.run(jwt: jwt) {
            try await Api.shared.startCashEvaluation(
                accessToken: jwt, tokenType: $0, paymentAttemptId: paymentAttemptId,
                documentRef: documentRef, selfieRef: selfieRef, device: device)
        })
    }

    func retryCashKycEvaluation(verificationId: String, jwt: String) async throws -> CashKycDecisionSnapshot {
        try decision(await SharedApi.run(jwt: jwt) {
            try await Api.shared.retryCashEvaluation(accessToken: jwt, tokenType: $0, verificationId: verificationId)
        })
    }

    func startGlobalCashKycEvaluation(
        identityDocumentFrontBase64: String,
        selfieWithIdBase64: String,
        deviceContext: [String: Any],
        jwt: String
    ) async throws -> CashKycDecisionSnapshot {
        do {
            return try await startGlobalCashKycEvaluationREST(
                identityDocumentFrontBase64: identityDocumentFrontBase64,
                selfieWithIdBase64: selfieWithIdBase64,
                deviceContext: deviceContext,
                jwt: jwt
            )
        } catch let error as NSError
            where error.domain == "GlobalCashKycREST" && (error.code == 404 || error.code == 405)
        {
            // Compatibilidad: si el endpoint REST global no existe en el backend activo, usar GraphQL.
            let documentRef = try await uploadKycEvidenceRef(
                jpegBase64: identityDocumentFrontBase64, jwt: jwt, label: "global_identity_document_front")
            let selfieRef = try await uploadKycEvidenceRef(
                jpegBase64: selfieWithIdBase64, jwt: jwt, label: "global_selfie_with_id")
            nonisolated(unsafe) let device = kycDevice(deviceContext)  // Inmutable en Kotlin.
            return try decision(await SharedApi.run(jwt: jwt) {
                try await Api.shared.startGlobalCashEvaluation(
                    accessToken: jwt, tokenType: $0, documentRef: documentRef, selfieRef: selfieRef, device: device)
            })
        }
    }

    private func decision(_ outcome: Checkout.CashKycOutcome) throws -> CashKycDecisionSnapshot {
        guard let decision = outcome.decision else { throw paymentError("No se recibió respuesta del servidor") }
        return CashKycDecisionSnapshot(
            allowCash: decision.allowCash,
            appCoversCash: decision.appCoversCash,
            kycEvalStatus: CashKycEvalStatus(rawValue: decision.evalStatus),
            cashCoverageStatus: CashCoverageStatus(rawValue: decision.coverageStatus),
            reasonCodes: decision.reasonCodes,
            expiresAt: decision.expiresAtMillis.map(Date.init(millis:)),
            nextAction: decision.nextAction,
            correlationId: decision.correlationId,
            verificationId: decision.verificationId,
            backendMessage: nil,
            providerErrorCode: decision.providerErrorCode,
            providerError: decision.providerError,
            evidenceRefs: nil
        )
    }

    private func kycDevice(_ context: [String: Any]) -> Checkout.KycDeviceContext {
        Checkout.KycDeviceContext(
            deviceIdHash: string(from: context, keys: ["deviceIdHash"]) ?? "",
            ipHash: string(from: context, keys: ["ipHash"]) ?? "",
            appVersion: string(from: context, keys: ["appVersion"]) ?? "",
            os: string(from: context, keys: ["os"]) ?? "",
            latitude: number(from: context, keys: ["latitude"]),
            longitude: number(from: context, keys: ["longitude"])
        )
    }

    // MARK: - Subida de evidencia (REST, multipart)

    private func startGlobalCashKycEvaluationREST(
        identityDocumentFrontBase64: String,
        selfieWithIdBase64: String,
        deviceContext: [String: Any],
        jwt: String
    ) async throws -> CashKycDecisionSnapshot {
        guard let identityDocumentData = Data(base64Encoded: identityDocumentFrontBase64),
            let selfieWithIdData = Data(base64Encoded: selfieWithIdBase64)
        else {
            throw paymentError("No se pudo procesar la evidencia para KYC global")
        }

        guard let url = URL(string: "\(SharedApi.baseURL)/kyc/global/evaluate") else {
            throw paymentError("Endpoint global KYC inválido")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(jwt)", forHTTPHeaderField: "Authorization")

        let boundary = "Boundary-\(UUID().uuidString)"
        request.setValue(
            "multipart/form-data; boundary=\(boundary)",
            forHTTPHeaderField: "Content-Type"
        )

        var body = Data()
        appendMultipartImage(
            to: &body,
            boundary: boundary,
            fieldName: "identity_document_front",
            filename: "identity_document_front.jpg",
            imageData: identityDocumentData
        )
        appendMultipartImage(
            to: &body,
            boundary: boundary,
            fieldName: "selfie_with_id",
            filename: "selfie_with_id.jpg",
            imageData: selfieWithIdData
        )

        appendMultipartField(
            to: &body, boundary: boundary, name: "device_id_hash",
            value: string(from: deviceContext, keys: ["deviceIdHash", "device_id_hash"]) ?? "")
        appendMultipartField(
            to: &body, boundary: boundary, name: "ip_hash",
            value: string(from: deviceContext, keys: ["ipHash", "ip_hash"]) ?? "")
        appendMultipartField(
            to: &body, boundary: boundary, name: "app_version",
            value: string(from: deviceContext, keys: ["appVersion", "app_version"]) ?? "")
        appendMultipartField(
            to: &body, boundary: boundary, name: "os",
            value: string(from: deviceContext, keys: ["os"]) ?? "")

        if let latitude = number(from: deviceContext, keys: ["latitude"]) {
            appendMultipartField(
                to: &body, boundary: boundary, name: "latitude", value: String(latitude))
        }
        if let longitude = number(from: deviceContext, keys: ["longitude"]) {
            appendMultipartField(
                to: &body, boundary: boundary, name: "longitude", value: String(longitude))
        }

        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body

        let (data, response) = try await AuthenticatedURLSession.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NSError(
                domain: "GlobalCashKycREST",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Respuesta inválida del servidor"]
            )
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            let message = extractErrorMessage(from: data)
            throw NSError(
                domain: "GlobalCashKycREST",
                code: httpResponse.statusCode,
                userInfo: [NSLocalizedDescriptionKey: message]
            )
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(
                domain: "GlobalCashKycREST",
                code: -2,
                userInfo: [NSLocalizedDescriptionKey: "Respuesta inválida del endpoint KYC global"]
            )
        }

        return parseCashKycDecision(json)
    }

    private func uploadKycEvidenceRef(jpegBase64: String, jwt: String, label: String) async throws
        -> String
    {
        guard let imageData = Data(base64Encoded: jpegBase64) else {
            throw paymentError("No se pudo procesar la evidencia de \(label)")
        }
        return try await uploadKycEvidenceRef(imageData: imageData, jwt: jwt, label: label)
    }

    private func uploadKycEvidenceRef(imageData: Data, jwt: String, label: String) async throws
        -> String
    {
        // Endpoint propio: el de avatares dejaba la foto en 400x400 y el documento no se leía
        guard let url = URL(string: "\(SharedApi.baseURL)/upload/kyc/evidence") else {
            throw paymentError("Endpoint de upload inválido")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(jwt)", forHTTPHeaderField: "Authorization")

        let boundary = "Boundary-\(UUID().uuidString)"
        request.setValue(
            "multipart/form-data; boundary=\(boundary)",
            forHTTPHeaderField: "Content-Type"
        )

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append(
            "Content-Disposition: form-data; name=\"image\"; filename=\"\(label).jpg\"\r\n".data(
                using: .utf8)!)
        body.append("Content-Type: image/jpeg\r\n\r\n".data(using: .utf8)!)
        body.append(imageData)
        body.append("\r\n".data(using: .utf8)!)
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body

        let (data, response) = try await AuthenticatedURLSession.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw paymentError("Respuesta inválida al subir evidencia")
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "Error de upload"
            throw paymentError("No se pudo subir evidencia: \(message)")
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw paymentError("Respuesta inválida del upload de evidencia")
        }

        if let imagePath = json["image_path"] as? String, !imagePath.isEmpty {
            return imagePath
        }
        if let imagePath = json["imagePath"] as? String, !imagePath.isEmpty {
            return imagePath
        }

        throw paymentError("El upload de evidencia no devolvió referencia válida")
    }

    private func appendMultipartField(
        to data: inout Data,
        boundary: String,
        name: String,
        value: String
    ) {
        data.append("--\(boundary)\r\n".data(using: .utf8)!)
        data.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
        data.append("\(value)\r\n".data(using: .utf8)!)
    }

    private func appendMultipartImage(
        to data: inout Data,
        boundary: String,
        fieldName: String,
        filename: String,
        imageData: Data
    ) {
        data.append("--\(boundary)\r\n".data(using: .utf8)!)
        data.append(
            "Content-Disposition: form-data; name=\"\(fieldName)\"; filename=\"\(filename)\"\r\n"
                .data(using: .utf8)!)
        data.append("Content-Type: image/jpeg\r\n\r\n".data(using: .utf8)!)
        data.append(imageData)
        data.append("\r\n".data(using: .utf8)!)
    }

    private func parseCashKycDecision(_ node: [String: Any]) -> CashKycDecisionSnapshot {
        let allowCash = bool(from: node, keys: ["allowCash", "allow_cash", "allowCashNow"])
        let appCoversCash = bool(
            from: node,
            keys: ["appCoversCash", "app_covers_cash", "appCoversCashNow"])

        let evalStatusRaw = string(from: node, keys: ["kycEvalStatus", "kyc_eval_status"])
        let coverageRaw = string(from: node, keys: ["cashCoverageStatus", "cash_coverage_status"])
        let kycRequired = bool(from: node, keys: ["kycRequired", "kyc_required"])

        let evalStatus = CashKycEvalStatus(rawValue: evalStatusRaw)
        let coverageStatus = CashCoverageStatus(rawValue: coverageRaw)

        let resolvedAllowCash: Bool
        if let allowCash {
            resolvedAllowCash = allowCash
        } else if coverageRaw != nil {
            resolvedAllowCash = coverageStatus != .blocked
        } else if let kycRequired {
            resolvedAllowCash = !kycRequired
        } else {
            resolvedAllowCash = false
        }

        let resolvedAppCoversCash: Bool
        if let appCoversCash {
            resolvedAppCoversCash = appCoversCash
        } else if coverageRaw != nil {
            resolvedAppCoversCash = coverageStatus == .eligibleCovered
        } else {
            resolvedAppCoversCash = false
        }

        let reasonCodes =
            (node["reasonCodes"] as? [String])
            ?? (node["reason_codes"] as? [String])
            ?? []

        return CashKycDecisionSnapshot(
            allowCash: resolvedAllowCash,
            appCoversCash: resolvedAppCoversCash,
            kycEvalStatus: evalStatus,
            cashCoverageStatus: coverageStatus,
            reasonCodes: reasonCodes,
            expiresAt: parseDate(from: node, keys: ["expiresAt", "expires_at"]),
            nextAction: string(from: node, keys: ["nextAction", "next_action"]),
            correlationId: string(from: node, keys: ["correlationId", "correlation_id"]),
            verificationId: string(from: node, keys: ["verificationId", "verification_id", "id"]),
            backendMessage: string(from: node, keys: ["message"]),
            providerErrorCode: string(from: node, keys: ["providerErrorCode", "provider_error_code"]),
            providerError: string(from: node, keys: ["providerError", "provider_error"]),
            evidenceRefs: parseEvidenceRefs(from: node)
        )
    }

    private func parseEvidenceRefs(from node: [String: Any]) -> CashKycEvidenceRefs? {
        guard let refs = node["evidenceRefs"] as? [String: Any] ?? node["evidence_refs"] as? [String: Any]
        else {
            return nil
        }

        return CashKycEvidenceRefs(
            selfieWithId: string(from: refs, keys: ["selfie_with_id", "selfieWithId"]),
            identityDocumentFront: string(
                from: refs,
                keys: ["identity_document_front", "identityDocumentFront"]
            )
        )
    }

    private func parseDate(from node: [String: Any], keys: [String]) -> Date? {
        guard let value = string(from: node, keys: keys) else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) {
            return date
        }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }

    private func string(from node: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = node[key] as? String {
                return value
            }
        }
        return nil
    }

    private func bool(from node: [String: Any], keys: [String]) -> Bool? {
        for key in keys {
            if let value = node[key] as? Bool {
                return value
            }
        }
        return nil
    }

    private func number(from node: [String: Any], keys: [String]) -> Double? {
        for key in keys {
            if let value = node[key] as? Double { return value }
            if let value = node[key] as? Int { return Double(value) }
            if let value = node[key] as? NSNumber { return value.doubleValue }
            if let value = node[key] as? String, let parsed = Double(value) { return parsed }
        }
        return nil
    }

    private func extractErrorMessage(from data: Data) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let providerError = json["providerError"] as? String, !providerError.isEmpty {
                return providerError
            }
            if let providerError = json["provider_error"] as? String, !providerError.isEmpty {
                return providerError
            }
            if let detail = json["detail"] as? String, !detail.isEmpty { return detail }
            if let message = json["message"] as? String, !message.isEmpty { return message }
            if let errors = json["errors"] as? [[String: Any]],
                let first = errors.first?["message"] as? String, !first.isEmpty
            {
                return first
            }
        }
        return String(data: data, encoding: .utf8) ?? "Error de verificación"
    }

    private func paymentError(_ message: String) -> NSError {
        NSError(
            domain: "Payments",
            code: -1,
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }
}
