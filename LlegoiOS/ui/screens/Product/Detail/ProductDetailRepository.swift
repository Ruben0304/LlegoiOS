import ExportedKotlinPackages
import Foundation
import LlegoShared

/// Detalle de un producto y sus sugerencias. Las peticiones viven en LlegoShared (`ProductsApi`); aquí solo
/// se adaptan a los modelos de UI.
final class ProductDetailRepository: Sendable {
    private typealias Api = ExportedKotlinPackages.cu.llego.shared.api.ProductsApi

    // Fetch complete product details by ID
    func fetchProductDetail(
        id: String, completion: @escaping @Sendable (Result<ProductDetailGraphQL, Error>) -> Void
    ) {
        Task { @MainActor in
            SharedApi.deliver(to: completion) {
                let outcome = try await SharedApi.optionallyAuthenticated { jwt, tokenType in
                    try await Api.shared.fetchProductDetail(accessToken: jwt, tokenType: tokenType, id: id)
                }
                // Sin error siempre hay producto: lo garantiza ProductsApi.
                guard let product = outcome.product else {
                    throw NSError(
                        domain: "ProductDetail", code: -1,
                        userInfo: [NSLocalizedDescriptionKey: "Product not found"])
                }
                return ProductDetailGraphQL(shared: product)
            }
        }
    }

    /// Productos parecidos. Nunca falla: ante un error o tras 5 segundos devuelve `[]`.
    func fetchSimilarProducts(
        productId: String,
        completion: @escaping @Sendable (Result<[Product], Error>) -> Void
    ) {
        Task { @MainActor in
            let outcome = try? await SharedApi.optionallyAuthenticated { jwt, tokenType in
                try await Api.shared.fetchSimilarProducts(
                    accessToken: jwt, tokenType: tokenType, productId: productId, limit: 7)
            }
            let products = (outcome?.products ?? []).map { product in
                Product(
                    id: product.id,
                    name: product.name,
                    shop: product.business?.name ?? "",
                    shopLogoUrl: product.business?.avatarUrl ?? "",
                    weight: product.weight ?? "",
                    price: "\(product.currency) \(product.price)",
                    imageUrl: product.imageUrl
                )
            }
            completion(.success(products))
        }
    }

    /// Tiendas con productos parecidos. Nunca falla, como `fetchSimilarProducts`.
    func fetchSimilarBranchesForProduct(
        productId: String,
        completion: @escaping @Sendable (Result<[BranchGraphQL], Error>) -> Void
    ) {
        Task { @MainActor in
            let outcome = try? await SharedApi.optionallyAuthenticated { jwt, tokenType in
                try await Api.shared.fetchBranchesForProduct(
                    accessToken: jwt, tokenType: tokenType, productId: productId, limit: 6)
            }
            let branches = (outcome?.branches ?? []).map { branch in
                BranchGraphQL(
                    id: branch.id,
                    businessId: branch.businessId,
                    name: branch.name,
                    address: branch.address ?? "",
                    coordinates: CoordinatesGraphQL(type: "Point", coordinates: []),
                    phone: "",
                    status: "",
                    avatarUrl: branch.avatarUrl,
                    avatarUrlBaja: branch.avatarUrlBaja,
                    avatarUrlAlta: branch.avatarUrlAlta,
                    coverUrl: branch.coverUrl,
                    coverUrlBaja: branch.coverUrlBaja,
                    coverUrlAlta: branch.coverUrlAlta,
                    deliveryRadius: branch.deliveryRadius,
                    facilities: nil,
                    createdAt: branch.createdAtMillis.map { Date(millis: $0).ISO8601Format() } ?? ""
                )
            }
            completion(.success(branches))
        }
    }
}

extension ProductDetailGraphQL {
    fileprivate init(shared product: ExportedKotlinPackages.cu.llego.shared.catalog.ProductDetail) {
        self.init(
            id: product.id,
            branchId: product.branchId,
            name: product.name,
            description: product.details,
            weight: product.weight,
            price: product.price,
            currency: product.currency,
            convertedPrice: product.convertedPrice,
            convertedCurrency: product.convertedCurrency,
            exchangeRate: product.exchangeRate.map(Int.init),
            imageUrl: product.imageUrl,
            availability: product.available,
            categoryId: product.categoryId,
            createdAt: product.createdAtMillis.map { Date(millis: $0).ISO8601Format() } ?? "",
            businessName: product.branchName ?? product.business?.name ?? "Tienda",
            businessLogoUrl: product.branchAvatarUrl ?? product.business?.avatarUrl,
            shopRating: product.business?.globalRating,
            variantListIds: product.variantListIds,
            variantLists: product.variantLists.map { list in
                VariantList(
                    id: list.id,
                    name: list.name,
                    description: list.details,
                    options: list.options.map {
                        VariantOption(id: $0.id, name: $0.name, priceAdjustment: Decimal($0.priceAdjustment))
                    }
                )
            }
        )
    }
}

// MARK: - Models

// Model to represent complete GraphQL Product details
struct ProductDetailGraphQL: Identifiable, Sendable, Equatable {
    let id: String
    let branchId: String
    let name: String
    let description: String
    let weight: String
    let price: Double
    let currency: String
    let convertedPrice: Double?
    let convertedCurrency: String?
    let exchangeRate: Int?
    let imageUrl: String
    let availability: Bool
    let categoryId: String?
    let createdAt: String
    let businessName: String
    let businessLogoUrl: String?
    let shopRating: Double?
    let variantListIds: [String]?
    let variantLists: [VariantList]?
}
