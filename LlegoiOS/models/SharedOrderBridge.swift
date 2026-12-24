import CoreLocation
import ExportedKotlinPackages
import LlegoShared
import SwiftUI

// Puente entre la lógica de pedidos de LlegoShared (Kotlin) y SwiftUI.
// Los tipos y reglas viven en `LlegoShared/shared/.../orders`; aquí solo quedan los alias para no
// arrastrar `ExportedKotlinPackages.cu.llego.shared.orders` por toda la app, el texto del backend
// (`apiValue`) y la presentación (color e icono), que no se comparten con Android.

typealias OrderStatusEnum = ExportedKotlinPackages.cu.llego.shared.orders.OrderStatus
typealias PaymentStatusEnum = ExportedKotlinPackages.cu.llego.shared.orders.PaymentStatus

// Enums sin datos asociados: los casos son inmutables, así que se pueden compartir entre hilos.
extension OrderStatusEnum: @retroactive @unchecked Sendable {}
extension PaymentStatusEnum: @retroactive @unchecked Sendable {}

// MARK: - Texto del backend

extension OrderStatusEnum {
    /// Cualquier valor que esta versión no conozca cae en `.unknown`.
    init(apiValue: String?) {
        self = Companion.shared.fromApi(raw: apiValue)
    }

    static func steps(isPickup: Bool) -> [String] { Companion.shared.steps(isPickup: isPickup) }

    static func customerFacing(
        status: OrderStatusEnum, visible: OrderStatusEnum, isPickup: Bool
    ) -> OrderStatusEnum {
        Companion.shared.customerFacing(status: status, visible: visible, isPickup: isPickup)
    }
}

extension OrderStatusEnum: @retroactive Codable {
    public init(from decoder: Decoder) throws {
        self.init(apiValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(apiValue)
    }
}

extension PaymentStatusEnum {
    /// Cualquier valor que esta versión no conozca cae en `.unknown`.
    init(apiValue: String?) { self = Companion.shared.fromApi(raw: apiValue) }
}

extension PaymentStatusEnum: @retroactive Codable {
    public init(from decoder: Decoder) throws {
        self.init(apiValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(apiValue)
    }
}

// MARK: - Presentación (solo iOS)

extension OrderStatusEnum {
    /// Naranja = le toca al cliente, azul = esperando a otro, rojo = malas noticias.
    var color: Color {
        switch self {
        case .pendingPayment, .modifiedByStore: return .orange
        case .pendingAcceptance, .awaitingDeliveryAcceptance, .paymentInProgress: return .blue
        case .rejectedByStore, .cancelled: return .red
        case .accepted: return .indigo
        case .preparing: return .purple
        case .readyForPickup, .onTheWay: return .teal
        case .delivered: return .green
        default: return .gray
        }
    }

    var icon: String {
        switch self {
        case .awaitingDeliveryAcceptance: return "person.crop.circle.badge.clock"
        case .pendingPayment: return "creditcard.circle.fill"
        case .paymentInProgress: return "clock.badge.checkmark"
        case .pendingAcceptance: return "hourglass"
        case .modifiedByStore: return "square.and.pencil"
        case .rejectedByStore: return "xmark.shield.fill"
        case .accepted: return "checkmark.circle.fill"
        case .preparing: return "timer.circle.fill"
        case .readyForPickup: return "bag.circle.fill"
        case .onTheWay: return "bicycle.circle.fill"
        case .delivered: return "checkmark.seal.fill"
        case .cancelled: return "xmark.circle.fill"
        default: return "questionmark.circle.fill"
        }
    }
}

// MARK: - Permisos

/// Mantiene la API estática de siempre sobre `OrderPermissionPolicy` de LlegoShared.
enum OrderPermissionPolicy {
    private static var shared: ExportedKotlinPackages.cu.llego.shared.orders.OrderPermissionPolicy {
        ExportedKotlinPackages.cu.llego.shared.orders.OrderPermissionPolicy.shared
    }

    static func canAcceptModifications(status: OrderStatusEnum) -> Bool {
        shared.canAcceptModifications(status: status)
    }

    static func canShowTracking(status: OrderStatusEnum) -> Bool {
        shared.canShowTracking(status: status)
    }

    static func shouldShowDeadline(status: OrderStatusEnum) -> Bool {
        shared.shouldShowDeadline(status: status)
    }

    static func isAwaitingCustomerPayment(status: OrderStatusEnum, paymentStatus: PaymentStatusEnum) -> Bool {
        shared.isAwaitingCustomerPayment(status: status, paymentStatus: paymentStatus)
    }

    static func canInitiateInAppPayment(
        status: OrderStatusEnum, paymentStatus: PaymentStatusEnum, paymentMethodType: String?
    ) -> Bool {
        shared.canInitiateInAppPayment(
            status: status, paymentStatus: paymentStatus, paymentMethodType: paymentMethodType)
    }
}

// MARK: - Conversión de tipos de pedido

extension Date {
    /// LlegoShared entrega las fechas en milisegundos desde epoch (UTC).
    init(millis: Int64) { self.init(timeIntervalSince1970: Double(millis) / 1000) }
}

extension ExportedKotlinPackages.cu.llego.shared.orders.GeoPoint {
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}

extension FulfillmentMode {
    /// Un modo desconocido se trata como envío.
    init(apiValue: String) { self = FulfillmentMode(rawValue: apiValue.uppercased()) ?? .delivery }
}

extension OrderDeliveryPerson {
    init(_ courier: ExportedKotlinPackages.cu.llego.shared.orders.OrderCourier) {
        self.init(
            id: courier.id, name: courier.name, phone: courier.phone, rating: courier.rating,
            vehicleType: courier.vehicleType, vehiclePlate: courier.vehiclePlate,
            profileImageUrl: courier.profileImageUrl, isOnline: courier.isOnline,
            currentLocation: courier.location?.coordinate)
    }
}

extension OrderTimelineEvent {
    init(_ event: ExportedKotlinPackages.cu.llego.shared.orders.OrderEvent) {
        self.init(
            status: event.status, timestamp: event.timestampMillis.map(Date.init(millis:)) ?? Date(),
            message: event.message, actor: OrderActorEnum(rawValue: event.actor) ?? .system)
    }
}
