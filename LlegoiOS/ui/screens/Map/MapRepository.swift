import ExportedKotlinPackages
import Foundation
import LlegoShared

@MainActor
final class MapRepository {
    private typealias Api = ExportedKotlinPackages.cu.llego.shared.api.BranchesApi

    // Fetch all branches from GraphQL
    func fetchBranches(
        businessId: String? = nil, productCategoryId: String? = nil, radiusKm: Double? = nil,
        completion: @escaping @Sendable (Result<[MapBranchGraphQL], Error>) -> Void
    ) {
        let branchType = BranchTypeManager.shared.selectedType.rawValue
        SharedApi.deliver(to: completion) {
            try await SharedApi.optionallyAuthenticated { jwt, tokenType in
                try await Api.shared.fetchBranches(
                    accessToken: jwt, tokenType: tokenType, first: 100, after: nil, businessId: businessId,
                    branchType: branchType, radiusKm: radiusKm, productCategoryId: productCategoryId,
                    productsLimit: 0, availableProductsOnly: false, cacheFallback: true)
            }.branches.map(MapBranchGraphQL.init(shared:))
        }
    }
}

extension MapBranchGraphQL {
    fileprivate init(shared branch: ExportedKotlinPackages.cu.llego.shared.catalog.Branch) {
        self.init(
            id: branch.id, businessId: branch.businessId, name: branch.name, address: branch.address ?? "",
            coordinates: MapCoordinatesGraphQL(
                type: "Point", coordinates: branch.location.map { [$0.longitude, $0.latitude] } ?? []),
            phone: branch.phone, status: branch.status ?? "",
            avatarUrl: branch.avatarUrl, avatarUrlBaja: branch.avatarUrlBaja, avatarUrlAlta: branch.avatarUrlAlta,
            coverUrl: branch.coverUrl, coverUrlBaja: branch.coverUrlBaja, coverUrlAlta: branch.coverUrlAlta,
            deliveryRadius: branch.deliveryRadius, createdAt: "", score: branch.score,
            distanceKm: branch.distanceKm)
    }
}

// MARK: - Models

// Model to represent GraphQL Branch for Map
struct MapBranchGraphQL: Identifiable, Sendable {
    let id: String
    let businessId: String
    let name: String
    let address: String
    let coordinates: MapCoordinatesGraphQL
    let phone: String
    let status: String
    let avatarUrl: String?
    let avatarUrlBaja: String?
    let avatarUrlAlta: String?
    let coverUrl: String?
    let coverUrlBaja: String?
    let coverUrlAlta: String?
    let deliveryRadius: Double?
    let createdAt: String
    let score: Double
    let distanceKm: Double?

    var preferredAvatarSmallUrl: String? {
        avatarSmallURL(low: avatarUrlBaja, original: avatarUrl, high: avatarUrlAlta)
    }

    var preferredCoverFastUrl: String? {
        coverFastURL(low: coverUrlBaja, original: coverUrl, high: coverUrlAlta)
    }
}

// Model for coordinates
struct MapCoordinatesGraphQL: Sendable {
    let type: String
    let coordinates: [Double]
}
