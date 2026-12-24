import ExportedKotlinPackages
import Foundation
import LlegoShared

/// Lista de pedidos del cliente. La petición GraphQL, el mapeo de estados y la detección de sesión
/// caducada viven en LlegoShared (`OrdersApi`); aquí solo se adapta al modelo de UI (`RecentOrder`).
@MainActor
final class OrderListRepository {
    private typealias Api = ExportedKotlinPackages.cu.llego.shared.api.OrdersApi

    // MARK: - Fetch Orders

    func fetchOrders(
        status: OrderStatusEnum? = nil,
        limit: Int = 20,
        offset: Int = 0,
        completion: @escaping @Sendable (Result<OrderListResult, Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            let page = try await SharedApi.authenticated { jwt, tokenType in
                try await Api.shared.fetchMyOrders(
                    accessToken: jwt, tokenType: tokenType, status: status,
                    limit: Int32(limit), offset: Int32(offset))
            }
            return OrderListResult(
                orders: page.orders.map(Self.recentOrder),
                totalCount: Int(page.totalCount),
                hasMore: page.hasMore)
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
            date: order.createdAtMillis.map(Date.init(millis:)) ?? Date(),
            total: order.total,
            currency: order.currency,
            customerVisibleStatus: order.customerVisibleStatus,
            status: order.status,
            deadlineAt: order.deadlineAtMillis.map(Date.init(millis:)),
            paymentStatus: order.paymentStatus,
            itemCount: Int(order.itemCount),
            items: order.items.map {
                OrderListItem(id: $0.id, name: $0.name, quantity: Int($0.quantity), imageUrl: $0.imageUrl)
            },
            fulfillmentMode: FulfillmentMode(apiValue: order.deliveryMode)
        )
    }
}

// MARK: - Result Model

struct OrderListResult {
    let orders: [RecentOrder]
    let totalCount: Int
    let hasMore: Bool
}
