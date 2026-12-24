import Combine
import Foundation
import XCTest
@testable import LlegoiOS

@MainActor
final class SearchRepositoryTests: XCTestCase {
    func testPausedOriginalBusinessStillAllowsAlternativesElsewhere() async throws {
        let session = SearchFixtureSession(sameBranch: false, cartBranches: ["pizza": "same-branch"], alternativePizzaName: "Pizza Margarita", pausedBranchIds: ["same-branch"])
        let model = try await search("limonada", session: session, cartManager: makeCart(["pizza"]))
        defer { model.cancelCurrentSearch() }
        XCTAssertTrue(model.cartSearchSuggestions.isEmpty)
        XCTAssertEqual(model.cartAlternativeCombinations.map(\.branchId), ["other-branch"])
    }

    func testPausedAlternativeBusinessIsNotRecommended() async throws {
        let session = SearchFixtureSession(sameBranch: false, cartBranches: ["pizza": "same-branch"], alternativePizzaName: "Pizza Margarita", pausedBranchIds: ["other-branch"])
        let model = try await search("limonada", session: session, cartManager: makeCart(["pizza"]))
        defer { model.cancelCurrentSearch() }
        XCTAssertTrue(model.cartAlternativeCombinations.isEmpty)
        XCTAssertFalse(model.cartSearchSuggestions.isEmpty)
    }

    func testCartAndQuerySuggestCompleteCombinationAtAnotherBranch() async throws {
        let session = SearchFixtureSession(sameBranch: false, cartBranches: ["pizza": "same-branch"], alternativePizzaName: "Pizza Margarita")
        let cart = makeCart(["pizza"])
        let model = try await search("limonada", session: session, cartManager: cart)
        defer { model.cancelCurrentSearch() }
        XCTAssertEqual(model.cartAlternativeCombinations.count, 1)
        let combination = try XCTUnwrap(model.cartAlternativeCombinations.first)
        XCTAssertEqual(combination.branchId, "other-branch")
        XCTAssertEqual(combination.products.map(\.name), ["Pizza Margarita", "Limonada frescura"])
        XCTAssertEqual(combination.totalPrice, 2340)
        XCTAssertEqual(model.cartSearchSuggestions.map(\.id), ["local-lemonade"])
        XCTAssertEqual(cart.localItems.map(\.productId), ["pizza"])
        cart.clearCart()
        XCTAssertTrue(model.cartAlternativeCombinations.isEmpty)
    }

    func testCartAlternativeRequiresPizzaQualifierAndBothProducts() async throws {
        let session = SearchFixtureSession(sameBranch: false, cartBranches: ["pizza": "same-branch"], alternativePizzaName: "Pizza de jamón")
        let model = try await search("limonada", session: session, cartManager: makeCart(["pizza"]))
        defer { model.cancelCurrentSearch() }
        XCTAssertTrue(model.cartAlternativeCombinations.isEmpty)
        XCTAssertFalse(model.cartSearchSuggestions.isEmpty)
    }

    func testCartAlternativesExcludeOriginalBranch() async throws {
        let session = SearchFixtureSession(cartBranches: ["pizza": "same-branch"])
        let model = try await search("limonada", session: session, cartManager: makeCart(["pizza"]))
        defer { model.cancelCurrentSearch() }
        XCTAssertTrue(model.cartAlternativeCombinations.isEmpty)
    }

    func testCartBusinessMatchesAreHighlightedWithoutReplacingGlobalResults() async throws {
        let session = SearchFixtureSession(sameBranch: false, cartBranches: ["pizza": "same-branch"])
        let cart = makeCart(["pizza"])
        let model = try await search("limonada", session: session, cartManager: cart)
        defer { model.cancelCurrentSearch() }
        XCTAssertEqual(model.cartSearchContext?.branchId, "same-branch")
        XCTAssertEqual(model.cartSearchContext?.cartProductNames, ["Pizza Margarita"])
        XCTAssertEqual(model.cartSearchSuggestions.map(\.id), ["local-lemonade"])
        XCTAssertEqual(model.products.map(\.id), ["lemonade"], "Global alternatives must remain available")
        XCTAssertEqual(cart.localItems.map(\.productId), ["pizza"], "Searching must not modify the cart")
    }

    func testCartSuggestionsExcludeProductsAlreadyInCart() async throws {
        let session = SearchFixtureSession(cartBranches: ["pizza": "same-branch", "local-lemonade": "same-branch"])
        let model = try await search("limonada", session: session, cartManager: makeCart(["pizza", "local-lemonade"]))
        defer { model.cancelCurrentSearch() }
        XCTAssertTrue(model.cartSearchSuggestions.isEmpty)
        XCTAssertFalse(model.products.isEmpty)
    }

    func testMixedBranchCartDoesNotClaimOneSharedBusiness() async throws {
        let session = SearchFixtureSession(cartBranches: ["pizza": "same-branch", "foreign": "other-branch"])
        let model = try await search("limonada", session: session, cartManager: makeCart(["pizza", "foreign"]))
        defer { model.cancelCurrentSearch() }
        XCTAssertNil(model.cartSearchContext)
        XCTAssertTrue(model.cartSearchSuggestions.isEmpty)
        XCTAssertFalse(model.products.isEmpty)
    }

    func testCartChangesInvalidateHighlightedResults() async throws {
        let session = SearchFixtureSession(cartBranches: ["pizza": "same-branch", "foreign": "other-branch"])
        let cart = makeCart(["pizza"])
        let model = try await search("limonada", session: session, cartManager: cart)
        defer { model.cancelCurrentSearch() }
        XCTAssertEqual(model.cartSearchSuggestions.map(\.id), ["local-lemonade"])
        cart.addToCart(productId: "foreign")
        await waitForCartSuggestions(model)
        XCTAssertNil(model.cartSearchContext)
        XCTAssertTrue(model.cartSearchSuggestions.isEmpty)
        XCTAssertFalse(model.products.isEmpty)
        cart.clearCart()
        XCTAssertNil(model.cartSearchContext)
        XCTAssertTrue(model.cartSearchSuggestions.isEmpty)
    }

    func testEmptyCartDoesNotMakeRecommendationRequests() async throws {
        let session = SearchFixtureSession(cartBranches: [:])
        let model = try await search("limonada", session: session, cartManager: makeCart([]))
        defer { model.cancelCurrentSearch() }
        XCTAssertFalse(session.didLookUpCart)
        XCTAssertTrue(model.cartSearchSuggestions.isEmpty)
    }

    func testRecommendationFailureDoesNotBreakNormalSearch() async throws {
        let session = SearchFixtureSession(cartBranches: ["pizza": "same-branch"], cartLookupFails: true)
        let model = try await search("limonada", session: session, cartManager: makeCart(["pizza"]))
        defer { model.cancelCurrentSearch() }
        XCTAssertTrue(model.cartSearchSuggestions.isEmpty)
        XCTAssertEqual(model.products.map(\.name), ["Limonada frescura"])
        guard case .success = model.state else { return XCTFail("Normal search must succeed") }
    }

    func testCatalogOnlyBusinessIsNotHighlightedForPurchases() async throws {
        let session = SearchFixtureSession(cartBranches: ["pizza": "same-branch"], cartCatalogOnly: true)
        let result = try await repository(session: session).searchCartSuggestions(query: "limonada", cartProductIds: ["pizza"])
        XCTAssertNil(result)
    }

    func testShowcaseFromAnotherBranchPreventsSharedBusinessClaim() async throws {
        let session = SearchFixtureSession(cartBranches: ["pizza": "same-branch"])
        let result = try await repository(session: session).searchCartSuggestions(
            query: "limonada", cartProductIds: ["pizza"], showcaseBranchIds: ["other-branch"])
        XCTAssertNil(result)
    }

    private func makeCart(_ ids: [String]) -> CartManager {
        let suite = "SearchCartContextTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let cart = CartManager(userDefaults: defaults)
        for id in ids { cart.addToCart(productId: id) }
        return cart
    }

    private func waitForCartSuggestions(_ model: SearchViewModel) async {
        let ready = expectation(description: "Cart suggestions finished")
        let subscription = model.$isLoadingCartSuggestions.filter { !$0 }.prefix(1).sink { _ in ready.fulfill() }
        defer { subscription.cancel() }
        await fulfillment(of: [ready], timeout: 5)
    }

    func testPizzaAndBatidoRunsThroughViewModelAsTwoProducts() async throws {
        let session = SearchFixtureSession(secondTerm: "batido", secondName: "Batido de fresa")
        let model = try await search("pizza y batido", session: session)
        defer { model.cancelCurrentSearch() }
        XCTAssertTrue(model.isShowingCombinationResults)
        XCTAssertEqual(model.combinationIntentResults.map(\.intent), ["pizza", "batido"])
        XCTAssertEqual(model.searchCombinations.first?.products.map(\.name), ["Pizza Margarita", "Batido de fresa"])
        XCTAssertTrue(session.queries.contains("pizza"))
        XCTAssertTrue(session.queries.contains("batido"))
    }

    func testDescribedBatidoInOtherStoreIsShownSeparately() async throws {
        let session = SearchFixtureSession(
            secondTerm: "batido", secondName: "Ensure Nutrition Shake Fresa",
            secondDescription: "Batido nutricional sabor fresa", sameBranch: false)
        let model = try await search("pizza y batido", session: session)
        defer { model.cancelCurrentSearch() }
        XCTAssertTrue(model.searchCombinations.isEmpty)
        XCTAssertEqual(model.combinationIntentResults.count, 2)
        XCTAssertEqual(model.combinationIntentResults.last?.products.first?.name, "Ensure Nutrition Shake Fresa")
    }

    func testNonFoodProductsDoNotRequireKnownProductNames() async throws {
        let session = SearchFixtureSession(
            secondTerm: "champú", secondName: "Champú de coco", firstName: "Perfume Rosa")
        let model = try await search("perfume y champú", session: session)
        defer { model.cancelCurrentSearch() }
        XCTAssertEqual(model.searchCombinations.first?.products.map(\.name), ["Perfume Rosa", "Champú de coco"])
    }

    func testCatalogProductWithIngredientConjunctionKeepsNormalSearch() async throws {
        let session = SearchFixtureSession(firstName: "Pizza de jamón y queso")
        let model = try await search("pizza de jamón y queso", session: session)
        defer { model.cancelCurrentSearch() }
        XCTAssertFalse(model.isShowingCombinationResults)
        XCTAssertEqual(model.products.first?.name, "Pizza de jamón y queso")
    }

    private func search(
        _ query: String, session: SearchFixtureSession, cartManager: CartManager? = nil
    ) async throws -> SearchViewModel {
        let model = SearchViewModel(searchRepository: repository(session: session), cartManager: cartManager ?? .shared)
        let completed = expectation(description: "Search finished: \(query)")
        let subscription = model.$state.sink { state in
            switch state {
            case .success, .empty, .error: completed.fulfill()
            default: break
            }
        }
        defer { subscription.cancel() }
        model.search(query: query)
        await fulfillment(of: [completed], timeout: 5)
        await waitForCartSuggestions(model)
        if case .error(let message) = model.state { XCTFail(message) }
        return model
    }

    func testMargaritaAndLemonadeAreCombinedAtTheSameBranch() async throws {
        let session = SearchFixtureSession()
        let repository = repository(session: session)

        let pizza = try await repository.searchCombinationCandidates(query: "pizza margarita")
        let lemonade = try await repository.searchCombinationCandidates(query: "limonada")
        let combinations = SearchCombinationMatcher.build(
            intents: ["pizza margarita", "limonada"],
            candidatesByIntent: [pizza.candidates, lemonade.candidates])

        XCTAssertEqual(combinations.count, 1)
        XCTAssertEqual(combinations.first?.products.map(\.name), ["Pizza Margarita", "Limonada frescura"])
        XCTAssertEqual(combinations.first?.totalPrice, 2340)
        XCTAssertEqual(session.queries, ["pizza margarita", "limonada"])
    }

    func testCombinationSearchReadsPagesUntilTheCursorRepeats() async throws {
        let session = SearchFixtureSession(endlessCursor: "c1")
        let page = try await repository(session: session).searchCombinationCandidates(query: "pizza")
        XCTAssertEqual(session.queries.count, 2)
        XCTAssertEqual(page.candidates.count, 2)
        XCTAssertTrue(page.didReachPageLimit)
    }

    private func repository(session: SearchFixtureSession) -> SearchRepository {
        SearchRepository(network: session)
    }
}

/// Catálogo falso: ejercita el repositorio, las combinaciones y el ViewModel sin red. El mapeo de las
/// respuestas se prueba en LlegoShared.
@MainActor
private final class SearchFixtureSession: SearchNetwork {
    private(set) var queries: [String] = []
    private(set) var didLookUpCart = false
    let secondTerm: String
    let secondName: String
    let secondDescription: String
    let firstName: String
    let sameBranch: Bool
    let cartBranches: [String: String]?
    let cartLookupFails: Bool
    let cartCatalogOnly: Bool
    let alternativePizzaName: String?
    let pausedBranchIds: Set<String>
    let endlessCursor: String?

    init(
        secondTerm: String = "limonada", secondName: String = "Limonada frescura",
        secondDescription: String = "Limonada natural", firstName: String = "Pizza Margarita",
        sameBranch: Bool = true, cartBranches: [String: String]? = nil,
        cartLookupFails: Bool = false, cartCatalogOnly: Bool = false,
        alternativePizzaName: String? = nil, pausedBranchIds: Set<String> = [], endlessCursor: String? = nil
    ) {
        self.secondTerm = secondTerm
        self.secondName = secondName
        self.secondDescription = secondDescription
        self.firstName = firstName
        self.sameBranch = sameBranch
        self.cartBranches = cartBranches
        self.cartLookupFails = cartLookupFails
        self.cartCatalogOnly = cartCatalogOnly
        self.alternativePizzaName = alternativePizzaName
        self.pausedBranchIds = pausedBranchIds
        self.endlessCursor = endlessCursor
    }

    func products(ids: [String]) async throws -> [SearchCombinationCandidate] {
        didLookUpCart = true
        if cartLookupFails { throw NSError(domain: "GraphQL", code: -1) }
        return ids.compactMap { id in
            guard let branchId = cartBranches?[id] else { return nil }
            return cartProduct(id: id, branchId: branchId, name: id == "pizza" ? firstName : "Limonada frescura")
        }
    }

    func sameBranchProducts(productId: String, limit: Int) async throws -> [SearchCombinationCandidate] {
        [
            cartProduct(id: "pizza", branchId: "same-branch", name: firstName),
            cartProduct(id: "local-lemonade", branchId: "same-branch", name: "Limonada frescura"),
            cartProduct(id: "unavailable-lemonade", branchId: "same-branch", name: "Limonada fría", available: false),
            cartProduct(id: "other-lemonade", branchId: "other-branch", name: "Limonada de otro local")
        ]
    }

    func branch(id: String) async throws -> SearchRepository.CombinationBranch? {
        guard cartBranches != nil else { return nil }
        return .init(
            name: "Restaurante · Calle 1", catalogOnly: cartCatalogOnly,
            acceptingOrders: !pausedBranchIds.contains(id))
    }

    func searchProducts(query: String, first: Int32, after: String?) async throws -> SearchProductsPage {
        queries.append(query)
        return SearchProductsPage(
            candidates: [match(query)], hasNextPage: endlessCursor != nil, endCursor: endlessCursor)
    }

    func searchBoth(query: String) async throws -> ([Product], [StoreWithCoordinates], [String: [ProductGraphQL]]) {
        let product = match(query)
        return (
            [Product(id: product.id, name: product.name, shop: product.businessName, weight: "",
                     price: "\(product.price) \(product.currency)", imageUrl: "")],
            [], [:]
        )
    }

    private func match(_ query: String) -> SearchCombinationCandidate {
        let isPizza = !query.localizedCaseInsensitiveContains(secondTerm)
        return SearchCombinationCandidate(
            id: isPizza ? "pizza" : "lemonade",
            branchId: (isPizza && alternativePizzaName == nil) || sameBranch ? "same-branch" : "other-branch",
            branchName: "Restaurante", businessName: "Restaurante",
            name: isPizza ? (alternativePizzaName ?? firstName) : secondName,
            description: isPizza ? "Pizza con tomate, queso y albahaca" : secondDescription,
            price: isPizza ? 1640 : 700, currency: "CUP", imageUrl: "", availability: true)
    }

    private func cartProduct(
        id: String, branchId: String, name: String, available: Bool = true
    ) -> SearchCombinationCandidate {
        SearchCombinationCandidate(
            id: id, branchId: branchId, branchName: "Restaurante", businessName: "Restaurante", name: name,
            description: name, price: 700, currency: "CUP", imageUrl: "", availability: available)
    }
}
