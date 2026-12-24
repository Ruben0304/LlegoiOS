import ExportedKotlinPackages
import Foundation
import LlegoShared

/// Ficha de una tienda. Las peticiones viven en LlegoShared (`BranchesApi`); aquí solo se adaptan a los
/// modelos de UI.
@MainActor
final class StoreDetailRepository {
    private typealias Api = ExportedKotlinPackages.cu.llego.shared.api.BranchesApi
    private typealias ProductsApi = ExportedKotlinPackages.cu.llego.shared.api.ProductsApi

    // Fetch complete branch/store details by ID
    func fetchBranchDetail(
        id: String, completion: @escaping @Sendable (Result<BranchDetailGraphQL, Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            let outcome = try await SharedApi.run(jwt: nil) { _ in
                try await Api.shared.fetchBranchDetail(accessToken: nil, tokenType: nil, id: id)
            }
            guard let branch = outcome.branch else {
                throw NSError(
                    domain: "BranchDetail", code: -1, userInfo: [NSLocalizedDescriptionKey: "Branch not found"])
            }
            return BranchDetailGraphQL(shared: branch)
        }
    }

    // Fetch business details
    func fetchBusinessDetail(
        id: String, completion: @escaping @Sendable (Result<BusinessDetailGraphQL, Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            let outcome = try await SharedApi.run(jwt: nil) { _ in
                try await Api.shared.fetchBusinessDetail(id: id)
            }
            guard let business = outcome.business else {
                throw NSError(
                    domain: "BusinessDetail", code: -1, userInfo: [NSLocalizedDescriptionKey: "Business not found"])
            }
            return BusinessDetailGraphQL(
                id: business.id, name: business.name,
                socialMedia: nil,  // El backend no las da por negocio
                avatarUrl: business.avatarUrl, avatarUrlBaja: business.avatarUrlBaja,
                avatarUrlAlta: business.avatarUrlAlta, coverUrl: business.avatarUrl)
        }
    }

    // Fetch sibling branches (branches from same business)
    func fetchSiblingBranches(
        businessId: String, completion: @escaping @Sendable (Result<[BranchGraphQL], Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            try await SharedApi.optionallyAuthenticated { jwt, tokenType in
                try await Api.shared.fetchBranches(
                    accessToken: jwt, tokenType: tokenType, first: 100, after: nil, businessId: businessId,
                    branchType: nil, radiusKm: nil, productCategoryId: nil, productsLimit: 0,
                    availableProductsOnly: false, cacheFallback: true)
            }.branches.map(BranchGraphQL.init(shared:))
        }
    }

    // Fetch products for a specific branch
    func fetchBranchProducts(
        branchId: String, limit: Int = 10,
        completion: @escaping @Sendable (Result<[StoreProductGraphQL], Error>) -> Void
    ) {
        let branchType = BranchTypeManager.shared.selectedType.rawValue
        SharedApi.deliver(to: completion) {
            try await SharedApi.optionallyAuthenticated { jwt, tokenType in
                try await ProductsApi.shared.fetchProducts(
                    accessToken: jwt, tokenType: tokenType, first: Int32(limit), after: nil, branchId: branchId,
                    categoryId: nil, availableOnly: true, branchType: branchType, radiusKm: nil,
                    cacheFallback: true)
            }.products.prefix(limit).map {
                StoreProductGraphQL(
                    id: $0.id, branchId: $0.branchId, name: $0.name, price: $0.price, currency: $0.currency,
                    imageUrl: $0.imageUrl, availability: $0.available, createdAt: "")
            }
        }
    }

    // MARK: - Similar Branches via Qdrant recommend

    /// Nunca falla: ante un error devuelve `[]`.
    func fetchSimilarBranches(
        branchId: String,
        completion: @escaping @Sendable (Result<[BranchGraphQL], Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            let outcome = try? await SharedApi.optionallyAuthenticated { jwt, tokenType in
                try await Api.shared.fetchSimilarBranches(
                    accessToken: jwt, tokenType: tokenType, branchId: branchId, limit: 6)
            }
            return (outcome?.branches ?? []).map { branch in
                BranchGraphQL(
                    id: branch.id, businessId: branch.businessId, name: branch.name,
                    address: branch.address ?? "", coordinates: CoordinatesGraphQL(shared: nil),
                    phone: "", status: "",
                    avatarUrl: branch.avatarUrl, avatarUrlBaja: branch.avatarUrlBaja,
                    avatarUrlAlta: branch.avatarUrlAlta,
                    coverUrl: branch.coverUrl, coverUrlBaja: branch.coverUrlBaja, coverUrlAlta: branch.coverUrlAlta,
                    deliveryRadius: branch.deliveryRadius, facilities: nil, createdAt: "")
            }
        }
    }
}

// MARK: - Models
// BranchGraphQL and CoordinatesGraphQL are defined in Store/StoreModels.swift

// Model to represent complete GraphQL Branch details
struct BranchDetailGraphQL: Identifiable, Sendable {
    let id: String
    let businessId: String
    let name: String
    let address: String?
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
    let socialMedia: [String: String]?
    let acceptedCurrency: String?
    let exchangeRate: Int?
    let schedule: BranchSchedule?
    let showcases: [ShowcaseGraphQL]
    let catalogOnly: Bool
    /// false cuando la sucursal pausó los pedidos (el backend los rechaza con
    /// BRANCH_NOT_ACCEPTING_ORDERS).
    let acceptingOrders: Bool

    var preferredAvatarLargeUrl: String? {
        avatarLargeURL(low: avatarUrlBaja, original: avatarUrl, high: avatarUrlAlta)
    }

    var preferredCoverBestUrl: String? {
        coverBestURL(low: coverUrlBaja, original: coverUrl, high: coverUrlAlta)
    }
}

// Model to represent GraphQL Business details
struct BusinessDetailGraphQL: Identifiable, Sendable {
    let id: String
    let name: String
    let socialMedia: [String: String]?
    let avatarUrl: String?
    let avatarUrlBaja: String?
    let avatarUrlAlta: String?
    let coverUrl: String?

    var preferredAvatarLargeUrl: String? {
        avatarLargeURL(low: avatarUrlBaja, original: avatarUrl, high: avatarUrlAlta)
    }
}

// Model to represent GraphQL Product for store detail (to avoid conflict with ProductRepository)
struct StoreProductGraphQL: Identifiable, Sendable {
    let id: String
    let branchId: String
    let name: String
    let price: Double
    let currency: String
    let imageUrl: String
    let availability: Bool
    let createdAt: String
}

struct ShowcaseGraphQL: Identifiable, Sendable {
    let id: String
    let title: String
    let description: String?
    let imageUrl: String
    let isActive: Bool
    let items: [ShowcaseItemGraphQL]?
}

struct ShowcaseItemGraphQL: Identifiable, Sendable {
    let id: String
    let name: String
    let description: String?
    let price: Double?
    let availability: Bool
}

// MARK: - Desde LlegoShared

extension BranchDetailGraphQL {
    fileprivate init(shared branch: ExportedKotlinPackages.cu.llego.shared.catalog.BranchDetail) {
        self.init(
            id: branch.id, businessId: branch.businessId, name: branch.name, address: branch.address,
            coordinates: CoordinatesGraphQL(shared: branch.location), phone: branch.phone,
            status: branch.status ?? "",
            avatarUrl: branch.avatarUrl, avatarUrlBaja: branch.avatarUrlBaja, avatarUrlAlta: branch.avatarUrlAlta,
            coverUrl: branch.coverUrl, coverUrlBaja: branch.coverUrlBaja, coverUrlAlta: branch.coverUrlAlta,
            deliveryRadius: branch.deliveryRadius, facilities: nil, createdAt: "", socialMedia: nil,
            acceptedCurrency: branch.acceptedCurrency, exchangeRate: branch.exchangeRate.map { Int($0) },
            schedule: BranchSchedule(shared: branch.schedule),
            showcases: branch.showcases.map { showcase in
                ShowcaseGraphQL(
                    id: showcase.id, title: showcase.title, description: showcase.details,
                    imageUrl: showcase.imageUrl, isActive: showcase.isActive,
                    items: showcase.items?.map {
                        ShowcaseItemGraphQL(
                            id: $0.id, name: $0.name, description: $0.details, price: $0.price,
                            availability: $0.available)
                    })
            },
            catalogOnly: branch.catalogOnly, acceptingOrders: branch.acceptingOrders)
    }
}
