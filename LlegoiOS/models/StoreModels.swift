import ExportedKotlinPackages
import LlegoShared
import SwiftUI

func firstNonEmptyURL(_ candidates: String?...) -> String? {
    candidates.first { candidate in
        guard let candidate else { return false }
        return !candidate.isEmpty
    } ?? nil
}

func avatarSmallURL(low: String?, original: String?, high: String?) -> String? {
    firstNonEmptyURL(low, original, high)
}

func avatarLargeURL(low: String?, original: String?, high: String?) -> String? {
    firstNonEmptyURL(high, original, low)
}

func coverFastURL(low: String?, original: String?, high: String?) -> String? {
    firstNonEmptyURL(low, original, high)
}

func coverBestURL(low: String?, original: String?, high: String?) -> String? {
    firstNonEmptyURL(high, original, low)
}

// MARK: - Store Model (UI compatibility layer)
struct Store: Identifiable {
    let id: String
    let name: String
    let etaMinutes: Int
    let logoUrl: String
    let bannerUrl: String
    let address: String?
    let rating: Double?

    init(
        id: String, name: String, etaMinutes: Int, logoUrl: String, bannerUrl: String,
        address: String? = nil, rating: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.etaMinutes = etaMinutes
        self.logoUrl = logoUrl
        self.bannerUrl = bannerUrl
        self.address = address
        self.rating = rating
    }

    // Convenience initializer for backward compatibility with default values
    init(
        id: String, name: String, address: String, etaMinutes: Int = 30, logoUrl: String = "",
        bannerUrl: String = "", rating: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.etaMinutes = etaMinutes
        self.logoUrl = logoUrl
        self.bannerUrl = bannerUrl
        self.address = address
        self.rating = rating
    }
}

// MARK: - Store Card Size
enum StoreCardSize {
    case medium
    case expanded
}

// MARK: - GraphQL Store Models

// Model to represent GraphQL Coordinates
struct CoordinatesGraphQL: Sendable {
    let type: String
    let coordinates: [Double]

    var latitude: Double {
        coordinates.count > 1 ? coordinates[1] : 0
    }

    var longitude: Double {
        coordinates.count > 0 ? coordinates[0] : 0
    }
}

// Model to represent GraphQL Branch (simplified, for lists)
struct BranchGraphQL: Identifiable, Sendable {
    let id: String
    let businessId: String
    let name: String
    let description: String?
    let address: String
    let coordinates: CoordinatesGraphQL
    let phone: String
    let status: String
    let avatarUrl: String?
    let avatarUrlBaja: String?
    let avatarUrlAlta: String?
    let coverUrl: String?
    let coverUrlBaja: String?
    let coverUrlAlta: String?
    let deliveryRadius: Double?
    let facilities: [String]?
    let createdAt: String
    let schedule: BranchSchedule?
    let products: [BranchProductGraphQL]  // Productos anidados (opcional, puede estar vacío)
    let catalogOnly: Bool
    /// La sucursal pausó la recepción de pedidos desde la app de negocios
    /// (`acceptingOrders` del backend). Por defecto true: si el dato no viene
    /// (caché antigua, modo offline) no se bloquea nada; el backend decide.
    let acceptingOrders: Bool

    init(
        id: String, businessId: String, name: String, description: String? = nil, address: String,
        coordinates: CoordinatesGraphQL, phone: String, status: String, avatarUrl: String?,
        avatarUrlBaja: String? = nil, avatarUrlAlta: String? = nil, coverUrl: String?,
        coverUrlBaja: String? = nil, coverUrlAlta: String? = nil, deliveryRadius: Double?,
        facilities: [String]?, createdAt: String,
        schedule: BranchSchedule? = nil,
        products: [BranchProductGraphQL] = [],
        catalogOnly: Bool = false,
        acceptingOrders: Bool = true
    ) {
        self.id = id
        self.businessId = businessId
        self.name = name
        self.description = description
        self.address = address
        self.coordinates = coordinates
        self.phone = phone
        self.status = status
        self.avatarUrl = avatarUrl
        self.avatarUrlBaja = avatarUrlBaja
        self.avatarUrlAlta = avatarUrlAlta
        self.coverUrl = coverUrl
        self.coverUrlBaja = coverUrlBaja
        self.coverUrlAlta = coverUrlAlta
        self.deliveryRadius = deliveryRadius
        self.facilities = facilities
        self.createdAt = createdAt
        self.schedule = schedule
        self.products = products
        self.catalogOnly = catalogOnly
        self.acceptingOrders = acceptingOrders
    }

    var preferredAvatarSmallUrl: String? {
        avatarSmallURL(low: avatarUrlBaja, original: avatarUrl, high: avatarUrlAlta)
    }

    var preferredAvatarLargeUrl: String? {
        avatarLargeURL(low: avatarUrlBaja, original: avatarUrl, high: avatarUrlAlta)
    }

    var preferredCoverFastUrl: String? {
        coverFastURL(low: coverUrlBaja, original: coverUrl, high: coverUrlAlta)
    }

    var preferredCoverBestUrl: String? {
        coverBestURL(low: coverUrlBaja, original: coverUrl, high: coverUrlAlta)
    }
}

// Model to represent a product nested in a branch (lightweight)
struct BranchProductGraphQL: Identifiable, Sendable {
    let id: String
    let name: String
    let price: Double
    let currency: String
    let imageUrl: String
}

// MARK: - Desde LlegoShared

extension CoordinatesGraphQL {
    init(shared location: ExportedKotlinPackages.cu.llego.shared.orders.GeoPoint?) {
        self.init(type: "Point", coordinates: location.map { [$0.longitude, $0.latitude] } ?? [])
    }
}

extension BranchGraphQL {
    init(shared branch: ExportedKotlinPackages.cu.llego.shared.catalog.Branch) {
        self.init(
            id: branch.id, businessId: branch.businessId, name: branch.name, address: branch.address ?? "",
            coordinates: CoordinatesGraphQL(shared: branch.location), phone: branch.phone,
            status: branch.status ?? "",
            avatarUrl: branch.avatarUrl, avatarUrlBaja: branch.avatarUrlBaja, avatarUrlAlta: branch.avatarUrlAlta,
            coverUrl: branch.coverUrl, coverUrlBaja: branch.coverUrlBaja, coverUrlAlta: branch.coverUrlAlta,
            deliveryRadius: branch.deliveryRadius, facilities: nil, createdAt: "",
            schedule: branch.schedule.map(BranchSchedule.init(shared:)),
            products: branch.products.map {
                BranchProductGraphQL(
                    id: $0.id, name: $0.name, price: $0.price, currency: $0.currency, imageUrl: $0.imageUrl)
            },
            catalogOnly: branch.catalogOnly, acceptingOrders: branch.acceptingOrders)
    }
}

// MARK: - Story Models
struct StoryData: Identifiable {
    let id: String
    let store: Store
    let items: [StoryItem]
    var currentIndex: Int = 0
    var isViewed: Bool = false
    var isLiked: Bool = false

    mutating func nextItem() -> Bool {
        if currentIndex < items.count - 1 {
            currentIndex += 1
            return true
        }
        return false
    }

    mutating func previousItem() -> Bool {
        if currentIndex > 0 {
            currentIndex -= 1
            return true
        }
        return false
    }

    var currentItem: StoryItem {
        items[currentIndex]
    }
}

struct StoryItem: Identifiable {
    let id: String
    let mediaUrl: String
    let mediaType: StoryMediaType
    let duration: TimeInterval  // En segundos
    let timestamp: Date

    init(
        id: String = UUID().uuidString, mediaUrl: String, mediaType: StoryMediaType,
        duration: TimeInterval = 5.0, timestamp: Date = Date()
    ) {
        self.id = id
        self.mediaUrl = mediaUrl
        self.mediaType = mediaType
        self.duration = duration
        self.timestamp = timestamp
    }
}

enum StoryMediaType {
    case image
    case video
}

// MARK: - Product Variants

struct VariantOption: Identifiable, Sendable, Hashable, Codable {
    let id: String?
    let name: String
    let priceAdjustment: Decimal

    init(id: String?, name: String, priceAdjustment: Decimal) {
        self.id = id
        self.name = name
        self.priceAdjustment = priceAdjustment
    }
}

struct VariantList: Identifiable, Sendable, Hashable, Codable {
    let id: String
    let name: String
    let description: String?
    let options: [VariantOption]
}

struct SelectedVariantOption: Sendable, Hashable, Codable {
    let listId: String
    let listName: String
    let optionId: String?
    let optionName: String
    let priceAdjustment: Decimal
}

func computeFinalUnitPrice(base: Decimal, selected: [SelectedVariantOption]) -> Decimal {
    selected.reduce(base) { partial, option in
        partial + option.priceAdjustment
    }
}
