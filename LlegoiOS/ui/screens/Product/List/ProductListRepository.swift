import ExportedKotlinPackages
import Foundation
import LlegoShared

/// Listas, búsqueda y categorías de productos. Las peticiones, el respaldo sin red y el paso de búsqueda
/// vectorial a texto viven en LlegoShared (`ProductsApi`); aquí solo se adapta a los modelos de UI.
class ProductListRepository {
    private typealias Api = ExportedKotlinPackages.cu.llego.shared.api.ProductsApi

    /// Trae hasta 100 productos, el máximo del backend, sin paginar. Sin red ni datos guardados devuelve
    /// una lista vacía en vez de un error.
    @MainActor func fetchProducts(
        first: Int = 20, after: String? = nil, branchId: String? = nil, categoryId: String? = nil,
        radiusKm: Double? = nil,
        completion:
            @escaping @Sendable (Result<(products: [ProductGraphQL], pageInfo: PageInfo), Error>) ->
            Void
    ) {
        let branchType = BranchTypeManager.shared.selectedType.rawValue
        SharedApi.deliver(to: completion) {
            do {
                let page = try await SharedApi.optionallyAuthenticated { jwt, tokenType in
                    try await Api.shared.fetchProducts(
                        accessToken: jwt, tokenType: tokenType, first: 100, after: nil, branchId: branchId,
                        categoryId: categoryId, availableOnly: false, branchType: branchType,
                        radiusKm: radiusKm, cacheFallback: true)
                }
                return (products: page.products.map(ProductGraphQL.init(shared:)), pageInfo: PageInfo(shared: page.pageInfo))
            } catch let error as NSError where error.domain == NSURLErrorDomain {
                return (products: [], pageInfo: PageInfo(shared: nil))
            }
        }
    }

    /// Mismas reglas que `fetchProducts`, con las categorías que usa la tienda.
    @MainActor func fetchBranchProductsWithCategories(
        first: Int = 20,
        after: String? = nil,
        branchId: String,
        categoryId: String? = nil,
        radiusKm: Double? = nil,
        onlyUsedCategories: Bool = true,
        completion: @escaping @Sendable (
            Result<(
                products: [ProductGraphQL],
                categories: [ProductCategoryGraphQL],
                pageInfo: PageInfo
            ), Error>
        ) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            do {
                let page = try await SharedApi.optionallyAuthenticated { jwt, tokenType in
                    try await Api.shared.fetchBranchProductsWithCategories(
                        accessToken: jwt, tokenType: tokenType, first: 100, branchId: branchId,
                        categoryId: categoryId, radiusKm: radiusKm, onlyUsedCategories: onlyUsedCategories)
                }
                return (
                    products: page.products.map(ProductGraphQL.init(shared:)),
                    categories: page.categories.map(ProductCategoryGraphQL.init(shared:)),
                    pageInfo: PageInfo(shared: page.pageInfo)
                )
            } catch let error as NSError where error.domain == NSURLErrorDomain {
                return (products: [], categories: [], pageInfo: PageInfo(shared: nil))
            }
        }
    }

    // Search products with vector search (with automatic fallback to text search)
    @MainActor func searchProducts(
        query: String, first: Int = 20, after: String? = nil, branchId: String? = nil,
        categoryId: String? = nil, useVectorSearch: Bool = true, radiusKm: Double? = nil,
        completion:
            @escaping @Sendable (Result<(products: [ProductGraphQL], pageInfo: PageInfo), Error>) ->
            Void
    ) {
        // Dentro de una tienda se busca en todo su catálogo, sea del tipo que sea.
        let branchType = branchId == nil ? BranchTypeManager.shared.selectedType.rawValue : nil
        SharedApi.deliver(to: completion) {
            do {
                let page = try await SharedApi.optionallyAuthenticated { jwt, tokenType in
                    try await Api.shared.searchProducts(
                        accessToken: jwt, tokenType: tokenType, query: query, first: Int32(first), after: after,
                        branchId: branchId, branchType: branchType, categoryId: categoryId, radiusKm: radiusKm,
                        useVectorSearch: useVectorSearch, fallbackToText: true)
                }
                return (products: page.products.map(ProductGraphQL.init(shared:)), pageInfo: PageInfo(shared: page.pageInfo))
            } catch where error.localizedDescription == Api.shared.rateLimitMessage {
                throw NSError(
                    domain: "RateLimit", code: 429,
                    userInfo: [NSLocalizedDescriptionKey: error.localizedDescription])
            }
        }
    }

    // Fetch product categories for a specific branch type
    @MainActor func fetchProductCategories(
        branchType: String?,
        completion: @escaping @Sendable (Result<[ProductCategoryGraphQL], Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            try await SharedApi.optionallyAuthenticated { jwt, tokenType in
                try await Api.shared.fetchProductCategories(
                    accessToken: jwt, tokenType: tokenType, branchType: branchType)
            }.categories.map(ProductCategoryGraphQL.init(shared:))
        }
    }
}

// MARK: - Desde LlegoShared

extension PageInfo {
    init(shared page: ExportedKotlinPackages.cu.llego.shared.catalog.PageInfo?) {
        self.init(
            hasNextPage: page?.hasNextPage ?? false, hasPreviousPage: page?.hasPreviousPage ?? false,
            startCursor: page?.startCursor, endCursor: page?.endCursor, totalCount: Int(page?.totalCount ?? 0))
    }
}

extension ProductCategoryGraphQL {
    init(shared category: ExportedKotlinPackages.cu.llego.shared.catalog.ProductCategory) {
        self.init(
            id: category.id, branchType: category.branchType, name: category.name,
            iconIos: category.iconIos ?? "", iconWeb: category.iconWeb ?? "",
            iconAndroid: category.iconAndroid ?? "")
    }
}

extension ProductGraphQL {
    init(shared product: ExportedKotlinPackages.cu.llego.shared.catalog.Product) {
        self.init(
            id: product.id,
            branchId: product.branchId,
            name: product.name,
            price: product.price,
            currency: product.currency,
            imageUrl: product.imageUrl,
            availability: product.available,
            createdAt: product.createdAtMillis.map { Date(millis: $0).ISO8601Format() } ?? "",
            businessName: product.business?.name ?? "Tienda",
            distanceKm: product.distanceKm,
            categoryId: product.categoryId,
            categoryName: product.categoryName
        )
    }
}

// MARK: - Models

// Model to represent GraphQL Product Category
struct ProductCategoryGraphQL: Identifiable, Sendable {
    let id: String
    let branchType: String
    let name: String
    let iconIos: String
    let iconWeb: String
    let iconAndroid: String
}

// Model to represent GraphQL Product for Shop list view (optimized)
struct ProductGraphQL: Identifiable, Sendable {
    let id: String
    let branchId: String
    let name: String
    let price: Double
    let currency: String
    let imageUrl: String
    let availability: Bool
    let createdAt: String
    let businessName: String
    let businessLogoUrl: String
    let distanceKm: Double?
    let categoryId: String?
    let categoryName: String?

    // Inicializador con valor por defecto para businessLogoUrl (retrocompatibilidad)
    init(
        id: String, branchId: String, name: String, price: Double, currency: String,
        imageUrl: String, availability: Bool, createdAt: String, businessName: String,
        businessLogoUrl: String = "", distanceKm: Double?, categoryId: String?,
        categoryName: String?
    ) {
        self.id = id
        self.branchId = branchId
        self.name = name
        self.price = price
        self.currency = currency
        self.imageUrl = imageUrl
        self.availability = availability
        self.createdAt = createdAt
        self.businessName = businessName
        self.businessLogoUrl = businessLogoUrl
        self.distanceKm = distanceKm
        self.categoryId = categoryId
        self.categoryName = categoryName
    }

    var formattedPrice: String {
        let symbol: String
        switch currency.uppercased() {
        case "USD": symbol = ""
        case "EUR": symbol = "€"
        case "CUP": symbol = "CUP"
        default: symbol = currency
        }
        return String(format: "%.2f \(symbol == "" ? "US$" : symbol)", price)
    }

    var formattedDistance: String? {
        guard let distance = distanceKm else { return nil }
        if distance < 1 {
            return String(format: "%.0f m", distance * 1000)
        }
        return String(format: "%.1f km", distance)
    }
}
