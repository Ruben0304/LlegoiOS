import ExportedKotlinPackages
import Foundation
import LlegoShared

/// Seguimiento de un pedido. La petición y las reglas (recogida sin mensajero, código solo en camino)
/// viven en LlegoShared; aquí solo se adapta al modelo de UI (`OrderTracking`).
@MainActor
final class OrderTrackingRepository {
    func fetchTracking(
        orderId: String, completion: @escaping @Sendable (Result<OrderTracking, Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            let outcome = try await SharedApi.authenticated {
                try await ExportedKotlinPackages.cu.llego.shared.api.OrdersApi.shared.fetchTracking(
                    accessToken: $0, tokenType: $1, orderId: orderId)
            }
            guard let tracking = outcome.tracking else { throw URLError(.badServerResponse) }
            return Self.tracking(tracking)
        }
    }

    private static func tracking(
        _ info: ExportedKotlinPackages.cu.llego.shared.orders.OrderTrackingInfo
    ) -> OrderTracking {
        let order = info.order
        let mode = FulfillmentMode(apiValue: order.deliveryMode)
        return OrderTracking(
            order: OrderTrackingOrder(
                id: order.id,
                orderNumber: order.orderNumber,
                status: order.status,
                customerVisibleStatus: order.customerVisibleStatus,
                deadlineAt: order.deadlineAtMillis.map(Date.init(millis:)),
                deliveryVerificationCode: order.deliveryVerificationCode,
                total: order.total,
                currency: order.currency,
                estimatedDeliveryTime: order.estimatedDeliveryMillis.map(Date.init(millis:)),
                estimatedMinutesRemaining: order.estimatedMinutesRemaining.map(Int.init),
                items: order.lines.map {
                    OrderTrackingItem(
                        id: $0.productId, productId: $0.productId, name: $0.name, quantity: Int($0.quantity),
                        price: $0.price, imageUrl: $0.imageUrl, currency: order.currency)
                },
                deliveryPerson: order.courier.map(OrderDeliveryPerson.init),
                timeline: order.timeline.map(OrderTimelineEvent.init),
                branchId: order.branchId,
                branchName: order.branchName,
                branchImageUrl: order.branchImageUrl,
                deliveryMode: mode,
                pickupAddress: mode == .pickup ? order.branchName : nil,
                estimatedReadyAt: nil),
            deliveryPersonLocation: info.courierLocation?.coordinate,
            storeLocation: info.storeLocation?.coordinate,
            deliveryLocation: info.deliveryLocation?.coordinate,
            estimatedMinutes: info.estimatedMinutes.map(Int.init),
            distanceKm: info.distanceKm,
            routePolyline: info.routePolyline)
    }
}
