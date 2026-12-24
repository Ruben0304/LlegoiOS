import ExportedKotlinPackages
import Foundation
import LlegoShared
import os

struct TronDealerPaymentResult {
    let address: String
    let expectedAmount: Double
    let network: String
    let token: String
    let orderId: String
}

@MainActor
class TronDealerRepository {
    func initiateTrondealerPayment(orderId: String) async throws -> TronDealerPaymentResult {
        let outcome = try await SharedApi.authenticated {
            try await ExportedKotlinPackages.cu.llego.shared.api.PaymentsApi.shared.initiateTronDealerPayment(
                accessToken: $0, tokenType: $1, orderId: orderId)
        }
        guard let payment = outcome.payment else {
            throw NSError(domain: "TronDealerRepository", code: -2, userInfo: [
                NSLocalizedDescriptionKey: "No se recibió respuesta del servidor"
            ])
        }
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.llego", category: "Payments").info("Pago TronDealer iniciado")
        return TronDealerPaymentResult(
            address: payment.address, expectedAmount: payment.expectedAmount, network: payment.network,
            token: payment.token, orderId: payment.orderId)
    }
}
