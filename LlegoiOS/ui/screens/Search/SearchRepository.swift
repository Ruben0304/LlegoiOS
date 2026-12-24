//
//  SearchRepository.swift
//  LlegoiOS
//
//  Repositorio para búsqueda de productos y tiendas
//

import ExportedKotlinPackages
import Foundation
import LlegoShared
import MapKit

/// Peticiones que usa la búsqueda. Los tests ponen aquí un catálogo falso. Los datos del carrito y de las
/// combinaciones se piden sin sesión ni categoría de Inicio, igual que la búsqueda global.
@MainActor
protocol SearchNetwork {
    func products(ids: [String]) async throws -> [SearchCombinationCandidate]
    func sameBranchProducts(productId: String, limit: Int) async throws -> [SearchCombinationCandidate]
    func branch(id: String) async throws -> SearchRepository.CombinationBranch?
    func searchProducts(query: String, first: Int32, after: String?) async throws -> SearchProductsPage
    func searchBoth(query: String) async throws -> ([Product], [StoreWithCoordinates], [String: [ProductGraphQL]])
}

struct SearchProductsPage: Sendable {
    let candidates: [SearchCombinationCandidate]
    let hasNextPage: Bool
    let endCursor: String?
}

@MainActor
final class SearchRepository {
    private let network: SearchNetwork

    init(network: SearchNetwork? = nil) {
        self.network = network ?? SharedSearchNetwork()
    }

    struct CombinationPage: Sendable {
        let candidates: [SearchCombinationCandidate]
        let didReachPageLimit: Bool
    }

    struct CartSuggestions: Sendable {
        let context: SearchCartContext
        let products: [SearchCombinationCandidate]
    }

    /// Resolve the cart's actual branch, then search its own inventory. This is
    /// independent of global ranking, which may omit a matching local product.
    func searchCartSuggestions(
        query: String, cartProductIds: Set<String>, showcaseBranchIds: Set<String> = []
    ) async throws -> CartSuggestions? {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !cartProductIds.isEmpty else { return nil }
        switch SearchCombinationParser.parse(query) {
        case .quantityNeedsConfiguration, .tooManyIntents: return nil
        case .single, .combination: break
        }
        let cartProducts = try await network.products(ids: cartProductIds.sorted())
        try Task.checkCancellation()
        guard Set(cartProducts.map(\.id)) == cartProductIds else { return nil }
        let branchIds = Set(cartProducts.map(\.branchId)).union(showcaseBranchIds)
        guard branchIds.count == 1, let branchId = branchIds.first, !branchId.isEmpty,
              let sourceId = cartProductIds.sorted().first else { return nil }
        guard let branch = try await fetchCombinationBranch(branchId: branchId), !branch.catalogOnly else { return nil }
        let context = SearchCartContext(
            branchId: branchId, branchName: branch.name,
            cartProductNames: cartProducts.map(\.name), productIds: cartProductIds)

        let inventory = try await network.sameBranchProducts(productId: sourceId, limit: 100)
        try Task.checkCancellation()
        let candidates = inventory.filter {
            $0.branchId == branchId && $0.availability && !cartProductIds.contains($0.id)
        }.map { product in
            SearchCombinationCandidate(
                id: product.id, branchId: product.branchId, branchName: branch.name,
                businessName: branch.name, name: product.name, description: product.description,
                price: product.price, currency: product.currency, imageUrl: product.imageUrl,
                availability: product.availability)
        }
        let segments = SearchCombinationParser.segments(query)
        let intents = SearchCombinationIntentResolver.resolve(
            segments: segments,
            candidatesBySegment: Array(repeating: candidates, count: segments.count),
            catalogCandidates: candidates)
        var seen: Set<String> = []
        let products = intents.flatMap {
            SearchCombinationMatcher.matchingCandidates(intent: $0.intent, candidates: candidates, limit: 4)
        }.filter { seen.insert($0.id).inserted }
        return CartSuggestions(context: context, products: branch.acceptingOrders ? Array(products.prefix(4)) : [])
    }

    /// Keep the cart's product names (including qualifiers) as intents. A shop
    /// qualifies only when it can satisfy the entire selection in one branch.
    func searchCartAlternatives(query: String, context: SearchCartContext) async throws -> [SearchCombination] {
        var intents = context.cartProductNames
        guard !intents.isEmpty else { return [] }
        let segments = SearchCombinationParser.segments(query)
        var catalog: [SearchCombinationCandidate] = []
        var segmentCandidates: [[SearchCombinationCandidate]] = []
        for segment in segments {
            let page = try await searchCombinationCandidates(query: segment.text)
            segmentCandidates.append(page.candidates)
            catalog += page.candidates
        }
        if segments.contains(where: \.canMergeWithPrevious) {
            catalog += try await searchCombinationCandidates(query: query).candidates
        }
        intents += SearchCombinationIntentResolver.resolve(
            segments: segments, candidatesBySegment: segmentCandidates,
            catalogCandidates: catalog).map(\.intent)
        var seen: Set<String> = []
        intents = intents.filter { seen.insert($0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)).inserted }
        guard (2...4).contains(intents.count) else { return [] }
        var candidates: [[SearchCombinationCandidate]] = []
        for intent in intents {
            candidates.append(try await searchCombinationCandidates(query: intent).candidates)
        }
        let combinations = SearchCombinationMatcher.build(intents: intents, candidatesByIntent: candidates)
            .filter { $0.branchId != context.branchId }
        let branches = await fetchCombinationBranches(branchIDs: Set(combinations.map(\.branchId)))
        try Task.checkCancellation()
        return combinations.compactMap { combination in
            guard let branch = branches[combination.branchId], !branch.catalogOnly, branch.acceptingOrders else { return nil }
            return SearchCombination(
                id: combination.id, branchId: combination.branchId, branchName: branch.name,
                products: combination.products, totalPrice: combination.totalPrice, currency: combination.currency)
        }
    }

    /// Each intent has an independent, cancellable and bounded paginated query.
    @MainActor
    func searchCombinationCandidates(
        query: String, pageSize: Int32 = 20, maxPages: Int = 3
    ) async throws -> CombinationPage {
        var accumulated: [SearchCombinationCandidate] = []
        var cursor: String?
        var hasNextPage = false
        for _ in 0..<max(1, maxPages) {
            try Task.checkCancellation()
            let page = try await network.searchProducts(query: query, first: pageSize, after: cursor)
            try Task.checkCancellation()
            accumulated += page.candidates
            hasNextPage = page.hasNextPage
            guard hasNextPage else { break }
            guard let next = page.endCursor, next != cursor else { break }
            cursor = next
        }
        return CombinationPage(candidates: accumulated, didReachPageLimit: hasNextPage)
    }

    struct CombinationBranch: Sendable {
        let name: String
        let catalogOnly: Bool
        let acceptingOrders: Bool
    }

    @MainActor
    private func fetchCombinationBranch(branchId: String) async throws -> CombinationBranch? {
        let branch = try await network.branch(id: branchId)
        try Task.checkCancellation()
        return branch
    }

    @MainActor
    func fetchCombinationBranches(branchIDs: Set<String>) async -> [String: CombinationBranch] {
        await withTaskGroup(of: (String, CombinationBranch?).self) { group in
            for branchID in branchIDs {
                group.addTask { [self] in
                    let branch = try? await self.fetchCombinationBranch(branchId: branchID)
                    return (branchID, branch)
                }
            }
            var branches: [String: CombinationBranch] = [:]
            for await (branchID, branch) in group {
                if let branch { branches[branchID] = branch }
            }
            return branches
        }
    }

    // MARK: - Search Products
    func searchProducts(
        query: String,
        first: Int32 = 20,
        categoryId: String? = nil,
        completion: @escaping @Sendable (Result<[Product], Error>) -> Void
    ) {
        let branchType = BranchTypeManager.shared.selectedType.rawValue
        SharedApi.deliver(to: completion) {
            try await SharedApi.optionallyAuthenticated { jwt, tokenType in
                try await ProductsApi.shared.searchProducts(
                    accessToken: jwt, tokenType: tokenType, query: query, first: first, after: nil,
                    branchId: nil, branchType: branchType, categoryId: categoryId, radiusKm: nil,
                    useVectorSearch: true, fallbackToText: false)
            }.products.map { Product(shared: $0, weight: $0.weight ?? "") }
        }
    }

    // MARK: - Search Both (productos + negocios en una sola llamada)
    func searchBoth(
        query: String,
        completion: @escaping @Sendable (Result<([Product], [StoreWithCoordinates], [String: [ProductGraphQL]]), Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) { try await self.network.searchBoth(query: query) }
    }

    // MARK: - Search Branches/Stores (con productos anidados)
    func searchBranches(
        query: String,
        first: Int32 = 20,
        productCategoryId: String? = nil,
        completion:
            @escaping @Sendable (
                Result<([StoreWithCoordinates], [String: [ProductGraphQL]]), Error>
            ) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            // Sin token: con él, el backend esconde los productos fuera del radio de entrega.
            storesWithProducts(try await SharedApi.run(jwt: nil) { _ in
                try await SearchApi.shared.searchBranches(
                    accessToken: nil, tokenType: nil, query: query, first: first,
                    productCategoryId: productCategoryId, radiusKm: nil, productsLimit: 4,
                    availableProductsOnly: false, useVectorSearch: true, fallbackToText: false)
            }.branches)
        }
    }
}

// MARK: - LlegoShared

private typealias ProductsApi = ExportedKotlinPackages.cu.llego.shared.api.ProductsApi
private typealias SearchApi = ExportedKotlinPackages.cu.llego.shared.api.SearchApi

private struct SharedSearchNetwork: SearchNetwork {
    func products(ids: [String]) async throws -> [SearchCombinationCandidate] {
        try await SharedApi.run(jwt: nil) { _ in
            try await ProductsApi.shared.fetchProductsByIds(accessToken: nil, tokenType: nil, ids: ids)
        }.products.map(SearchCombinationCandidate.init(shared:))
    }

    func sameBranchProducts(productId: String, limit: Int) async throws -> [SearchCombinationCandidate] {
        try await SharedApi.run(jwt: nil) { _ in
            try await ExportedKotlinPackages.cu.llego.shared.api.CheckoutApi.shared.fetchSameBranchProducts(
                accessToken: nil, tokenType: nil, productId: productId, limit: Int32(limit))
        }.products.map(SearchCombinationCandidate.init(shared:))
    }

    func branch(id: String) async throws -> SearchRepository.CombinationBranch? {
        try await SharedApi.run(jwt: nil) { _ in
            try await ExportedKotlinPackages.cu.llego.shared.api.BranchesApi.shared.fetchBranchDetail(
                accessToken: nil, tokenType: nil, id: id)
        }.branch.map { branch in
            SearchRepository.CombinationBranch(
                name: [branch.name, branch.address].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
                catalogOnly: branch.catalogOnly, acceptingOrders: branch.acceptingOrders)
        }
    }

    func searchProducts(query: String, first: Int32, after: String?) async throws -> SearchProductsPage {
        let page = try await SharedApi.run(jwt: nil) { _ in
            try await ProductsApi.shared.searchProducts(
                accessToken: nil, tokenType: nil, query: query, first: first, after: after, branchId: nil,
                branchType: nil, categoryId: nil, radiusKm: nil, useVectorSearch: true, fallbackToText: false)
        }
        return SearchProductsPage(
            candidates: page.products.map(SearchCombinationCandidate.init(shared:)),
            hasNextPage: page.pageInfo?.hasNextPage ?? false, endCursor: page.pageInfo?.endCursor)
    }

    func searchBoth(query: String) async throws -> ([Product], [StoreWithCoordinates], [String: [ProductGraphQL]]) {
        let outcome = try await SharedApi.run(jwt: nil) { _ in
            try await SearchApi.shared.searchBoth(
                accessToken: nil, tokenType: nil, query: query, firstProducts: 10, firstBranches: 8,
                productsPerBranch: 4)
        }
        let (stores, storeProducts) = storesWithProducts(outcome.branches)
        let products = outcome.products.map {
            Product(shared: $0, shopLogoUrl: $0.business?.avatarUrl ?? "", weight: "")
        }
        return (products, stores, storeProducts)
    }
}

extension SearchCombinationCandidate {
    fileprivate init(shared product: ExportedKotlinPackages.cu.llego.shared.catalog.Product) {
        let business = product.business?.name ?? "Negocio"
        self.init(
            id: product.id, branchId: product.branchId, branchName: business, businessName: business,
            name: product.name, description: product.details ?? "", price: product.price,
            currency: product.currency, imageUrl: product.imageUrl, availability: product.available)
    }
}

extension Product {
    fileprivate init(shared product: ExportedKotlinPackages.cu.llego.shared.catalog.Product, shopLogoUrl: String = "", weight: String) {
        self.init(
            id: product.id, name: product.name, shop: product.business?.name ?? "",
            shopLogoUrl: shopLogoUrl, weight: weight,
            price: String(format: "%.2f %@", product.price, product.currency), imageUrl: product.imageUrl)
    }
}

/// Tiendas y, por ID de tienda, sus productos de muestra.
@MainActor
private func storesWithProducts(
    _ branches: [ExportedKotlinPackages.cu.llego.shared.catalog.Branch]
) -> ([StoreWithCoordinates], [String: [ProductGraphQL]]) {
    var storeProducts: [String: [ProductGraphQL]] = [:]
    let stores = branches.map { branch in
        storeProducts[branch.id] = branch.products.map { product in
            ProductGraphQL(
                id: product.id, branchId: branch.id, name: product.name, price: product.price,
                currency: product.currency, imageUrl: product.imageUrl, availability: product.available,
                createdAt: "", businessName: branch.name, distanceKm: nil, categoryId: nil, categoryName: nil)
        }
        return StoreWithCoordinates(
            id: branch.id,
            name: branch.name,
            etaMinutes: branch.deliveryRadius.map { Int($0 * 5 + 10) } ?? 30,
            logoUrl: avatarSmallURL(
                low: branch.avatarUrlBaja, original: branch.avatarUrl, high: branch.avatarUrlAlta) ?? "",
            bannerUrl: coverFastURL(
                low: branch.coverUrlBaja, original: branch.coverUrl, high: branch.coverUrlAlta) ?? "",
            address: branch.address,
            rating: nil,
            coordinate: branch.location?.coordinate ?? CLLocationCoordinate2D(latitude: 0, longitude: 0),
            acceptingOrders: branch.acceptingOrders)
    }
    return (stores, storeProducts)
}
