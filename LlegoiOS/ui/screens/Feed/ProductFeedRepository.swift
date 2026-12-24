import ExportedKotlinPackages
import Foundation
import LlegoShared

// MARK: - Feed Data Models

struct FeedCategory: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let icon: String
    let isAll: Bool
    let isFeatured: Bool

    init(id: String, name: String, icon: String, isAll: Bool = false, isFeatured: Bool = false) {
        self.id = id
        self.name = name
        self.icon = icon
        self.isAll = isAll
        self.isFeatured = isFeatured
    }
}

struct FeedStore: Identifiable, Hashable, Sendable {
    let id: String
    let businessId: String
    let name: String
    let avatarUrl: String?
    let avatarUrlBaja: String?
    let avatarUrlAlta: String?
    let coverUrl: String?
    let coverUrlBaja: String?
    let coverUrlAlta: String?
    let address: String?
    let distanceKm: Double?

    var preferredAvatarSmallUrl: String? {
        avatarSmallURL(low: avatarUrlBaja, original: avatarUrl, high: avatarUrlAlta)
    }

    var preferredCoverFastUrl: String? {
        coverFastURL(low: coverUrlBaja, original: coverUrl, high: coverUrlAlta)
    }
}

struct FeedProduct: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let price: Double
    let currency: String
    let imageUrlBaja: String
    let imageUrlMedia: String
    let distanceKm: Double?
    let branchId: String
    let branchName: String
    let branchAvatarUrl: String?
    let branchAddress: String?
    let branchTipos: [String]
    let businessName: String
    let categoryId: String?
    let categoryName: String?
    let availability: Bool
    let score: Double
    let productDescription: String

    var formattedPrice: String {
        let symbol: String
        switch currency.uppercased() {
        case "USD": symbol = "$"
        case "EUR": symbol = "€"
        case "CUP": symbol = "CUP"
        default: symbol = currency
        }
        return String(format: "\(symbol)%.2f", price)
    }

    var formattedDistance: String? {
        guard let distance = distanceKm else { return nil }
        if distance < 1 {
            return String(format: "%.0f m", distance * 1000)
        }
        return String(format: "%.1f km", distance)
    }

    // Convenience init for backward compatibility (old code paths)
    init(
        id: String, name: String, price: Double, currency: String, imageUrlBaja: String,
        imageUrlMedia: String = "", distanceKm: Double?, branchId: String, branchName: String,
        branchAvatarUrl: String?, businessName: String, categoryId: String?, categoryName: String?
    ) {
        self.id = id
        self.name = name
        self.price = price
        self.currency = currency
        self.imageUrlBaja = imageUrlBaja
        self.imageUrlMedia = imageUrlMedia
        self.distanceKm = distanceKm
        self.branchId = branchId
        self.branchName = branchName
        self.branchAvatarUrl = branchAvatarUrl
        self.branchAddress = nil
        self.branchTipos = []
        self.businessName = businessName
        self.categoryId = categoryId
        self.categoryName = categoryName
        self.availability = true
        self.score = 0
        self.productDescription = ""
    }

    // Full init with all new fields
    init(
        id: String, name: String, price: Double, currency: String, imageUrlBaja: String,
        imageUrlMedia: String, distanceKm: Double?, branchId: String, branchName: String,
        branchAvatarUrl: String?, branchAddress: String?, branchTipos: [String],
        businessName: String, categoryId: String?, categoryName: String?, availability: Bool,
        score: Double, productDescription: String
    ) {
        self.id = id
        self.name = name
        self.price = price
        self.currency = currency
        self.imageUrlBaja = imageUrlBaja
        self.imageUrlMedia = imageUrlMedia
        self.distanceKm = distanceKm
        self.branchId = branchId
        self.branchName = branchName
        self.branchAvatarUrl = branchAvatarUrl
        self.branchAddress = branchAddress
        self.branchTipos = branchTipos
        self.businessName = businessName
        self.categoryId = categoryId
        self.categoryName = categoryName
        self.availability = availability
        self.score = score
        self.productDescription = productDescription
    }
}

// MARK: - Feed Section Model

/// Represents a section in the feed with its products
/// Tappable banner carried by the `promo` section. When present, the section
/// has no products — the client renders the banner instead.
struct FeedPromoBanner: Hashable, Sendable {
    let imageUrl: String
    let title: String?
    let subtitle: String?
    let action: String
}

/// Banner promocional 16:9 creado por Llego desde el panel admin
/// (`platformBanners`). Global: no depende de la categoría ni del tipo de negocio.
struct FeedPlatformBanner: Identifiable, Hashable, Sendable {
    let id: String
    /// Ruta estable del objeto en storage. La `imageUrl` es firmada y cambia en
    /// cada fetch, así que la ruta es lo que identifica de verdad la imagen.
    let imagePath: String
    let imageUrl: String
    let title: String?
    /// URL externa al tocar (wa.me o link). Nil si no hay acción externa.
    let actionUrl: String?
    /// Tienda a abrir al tocar; tiene prioridad sobre `actionUrl`.
    let branchId: String?
}

struct FeedSection: Identifiable, Hashable, Sendable {
    let id: String  // sectionId
    let sectionId: String
    let title: String
    let description: String?
    let products: [FeedProduct]
    let totalCount: Int
    /// Non-nil only for banner sections (`promo`), which carry no products.
    let banner: FeedPromoBanner?
    /// Position pinned from the admin panel, or nil when the feed algorithm
    /// places this section. Pinned sections render above the whole feed —
    /// ahead of the "Para Ti" carousel, stores, combos and "Pide de nuevo".
    let orden: Int?

    init(
        sectionId: String, title: String, description: String?, products: [FeedProduct],
        totalCount: Int, banner: FeedPromoBanner? = nil, orden: Int? = nil
    ) {
        self.id = sectionId
        self.sectionId = sectionId
        self.title = title
        self.description = description
        self.products = products
        self.totalCount = totalCount
        self.banner = banner
        self.orden = orden
    }
}

// MARK: - Section Type Enum

/// Known section types from the backend
enum FeedSectionType: String {
    case paraTi = "para_ti"
    case popularesCerca = "populares_cerca"
    case trending = "trending"
    case basadoBusquedas = "basado_busquedas"
    case nuevosLugaresFavoritos = "nuevos_lugares_favoritos"
    case masFavoriteados = "mas_favoriteados"
    case cercaTi = "cerca_ti"
    case tePodriagustar = "te_podria_gustar"
    case horaDelDia = "hora_del_dia"
    case recomendadoQdrant = "recomendado_qdrant"
    case unknown

    init(rawValue: String) {
        switch rawValue {
        case "para_ti": self = .paraTi
        case "populares_cerca": self = .popularesCerca
        case "trending": self = .trending
        case "basado_busquedas": self = .basadoBusquedas
        case "nuevos_lugares_favoritos": self = .nuevosLugaresFavoritos
        case "mas_favoriteados": self = .masFavoriteados
        case "cerca_ti": self = .cercaTi
        case "te_podria_gustar": self = .tePodriagustar
        case "hora_del_dia": self = .horaDelDia
        case "recomendado_qdrant": self = .recomendadoQdrant
        default: self = .unknown
        }
    }
}

// MARK: - Feed Response

struct FeedResponse: Sendable {
    let sections: [FeedSection]
    let sectionDiagnostics: [FeedSectionDiagnostic]
    let hasMore: Bool
    let explorarHasMore: Bool
    // Paid creative sections (Destacados / Ofertas). Default keeps secondary
    // fetch constructors (pagination / explorar) source-compatible.
    let creativeSections: [FeedCreativeSection]

    init(
        sections: [FeedSection],
        sectionDiagnostics: [FeedSectionDiagnostic],
        hasMore: Bool,
        explorarHasMore: Bool,
        creativeSections: [FeedCreativeSection] = []
    ) {
        self.sections = sections
        self.sectionDiagnostics = sectionDiagnostics
        self.hasMore = hasMore
        self.explorarHasMore = explorarHasMore
        self.creativeSections = creativeSections
    }
}

struct FeedSectionDiagnostic: Sendable {
    let sectionId: String
    let title: String
    let status: String
    let reason: String?
    let totalBeforeDedup: Int?
    let totalAfterDedup: Int?
}

// MARK: - Reorder Item Model

struct ReorderItem: Identifiable, Sendable {
    let id: String
    let productId: String
    let name: String
    let imageUrl: String?
    let branchId: String
    let branchName: String
    let orderNumber: String
}

// MARK: - Feed Combo Model

struct FeedCombo: Identifiable, Hashable, Sendable {
    let id: String
    let branchId: String
    let name: String
    let description: String
    let imageUrl: String?
    let currency: String
    let discountType: String
    let discountValue: Double
    let finalPrice: Double
    let savings: Double
    let startingFinalPrice: Double?
    let startingSavings: Double?
    let branchName: String
    let branchLogoUrl: String?
    let representativeImageUrls: [String]
    let slotCount: Int
    let giftOptionsCount: Int
    let hasFreeSlots: Bool

    func toCombo() -> Combo {
        Combo(
            id: id,
            name: name,
            description: description,
            imageUrl: imageUrl,
            shop: branchName,
            shopLogoUrl: branchLogoUrl ?? "",
            finalPrice: finalPrice,
            savings: savings,
            startingFinalPrice: startingFinalPrice,
            startingSavings: startingSavings,
            currency: currency,
            discountType: discountType,
            discountValue: discountValue,
            slotCount: slotCount,
            giftOptionsCount: giftOptionsCount,
            hasFreeSlots: hasFreeSlots,
            representativeImageUrls: representativeImageUrls
        )
    }
}

// MARK: - Repository

/// Feed principal. Las peticiones viven en LlegoShared (`FeedApi`); aquí solo se adaptan a los modelos de UI.
@MainActor
class ProductFeedRepository {
    private typealias Api = ExportedKotlinPackages.cu.llego.shared.api.FeedApi

    // Request all known feed sections explicitly.
    private let allSections = [
        FeedSectionType.paraTi.rawValue,
        FeedSectionType.popularesCerca.rawValue,
        FeedSectionType.trending.rawValue,
        FeedSectionType.basadoBusquedas.rawValue,
        FeedSectionType.nuevosLugaresFavoritos.rawValue,
        FeedSectionType.masFavoriteados.rawValue,
        FeedSectionType.cercaTi.rawValue,
        FeedSectionType.tePodriagustar.rawValue,
        FeedSectionType.horaDelDia.rawValue,
    ]

    private var branchType: String { BranchTypeManager.shared.selectedType.rawValue }

    /// Fetch complete feed data (feed sections, categories, stores, tutorials, combos) in a single GraphQL query
    func fetchCompleteFeed(first: Int = 10, page: Int = 0, radiusKm: Double? = nil, categoryId: String? = nil)
        async -> Result<(FeedResponse, [FeedCategory], [FeedStore], [Tutorial], [FeedCombo]), Error>
    {
        do {
            let outcome = try await SharedApi.optionallyAuthenticated { jwt, tokenType in
                try await Api.shared.fetchCompleteFeed(
                    accessToken: jwt, tokenType: tokenType, first: Int32(first), page: Int32(page),
                    sections: allSections, branchType: branchType, radiusKm: radiusKm, categoryId: categoryId,
                    filterCombosByBranchType: false)
            }
            let categories = [FeedCategory(id: "all", name: "Todos", icon: "square.grid.2x2", isAll: true)]
                + outcome.categories.map { FeedCategory(id: $0.id, name: $0.name, icon: $0.iconIos ?? "") }
            let tutorials = outcome.tutorials.map {
                Tutorial(
                    id: $0.id, title: $0.title, description: $0.details, duration: $0.duration,
                    thumbnailUrl: $0.thumbnailUrl, videoUrl: $0.videoUrl, category: $0.category)
            }
            return .success((
                try FeedResponse(shared: outcome.feed), categories, outcome.stores.map(FeedStore.init(shared:)),
                tutorials, outcome.combos.map(FeedCombo.init(shared:))
            ))
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Pagination

    /// Fetch only feed sections for page N (no categories/stores/tutorials/combos).
    /// Used for infinite scroll after the initial complete feed load.
    func fetchMoreFeedSections(page: Int, categoryId: String? = nil) async -> Result<FeedResponse, Error> {
        await fetchSections(first: 10, page: page, explorarPage: 0, sections: allSections, categoryId: categoryId)
    }

    /// Fetch the next page of the "Explora otras opciones" section.
    /// Passes sections=["explorar"] so only the catch-all section is generated on the backend.
    func fetchMoreExplorar(page: Int, categoryId: String? = nil) async -> Result<([FeedProduct], Bool), Error> {
        await fetchSections(first: 20, page: 0, explorarPage: page, sections: ["explorar"], categoryId: categoryId)
            .map { feed in
                (feed.sections.first { $0.sectionId == "explorar" }?.products ?? [], feed.explorarHasMore)
            }
    }

    private func fetchSections(
        first: Int32, page: Int, explorarPage: Int, sections: [String], categoryId: String?
    ) async -> Result<FeedResponse, Error> {
        do {
            let outcome = try await SharedApi.optionallyAuthenticated { jwt, tokenType in
                try await Api.shared.fetchSections(
                    accessToken: jwt, tokenType: tokenType, first: first, page: Int32(page),
                    explorarPage: Int32(explorarPage), sections: sections, branchType: branchType,
                    categoryId: categoryId)
            }
            return .success(try FeedResponse(shared: outcome.feed))
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Reorder Items ("Pide de nuevo")

    /// Products from the latest orders for the "Pide de nuevo" section. Nunca falla.
    func fetchRecentOrderItems(jwt: String) async -> [ReorderItem] {
        let outcome = try? await SharedApi.run(jwt: jwt) { tokenType in
            try await ExportedKotlinPackages.cu.llego.shared.api.OrdersApi.shared.fetchMyOrders(
                accessToken: jwt, tokenType: tokenType, status: nil, limit: 5, offset: 0)
        }
        var seenProductIds = Set<String>()
        let items = (outcome?.orders ?? []).flatMap { order in
            order.items.filter { seenProductIds.insert($0.id).inserted }.map { item in
                ReorderItem(
                    id: "\(order.orderNumber)_\(item.id)",
                    productId: item.id,
                    name: item.name,
                    imageUrl: item.imageUrl,
                    branchId: order.branchId,
                    branchName: order.storeName,
                    orderNumber: order.orderNumber
                )
            }
        }
        return Array(items.prefix(10))
    }

    // MARK: - Platform Banners

    /// Banners promocionales activos para el carrusel del feed.
    /// Nunca falla: ante cualquier error devuelve `[]` para no romper el feed.
    func fetchPlatformBanners() async -> [FeedPlatformBanner] {
        let outcome = try? await SharedApi.optionallyAuthenticated { jwt, tokenType in
            try await Api.shared.fetchPlatformBanners(accessToken: jwt, tokenType: tokenType)
        }
        return (outcome?.banners ?? []).map {
            FeedPlatformBanner(
                id: $0.id, imagePath: $0.imagePath, imageUrl: $0.imageUrl, title: $0.title,
                actionUrl: $0.actionUrl, branchId: $0.branchId)
        }
    }

    // MARK: - More products

    /// Nunca falla: ante un error devuelve una página vacía.
    @available(*, deprecated, message: "Use fetchCompleteFeed() with pagination parameters instead")
    func fetchMoreProducts(after cursor: String, radiusKm: Double? = nil, categoryId: String? = nil)
        async -> Result<([FeedProduct], PageInfo), Error>
    {
        let page = try? await SharedApi.optionallyAuthenticated { jwt, tokenType in
            try await ExportedKotlinPackages.cu.llego.shared.api.ProductsApi.shared.fetchProducts(
                accessToken: jwt, tokenType: tokenType, first: 10, after: cursor, branchId: nil,
                categoryId: categoryId, availableOnly: true, branchType: branchType, radiusKm: radiusKm,
                cacheFallback: false)
        }
        let products = (page?.products ?? []).map { product in
            FeedProduct(
                id: product.id,
                name: product.name,
                price: product.price,
                currency: product.currency,
                imageUrlBaja: product.imageUrl,
                distanceKm: product.distanceKm,
                branchId: product.branchId,
                branchName: product.business?.name ?? "",
                branchAvatarUrl: product.business?.avatarUrl,
                businessName: product.business?.name ?? "Tienda",
                categoryId: product.categoryId,
                categoryName: product.categoryName
            )
        }
        return .success((products, PageInfo(shared: page?.pageInfo)))
    }
}

// MARK: - Desde LlegoShared

private typealias Shared = ExportedKotlinPackages.cu.llego.shared.catalog

extension FeedResponse {
    fileprivate init(shared feed: Shared.Feed?) throws {
        // Sin error siempre hay feed: lo garantiza FeedApi.
        guard let feed else {
            throw NSError(domain: "GraphQL", code: -1, userInfo: [NSLocalizedDescriptionKey: "No data returned"])
        }
        self.init(
            sections: feed.sections.map(FeedSection.init(shared:)),
            sectionDiagnostics: feed.diagnostics.map {
                FeedSectionDiagnostic(
                    sectionId: $0.sectionId, title: $0.title, status: $0.status, reason: $0.reason,
                    totalBeforeDedup: $0.totalBeforeDedup.map(Int.init),
                    totalAfterDedup: $0.totalAfterDedup.map(Int.init))
            },
            hasMore: feed.hasMore,
            explorarHasMore: feed.explorarHasMore,
            creativeSections: feed.creativeSections.map { section in
                FeedCreativeSection(
                    id: section.sectionId, sectionId: section.sectionId, title: section.title,
                    items: section.items.map {
                        FeedCreativeItem(
                            id: $0.campaignId, campaignId: $0.campaignId, branchId: $0.branchId,
                            businessId: $0.businessId, placement: $0.placement, imageUrl: $0.imageUrl,
                            ctaDeeplink: $0.ctaDeeplink)
                    })
            }
        )
    }
}

extension FeedSection {
    fileprivate init(shared section: Shared.FeedSection) {
        self.init(
            sectionId: section.sectionId,
            title: section.title,
            description: section.details,
            products: section.products.map(FeedProduct.init(shared:)),
            totalCount: Int(section.totalCount),
            banner: section.banner.map {
                FeedPromoBanner(imageUrl: $0.imageUrl, title: $0.title, subtitle: $0.subtitle, action: $0.action)
            },
            orden: section.orden.map(Int.init)
        )
    }
}

extension FeedProduct {
    fileprivate init(shared product: Shared.FeedProduct) {
        self.init(
            id: product.id,
            name: product.name,
            price: product.price,
            currency: product.currency,
            imageUrlBaja: product.imageUrlBaja,
            imageUrlMedia: product.imageUrlMedia,
            distanceKm: nil,
            branchId: product.branchId,
            branchName: product.branchName ?? "",
            branchAvatarUrl: nil,
            branchAddress: product.branchAddress,
            branchTipos: product.branchTypes,
            businessName: product.branchName ?? "",
            categoryId: product.categoryId,
            categoryName: product.categoryName,
            availability: product.available,
            score: product.score,
            productDescription: product.details
        )
    }
}

extension FeedStore {
    fileprivate init(shared store: Shared.FeedStore) {
        self.init(
            id: store.id,
            businessId: store.businessId,
            name: store.name,
            avatarUrl: store.avatarUrl,
            avatarUrlBaja: store.avatarUrlBaja,
            avatarUrlAlta: store.avatarUrlAlta,
            coverUrl: store.coverUrl,
            coverUrlBaja: store.coverUrlBaja,
            coverUrlAlta: store.coverUrlAlta,
            address: store.address,
            distanceKm: store.distanceKm
        )
    }
}

extension FeedCombo {
    fileprivate init(shared combo: Shared.FeedCombo) {
        self.init(
            id: combo.id,
            branchId: combo.branchId,
            name: combo.name,
            description: combo.details,
            imageUrl: combo.imageUrl,
            currency: combo.currency,
            discountType: combo.discountType,
            discountValue: combo.discountValue,
            finalPrice: combo.finalPrice,
            savings: combo.savings,
            startingFinalPrice: combo.startingFinalPrice,
            startingSavings: combo.startingSavings,
            branchName: combo.branchName ?? "",
            branchLogoUrl: combo.branchAvatarUrl,
            representativeImageUrls: combo.representativeImageUrls,
            slotCount: Int(combo.slotCount),
            giftOptionsCount: Int(combo.giftCount),
            hasFreeSlots: combo.hasFreeSlots
        )
    }
}
