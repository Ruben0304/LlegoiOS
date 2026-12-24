import Foundation
import XCTest
@testable import LlegoiOS

@MainActor
private final class CheckoutNetworkFixture {
    private(set) var inputs: [Data] = []

    func submit(_ payload: CheckoutPayload, jwt: String) throws -> CreatedOrder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        inputs.append(try encoder.encode(payload))
        if inputs.count == 1 { throw URLError(.timedOut) }
        return CreatedOrder(id: "test-order", orderNumber: "123", total: 11, currency: "CUP",
                            paymentMethod: "pending", items: [], branchName: "Test", branchImageUrl: nil,
                            deliveryStreet: "")
    }
}

@MainActor
final class CreateOrderRecoveryTests: XCTestCase {
    func testTimeoutThenRestartReusesPayloadAndKeyWithoutInitiatingPayment() async throws {
        let suite = "CreateOrderRecoveryTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: directory) }
        let auth = AuthManager.shared
        let originalToken = auth.accessToken
        let originalUser = auth.userId
        defer { auth.accessToken = originalToken; auth.userId = originalUser }
        auth.accessToken = "test-token"
        auth.userId = "test-user"

        let network = CheckoutNetworkFixture()
        let storage = PendingCheckout(defaults: defaults, directory: directory, synchronize: { true })
        let repository = CreateOrderRepository(pendingCheckout: storage, submit: { try network.submit($0, jwt: $1) })
        let item = OrderRequestItem(itemType: .product, quantity: 1, productId: "product", comboId: nil,
                                    comboSelections: nil, showcaseId: nil, description: nil)
        let first: Result<CreatedOrder, Error> = await withCheckedContinuation { continuation in
            repository.createOrder(branchId: "branch", items: [item], deliveryAddress: nil,
                                   paymentMethod: "pending", comments: "test", scheduledFor: Date(timeIntervalSince1970: 123456)) {
                continuation.resume(returning: $0)
            }
        }
        guard case .failure = first else { return XCTFail("Expected a timeout") }

        let restarted = CreateOrderRepository(
            pendingCheckout: PendingCheckout(defaults: defaults, directory: directory, synchronize: { true }),
            submit: { try network.submit($0, jwt: $1) })
        let recovered: Result<CreatedOrder, Error> = await withCheckedContinuation { continuation in
            restarted.recoverPending(userID: "test-user") { continuation.resume(returning: $0) }
        }
        XCTAssertEqual(try recovered.get().id, "test-order")
        let inputs = network.inputs
        XCTAssertEqual(inputs.count, 2)
        XCTAssertEqual(inputs.first, inputs.last)
        let sent = try JSONDecoder().decode(CheckoutPayload.self, from: XCTUnwrap(inputs.last))
        XCTAssertFalse(try XCTUnwrap(sent.idempotencyKey).isEmpty)
        XCTAssertEqual(restarted.pendingOrder(userID: "test-user")?.id, "test-order")
    }
}
