import CoreLocation
import ExportedKotlinPackages
import Foundation
import LlegoShared

/// Detalle y acciones de un pedido. Las peticiones y el mapeo del backend viven en LlegoShared
/// (`OrdersApi`); aquí solo se adapta al modelo de UI (`OrderDetail`).
@MainActor
final class OrderDetailRepository {
    private typealias Api = ExportedKotlinPackages.cu.llego.shared.api.OrdersApi
    private typealias Payments = ExportedKotlinPackages.cu.llego.shared.api.PaymentsApi

    func fetchOrder(id: String, completion: @escaping @Sendable (Result<OrderDetail, Error>) -> Void) {
        SharedApi.deliver(to: completion) { try await self.fetchOrderAsync(id: id) }
    }

    func fetchOrderAsync(id: String) async throws -> OrderDetail {
        try await order {
            try await Api.shared.fetchOrder(accessToken: $0, tokenType: $1, orderId: id)
        }
    }

    func acceptModifications(
        orderId: String, completion: @escaping @Sendable (Result<OrderDetail, Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            try await self.order {
                try await Api.shared.acceptModifications(accessToken: $0, tokenType: $1, orderId: orderId)
            }
        }
    }

    func cancelOrder(
        orderId: String, reason: String?, completion: @escaping @Sendable (Result<OrderDetail, Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            try await self.order {
                try await Api.shared.cancelOrder(accessToken: $0, tokenType: $1, orderId: orderId, reason: reason)
            }
        }
    }

    func resubmitOrder(
        orderId: String, completion: @escaping @Sendable (Result<OrderDetail, Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            try await self.order {
                try await Api.shared.resubmitOrder(
                    accessToken: $0, tokenType: $1, orderId: orderId, lines: nil, comment: nil)
            }
        }
    }

    func addComment(
        orderId: String, message: String, completion: @escaping @Sendable (Result<Void, Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            _ = try await SharedApi.authenticated {
                try await Api.shared.addComment(accessToken: $0, tokenType: $1, orderId: orderId, message: message)
            }
        }
    }

    /// Transferencia avisada sin comprobante.
    func confirmTransferByShortcut(paymentAttemptId: String) async throws {
        _ = try await SharedApi.authenticated {
            try await Payments.shared.confirmTransferByShortcut(
                accessToken: $0, tokenType: $1, paymentAttemptId: paymentAttemptId, transferId: nil)
        }
    }

    func confirmPaymentSent(paymentAttemptId: String, proofUrl: String) async throws {
        _ = try await SharedApi.authenticated {
            try await Payments.shared.confirmPaymentSent(
                accessToken: $0, tokenType: $1, paymentAttemptId: paymentAttemptId, proofUrl: proofUrl)
        }
    }

    /// Devuelve `nil` si no hay ningún intento reembolsable (p. ej. la orden no fue pagada).
    func fetchRefundInfo(orderId: String) async throws -> OrderRefundInfo? {
        try await SharedApi.authenticated {
            try await Api.shared.fetchRefundInfo(accessToken: $0, tokenType: $1, orderId: orderId)
        }.info.map {
            OrderRefundInfo(
                paymentAttemptId: $0.paymentAttemptId, state: Self.refundState($0.state),
                refundAmount: $0.refundAmount, currency: $0.currency)
        }
    }

    /// Solicita el reembolso de un intento de pago. Devuelve el nuevo estado de reembolso.
    func requestRefund(paymentAttemptId: String, reason: String) async throws -> OrderRefundState {
        Self.refundState(
            try await SharedApi.authenticated {
                try await Api.shared.requestRefund(
                    accessToken: $0, tokenType: $1, paymentAttemptId: paymentAttemptId, reason: reason)
            }.state)
    }

    func rateOrder(orderId: String, rating: Int, comment: String?) async throws {
        _ = try await SharedApi.authenticated {
            try await Api.shared.rateOrder(
                accessToken: $0, tokenType: $1, orderId: orderId, rating: Int32(rating), comment: comment)
        }
    }

    // MARK: - Adaptación al modelo de UI

    private func order(
        _ request: (String, String?) async throws -> ExportedKotlinPackages.cu.llego.shared.orders.OrderDetailOutcome
    ) async throws -> OrderDetail {
        let outcome = try await SharedApi.authenticated(request)
        // `OrdersApi` informa el pedido ausente como error, así que sin error siempre hay pedido.
        guard let order = outcome.order else { throw URLError(.badServerResponse) }
        return Self.detail(order)
    }

    private static func refundState(
        _ state: ExportedKotlinPackages.cu.llego.shared.orders.RefundState
    ) -> OrderRefundState {
        switch state {
        case .eligible: return .eligible
        case .processing: return .processing
        case .refunded: return .refunded
        default: return .requested
        }
    }

    private static func detail(_ order: ExportedKotlinPackages.cu.llego.shared.orders.OrderDetails) -> OrderDetail {
        let mode = FulfillmentMode(apiValue: order.deliveryMode)
        let address = order.deliveryAddress
        let branch = order.branch
        return OrderDetail(
            id: order.id,
            orderNumber: order.orderNumber,
            status: order.status,
            customerVisibleStatus: order.customerVisibleStatus,
            subtotal: order.subtotal,
            deliveryFee: order.deliveryFee,
            serviceCharge: order.serviceCharge,
            total: order.total,
            currency: order.currency,
            paymentMethod: order.paymentMethod,
            paymentStatus: order.paymentStatus,
            createdAt: order.createdAtMillis.map(Date.init(millis:)) ?? Date(),
            updatedAt: order.updatedAtMillis.map(Date.init(millis:)) ?? Date(),
            lastStatusAt: order.lastStatusAtMillis.map(Date.init(millis:)) ?? Date(),
            deadlineAt: order.deadlineAtMillis.map(Date.init(millis:)),
            scheduledFor: order.scheduledForMillis.map(Date.init(millis:)),
            deliveryVerificationCode: order.deliveryVerificationCode,
            isEditable: order.isEditable,
            canCancel: order.canCancel,
            rating: order.rating.map(Int.init),
            ratingComment: order.ratingComment,
            estimatedDeliveryTime: order.estimatedDeliveryMillis.map(Date.init(millis:)),
            estimatedMinutesRemaining: order.estimatedMinutesRemaining.map(Int.init),
            estimatedMinutes: nil,
            deliveryMode: mode,
            pickupAddress: mode == .pickup
                ? OrderPickupAddress(street: branch.address, city: nil, reference: nil) : nil,
            estimatedReadyAt: nil,
            items: order.lines.map {
                OrderDetailItem(
                    id: $0.productId, productId: $0.productId, name: $0.name, price: $0.price,
                    quantity: Int($0.quantity), imageUrl: $0.imageUrl, wasModifiedByStore: $0.wasModifiedByStore,
                    currency: order.currency)
            },
            discounts: order.discounts.map {
                OrderDetailDiscount(
                    id: $0.id, title: $0.title, amount: $0.amount,
                    type: DiscountTypeEnum(rawValue: $0.type) ?? .promo, currency: order.currency)
            },
            deliveryAddress: mode == .pickup
                ? nil
                : OrderDeliveryAddress(
                    street: address.street, city: address.city, reference: address.reference,
                    coordinates: address.location?.coordinate, addressType: address.addressType,
                    buildingName: address.buildingName, floor: address.floor, apartment: address.apartment,
                    deliveryInstructions: address.deliveryInstructions),
            deliveryPerson: order.courier.map(OrderDeliveryPerson.init),
            timeline: order.timeline.map(OrderTimelineEvent.init),
            comments: order.comments.map {
                OrderDetailComment(
                    id: $0.id, author: OrderActorEnum(rawValue: $0.author) ?? .system, message: $0.message,
                    timestamp: $0.timestampMillis.map(Date.init(millis:)) ?? Date())
            },
            branchId: branch.id,
            branchName: branch.name,
            branchAddress: branch.address,
            branchPhone: branch.phone,
            branchImageUrl: branch.imageUrl,
            branchCoordinates: branch.location?.coordinate,
            transferAccounts: branch.accounts.map {
                OrderTransferAccount(
                    cardNumber: $0.cardNumber, confirmPhone: $0.confirmPhone,
                    cardHolderName: $0.cardHolderName ?? "", pagoQr: $0.pagoQr)
            },
            transferPhones: branch.phone.isEmpty ? [] : [OrderTransferPhone(phone: branch.phone)],
            businessId: order.business.id,
            businessName: order.business.name,
            businessImageUrl: order.business.imageUrl
        )
    }
}
