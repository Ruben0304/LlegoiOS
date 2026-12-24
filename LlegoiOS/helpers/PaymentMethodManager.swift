import Combine
import ExportedKotlinPackages
import Foundation
import LlegoShared

// MARK: - Payment Method Model
struct PaymentMethodModel: Identifiable, Sendable {
    let id: String
    let name: String
    let code: String
    let currency: String
    let method: String
    let commissionPercent: Double
    let deliveryFeePercent: Double
    let isRefundable: Bool
    let requiresProof: Bool
    let requiresBusinessConfirmation: Bool
    let expirationMinutes: Int?
    let isActive: Bool
    let displayOrder: Int
    let iconUrl: String?
    let instructions: String?
}

// MARK: - Payment Attempt Model
struct PaymentAttemptModel: Identifiable, Sendable {
    let id: String
    let totalAmount: Double
    let currency: String
    let status: String
}

// MARK: - Initiate Payment Result
struct InitiatePaymentResultModel: Sendable {
    let paymentAttempt: PaymentAttemptModel
    let instructions: String?
}

@MainActor
class PaymentMethodManager: ObservableObject {
    static let shared = PaymentMethodManager()
    
    @Published var paymentMethods: [PaymentMethodModel] = []
    @Published var isLoading: Bool = false
    @Published var error: String?
    
    private init() {}
    
    // MARK: - Fetch Payment Methods
    func fetchPaymentMethods(branchId: String? = nil) async throws -> [PaymentMethodModel] {
        try await SharedApi.optionallyAuthenticated {
            try await ExportedKotlinPackages.cu.llego.shared.api.PaymentsApi.shared.fetchPaymentMethods(
                accessToken: $0, tokenType: $1, branchId: branchId)
        }.methods.map { pm in
            PaymentMethodModel(
                id: pm.id,
                name: pm.name,
                code: pm.code,
                currency: pm.currency,
                method: pm.method,
                commissionPercent: pm.commissionPercent,
                deliveryFeePercent: pm.deliveryFeePercent,
                isRefundable: pm.isRefundable,
                requiresProof: pm.requiresProof,
                requiresBusinessConfirmation: pm.requiresBusinessConfirmation,
                expirationMinutes: pm.expirationMinutes.map(Int.init),
                isActive: pm.isActive,
                displayOrder: Int(pm.displayOrder),
                iconUrl: pm.iconUrl,
                instructions: pm.instructions
            )
        }
    }
    
    // MARK: - Load Payment Methods (with state management)
    func loadPaymentMethods() {
        Task {
            isLoading = true
            error = nil
            
            do {
                let methods = try await fetchPaymentMethods()
                await MainActor.run {
                    self.paymentMethods = methods.filter { $0.isActive }.sorted { $0.displayOrder < $1.displayOrder }
                    self.isLoading = false
                }
            } catch {
                await MainActor.run {
                    self.error = error.localizedDescription
                    self.isLoading = false
                }
            }
        }
    }
    
    // MARK: - Filter Methods
    func methodsByCurrency(_ currency: String) -> [PaymentMethodModel] {
        paymentMethods.filter { $0.currency.uppercased() == currency.uppercased() }
    }
    
    func methodsByType(_ method: String) -> [PaymentMethodModel] {
        paymentMethods.filter { $0.method == method }
    }
}
