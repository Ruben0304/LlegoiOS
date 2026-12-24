import ExportedKotlinPackages
import Foundation
import LlegoShared
import os

/// Listado y búsqueda de tiendas. Las peticiones, el respaldo sin red y el paso de búsqueda vectorial a
/// texto viven en LlegoShared (`BranchesApi`, `SearchApi`); aquí solo se adapta a los modelos de UI.
@MainActor
final class StoreListRepository {
    private typealias Api = ExportedKotlinPackages.cu.llego.shared.api.BranchesApi
    private typealias ProductsApi = ExportedKotlinPackages.cu.llego.shared.api.ProductsApi
    private typealias SearchApi = ExportedKotlinPackages.cu.llego.shared.api.SearchApi

    /// Sin red ni datos guardados devuelve una lista vacía en vez de un error.
    func fetchBranches(
        first: Int = 20, after: String? = nil, businessId: String? = nil,
        productCategoryId: String? = nil, radiusKm: Double? = nil,
        completion:
            @escaping @Sendable (Result<(branches: [BranchGraphQL], pageInfo: PageInfo), Error>) ->
            Void
    ) {
        let branchType = BranchTypeManager.shared.selectedType.rawValue
        SharedApi.deliver(to: completion) {
            do {
                // Sin token: con él, el backend esconde los productos fuera del radio de entrega.
                let page = try await SharedApi.run(jwt: nil) { _ in
                    try await Api.shared.fetchBranches(
                        accessToken: nil, tokenType: nil, first: Int32(first), after: after,
                        businessId: businessId, branchType: branchType, radiusKm: radiusKm,
                        productCategoryId: productCategoryId, productsLimit: 4, availableProductsOnly: false,
                        cacheFallback: true)
                }
                return (branches: page.branches.map(BranchGraphQL.init(shared:)), pageInfo: PageInfo(shared: page.pageInfo))
            } catch let error as NSError where error.domain == NSURLErrorDomain {
                return (branches: [], pageInfo: PageInfo(shared: nil))
            }
        }
    }

    // Fetch products for a specific branch
    func fetchBranchProducts(
        branchId: String, limit: Int = 6,
        completion: @escaping @Sendable (Result<[ProductGraphQL], Error>) -> Void
    ) {
        let branchType = BranchTypeManager.shared.selectedType.rawValue
        SharedApi.deliver(to: completion) {
            do {
                return try await SharedApi.optionallyAuthenticated { jwt, tokenType in
                    try await ProductsApi.shared.fetchProducts(
                        accessToken: jwt, tokenType: tokenType, first: Int32(limit), after: nil,
                        branchId: branchId, categoryId: nil, availableOnly: true, branchType: branchType,
                        radiusKm: nil, cacheFallback: true)
                }.products.prefix(limit).map {
                    ProductGraphQL(
                        id: $0.id, branchId: $0.branchId, name: $0.name, price: $0.price, currency: $0.currency,
                        imageUrl: $0.imageUrl, availability: $0.available, createdAt: "",
                        businessName: $0.business?.name ?? "", distanceKm: $0.distanceKm,
                        categoryId: $0.categoryId, categoryName: $0.category?.name)
                }
            } catch let error as NSError where error.domain == NSURLErrorDomain {
                return []
            }
        }
    }

    // Search branches by query (with automatic fallback to text search)
    func searchBranches(
        query: String, limit: Int = 10, useVectorSearch: Bool = true,
        productCategoryId: String? = nil, radiusKm: Double? = nil,
        completion: @escaping @Sendable (Result<[BranchGraphQL], Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            do {
                // Sin token, igual que en `fetchBranches`.
                let branches = try await SharedApi.run(jwt: nil) { _ in
                    try await SearchApi.shared.searchBranches(
                        accessToken: nil, tokenType: nil, query: query, first: Int32(limit),
                        productCategoryId: productCategoryId, radiusKm: radiusKm, productsLimit: 4,
                        availableProductsOnly: false, useVectorSearch: useVectorSearch, fallbackToText: true)
                }.branches.map(BranchGraphQL.init(shared:))
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.llego", category: "Search").debug("Búsqueda: \(query, privacy: .private), resultados: \(branches.count)")
                return branches
            } catch where error.localizedDescription == ProductsApi.shared.rateLimitMessage {
                throw NSError(
                    domain: "RateLimit", code: 429,
                    userInfo: [NSLocalizedDescriptionKey: error.localizedDescription])
            }
        }
    }
}
