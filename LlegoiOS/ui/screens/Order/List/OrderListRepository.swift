import CoreLocation
import ExportedKotlinPackages
import Foundation
import LlegoShared

/// Lista de pedidos del cliente. La petición GraphQL, el mapeo de estados y la detección de sesión
/// caducada viven en LlegoShared (`OrdersApi`); aquí solo se adapta al modelo de UI (`RecentOrder`).
@MainActor
final class OrderListRepository {
    private typealias Api = ExportedKotlinPackages.cu.llego.shared.api.OrdersApi

    init() { SharedApi.ensureConfigured() }

    // MARK: - Fetch Orders

    func fetchOrders(
        status: OrderStatusEnum? = nil,
        limit: Int = 20,
        offset: Int = 0,
        completion: @escaping @Sendable (Result<OrderListResult, Error>) -> Void
    ) {
        Task { @MainActor in
            guard let jwt = AuthManager.shared.getAccessToken() else {
                completion(
                    .failure(
                        NSError(
                            domain: "OrderListRepository", code: 401,
                            userInfo: [NSLocalizedDescriptionKey: "No autenticado"])))
                return
            }
            let generation = AuthManager.shared.sessionGeneration

            let outcome: ExportedKotlinPackages.cu.llego.shared.orders.OrderListOutcome
            do {
                outcome = try await Api.shared.fetchMyOrders(
                    accessToken: jwt, tokenType: AuthManager.shared.tokenType, status: status,
                    limit: Int32(limit), offset: Int32(offset))
            } catch {
                print("❌ Network error: \(error.localizedDescription)")
                completion(.failure(error))
                return
            }

            if outcome.sessionInvalidated {
                await AuthenticatedURLSession.invalidateSession(token: jwt, generation: generation)
            }
            if let message = outcome.errorMessage {
                print("❌ GraphQL Errors: \(message)")
                completion(
                    .failure(
                        NSError(domain: "GraphQL", code: -1, userInfo: [NSLocalizedDescriptionKey: message])))
                return
            }

            completion(
                .success(
                    OrderListResult(
                        orders: outcome.orders.map(Self.recentOrder),
                        totalCount: Int(outcome.totalCount),
                        hasMore: outcome.hasMore)))
        }
    }

    /// Returns exact count of delivered orders using backend filtering + totalCount.
    /// This avoids relying on locally paginated history.
    func fetchDeliveredOrdersCount(
        completion: @escaping @Sendable (Result<Int, Error>) -> Void
    ) {
        fetchOrders(status: .delivered, limit: 1, offset: 0) { result in
            switch result {
            case .success(let data):
                completion(.success(data.totalCount))
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    // MARK: - Helpers

    private static func recentOrder(
        _ order: ExportedKotlinPackages.cu.llego.shared.orders.OrderSummary
    ) -> RecentOrder {
        RecentOrder(
            id: order.id,
            orderNumber: order.orderNumber,
            storeName: order.storeName,
            storeImageUrl: order.storeImageUrl,
            date: order.createdAtMillis.map(date(fromMillis:)) ?? Date(),
            total: order.total,
            currency: order.currency,
            customerVisibleStatus: order.customerVisibleStatus,
            status: order.status,
            deadlineAt: order.deadlineAtMillis.map(date(fromMillis:)),
            paymentStatus: order.paymentStatus,
            itemCount: Int(order.itemCount),
            items: order.items.map {
                OrderListItem(id: $0.id, name: $0.name, quantity: Int($0.quantity), imageUrl: $0.imageUrl)
            },
            fulfillmentMode: mapFulfillmentMode(order.deliveryMode)
        )
    }

    private static func date(fromMillis millis: Int64) -> Date {
        Date(timeIntervalSince1970: Double(millis) / 1000)
    }

    private static func mapFulfillmentMode(_ rawValue: String) -> FulfillmentMode {
        switch rawValue.uppercased() {
        case FulfillmentMode.pickup.rawValue:
            return .pickup
        case FulfillmentMode.delivery.rawValue:
            return .delivery
        default:
            print("⚠️ Unknown fulfillment mode '\(rawValue)' - defaulting to delivery")
            return .delivery
        }
    }
}

// MARK: - Result Model

struct OrderListResult {
    let orders: [RecentOrder]
    let totalCount: Int
    let hasMore: Bool
}
