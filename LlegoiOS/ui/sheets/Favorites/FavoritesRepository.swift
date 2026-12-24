import ExportedKotlinPackages
import Foundation
import LlegoShared

/// Productos favoritos: los ids son locales (`FavoritesManager`) y los datos vienen de `ProductsApi` (LlegoShared).
@MainActor
class FavoritesRepository {
    func fetchFavoriteProducts(completion: @escaping @Sendable (Result<[FavoriteProductGraphQL], Error>) -> Void) {
        let localIds = FavoritesManager.shared.localItems.map(\.productId)
        guard !localIds.isEmpty else {
            completion(.success([]))
            return
        }

        var seen = Set<String>()
        let uniqueIds = localIds.filter { seen.insert($0).inserted }

        SharedApi.deliver(to: completion) {
            let products = try await SharedApi.optionallyAuthenticated {
                try await ExportedKotlinPackages.cu.llego.shared.api.ProductsApi.shared.fetchProductsByIds(
                    accessToken: $0, tokenType: $1, ids: uniqueIds)
            }.products
            let productsById = Dictionary(products.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

            return localIds.compactMap { productsById[$0] }.map {
                FavoriteProductGraphQL(
                    id: $0.id,
                    branchId: $0.branchId,
                    name: $0.name,
                    weight: $0.weight ?? "",
                    price: $0.price,
                    currency: $0.currency,
                    image: $0.imageUrl,
                    availability: $0.available
                )
            }
        }
    }
}

struct FavoriteItemLocal: Codable, Sendable {
    let productId: String
}

struct FavoriteProductGraphQL: Identifiable, Sendable {
    let id: String
    let branchId: String
    let name: String
    let weight: String
    let price: Double
    let currency: String
    let image: String
    let availability: Bool
}
