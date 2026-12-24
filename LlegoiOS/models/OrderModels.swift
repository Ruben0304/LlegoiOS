import SwiftUI
import ExportedKotlinPackages
import LlegoShared

// MARK: - Order Currency Formatting

func orderCurrencySymbol(for currency: String) -> String {
    switch currency.uppercased() {
    case "USD":
        return "$"
    case "CUP":
        return "CUP"
    default:
        return currency
    }
}

func formatOrderAmount(_ amount: Double, currency: String) -> String {
    String(format: "\(orderCurrencySymbol(for: currency)) %.2f", amount)
}

// MARK: - Order Time Formatting

enum OrderTimeFormatting {
    static let havana = TimeZone(identifier: "America/Havana") ?? .current

    /// "4:32 min" o "1 h 05 min". Nil si el plazo ya venció.
    static func remaining(until deadline: Date, now: Date) -> String? {
        // El formato vive en LlegoShared (`OrderTimeFormatting`), con tests en Kotlin.
        ExportedKotlinPackages.cu.llego.shared.orders.OrderTimeFormatting.shared
            .remaining(seconds: Int64(deadline.timeIntervalSince(now)))
    }

    /// Hora local de Cuba, p. ej. "14:30".
    static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = havana
        formatter.locale = Locale(identifier: "es")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    /// "hoy a las 14:30", "mañana a las 9:00" o "vie 26 sep a las 9:00".
    static func scheduled(_ date: Date, now: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = havana
        let day: String
        if calendar.isDate(date, inSameDayAs: now) {
            day = "hoy"
        } else if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
            calendar.isDate(date, inSameDayAs: tomorrow)
        {
            day = "mañana"
        } else {
            let formatter = DateFormatter()
            formatter.timeZone = havana
            formatter.locale = Locale(identifier: "es")
            formatter.dateFormat = "EEE d MMM"
            day = formatter.string(from: date)
        }
        return "\(day) a las \(time(date))"
    }
}

// MARK: - Discount Type Enum
enum DiscountTypeEnum: String, Codable {
    case premium = "PREMIUM"
    case level = "LEVEL"
    case promo = "PROMO"
}

// MARK: - Order Actor Enum
enum OrderActorEnum: String, Codable {
    case customer = "CUSTOMER"
    case business = "BUSINESS"
    case system = "SYSTEM"
    case delivery = "DELIVERY"
}

// MARK: - Recent Order Model (for list view)
struct RecentOrder: Identifiable {
    let id: String
    let orderNumber: String
    let storeName: String
    let storeImageUrl: String?
    let date: Date
    let total: Double
    let currency: String
    let customerVisibleStatus: OrderStatusEnum
    let status: OrderStatusEnum
    let deadlineAt: Date?
    let paymentStatus: PaymentStatusEnum
    let itemCount: Int
    let items: [OrderListItem]
    let fulfillmentMode: FulfillmentMode?

    var formattedTotal: String {
        formatOrderAmount(total, currency: currency)
    }

    var formattedDate: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        formatter.locale = Locale(identifier: "es")
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    var isPickup: Bool { fulfillmentMode == .pickup }

    var displayStatus: OrderStatusEnum {
        .customerFacing(status: status, visible: customerVisibleStatus, isPickup: isPickup)
    }
}

struct OrderListItem: Identifiable {
    let id: String
    let name: String
    let quantity: Int
    let imageUrl: String?
}

// MARK: - Sample Data (for previews)
let sampleRecentOrders: [RecentOrder] = [
    RecentOrder(
        id: "1",
        orderNumber: "ORD-2026-001234",
        storeName: "Cafe Habana",
        storeImageUrl: nil,
        date: Date().addingTimeInterval(-720),
        total: 12.50,
        currency: "USD",
        customerVisibleStatus: .pendingAcceptance,
        status: .pendingAcceptance,
        deadlineAt: nil,
        paymentStatus: .pending,
        itemCount: 3,
        items: [],
        fulfillmentMode: nil
    ),
    RecentOrder(
        id: "2",
        orderNumber: "ORD-2026-001233",
        storeName: "Pizzeria Roma",
        storeImageUrl: nil,
        date: Date().addingTimeInterval(-86400),
        total: 22.80,
        currency: "USD",
        customerVisibleStatus: .onTheWay,
        status: .onTheWay,
        deadlineAt: nil,
        paymentStatus: .completed,
        itemCount: 2,
        items: [],
        fulfillmentMode: nil
    ),
    RecentOrder(
        id: "3",
        orderNumber: "ORD-2026-001232",
        storeName: "Sushi House",
        storeImageUrl: nil,
        date: Date().addingTimeInterval(-172800),
        total: 18.20,
        currency: "USD",
        customerVisibleStatus: .cancelled,
        status: .cancelled,
        deadlineAt: nil,
        paymentStatus: .failed,
        itemCount: 4,
        items: [],
        fulfillmentMode: nil
    ),
]
