import ExportedKotlinPackages
import Foundation
import LlegoShared

@MainActor
final class CreateOrderRepository {
    /// Manda el pedido con el token indicado. Se inyecta en los tests.
    typealias Submit = @MainActor (CheckoutPayload, String) async throws -> CreatedOrder

    private let jsonEncoder = JSONEncoder()
    private let jsonDecoder = JSONDecoder()
    private let pendingCheckout: PendingCheckout
    private let submit: Submit
    private var checkoutKey: String?
    private var checkoutUserID: String?

    init(pendingCheckout: PendingCheckout = PendingCheckout(), submit: Submit? = nil) {
        self.pendingCheckout = pendingCheckout
        self.submit = submit ?? { try await Self.submitToBackend($0, jwt: $1) }
    }

    func clearPendingCheckout() {
        guard let checkoutKey, let checkoutUserID else { return }
        pendingCheckout.clear(for: checkoutKey, userID: checkoutUserID, endpoint: SharedApi.baseURL)
        self.checkoutKey = nil
    }

    func markPaymentStarted() throws -> Bool {
        guard let checkoutKey, let checkoutUserID else { return false }
        return try pendingCheckout.markPaymentStarted(for: checkoutKey, userID: checkoutUserID, endpoint: SharedApi.baseURL)
    }

    func pendingOrder(userID: String) -> (id: String, number: String)? {
        pendingCheckout.pendingOrder(userID: userID, endpoint: SharedApi.baseURL)
    }

    func hasPendingPayload(userID: String) -> Bool {
        pendingCheckout.pendingPayload(userID: userID, endpoint: SharedApi.baseURL) != nil
    }

    // MARK: - Create Order

    func createOrder(
        branchId: String,
        items: [OrderRequestItem],
        fulfillment: FulfillmentPayloadInput = .delivery,
        deliveryAddress: DeliveryAddressInput?,
        paymentMethod: String,
        paymentIntentId: String? = nil,
        comments: String? = nil,
        promoCode: String? = nil,
        scheduledFor: Date? = nil,
        idempotencyKey: String? = nil,
        completion: @escaping @Sendable (Result<CreatedOrder, Error>) -> Void
    ) {
        Task { @MainActor in
            // Un token vacío también es no autenticado: antes caía en una ruta de Apollo sin
            // clave de idempotencia (un doble toque podía crear dos pedidos).
            guard let jwt = AuthManager.shared.getAccessToken(), !jwt.isEmpty else {
                completion(
                    .failure(
                        NSError(
                            domain: "CreateOrderRepository", code: 401,
                            userInfo: [NSLocalizedDescriptionKey: "No autenticado"])))
                return
            }

            // JSON para enviar fulfillment (DELIVERY o PICKUP) y la clave de idempotencia
            createMixedOrder(
                branchId: branchId,
                items: items,
                fulfillment: fulfillment,
                deliveryAddress: deliveryAddress,
                paymentMethod: paymentMethod,
                paymentIntentId: paymentIntentId,
                comments: comments,
                promoCode: promoCode,
                scheduledFor: scheduledFor,
                idempotencyKey: idempotencyKey,
                jwt: jwt,
                completion: completion
            )
        }
    }

    private func createMixedOrder(
        branchId: String,
        items: [OrderRequestItem],
        fulfillment: FulfillmentPayloadInput,
        deliveryAddress: DeliveryAddressInput?,
        paymentMethod: String,
        paymentIntentId: String?,
        comments: String?,
        promoCode: String?,
        scheduledFor: Date?,
        idempotencyKey: String?,
        jwt: String,
        completion: @escaping @Sendable (Result<CreatedOrder, Error>) -> Void
    ) {
        var payload = CheckoutPayload(
            branchId: branchId,
            items: items.map { item in
                .init(
                    quantity: item.quantity,
                    itemType: item.itemType.rawValue,
                    productId: item.productId,
                    comboId: item.comboId,
                    comboSelections: item.comboSelections?.map { selection in
                        .init(
                            slotId: selection.slotId,
                            selectedOptions: selection.selectedOptions.map { option in
                                .init(
                                    productId: option.productId,
                                    quantity: option.quantity,
                                    modifiers: option.modifiers.map { .init(name: $0.name) }
                                )
                            }
                        )
                    },
                    showcaseId: item.showcaseId,
                    requestDescription: item.description
                )
            },
            fulfillment: .init(
                type: fulfillment.type.rawValue,
                pickupBranchId: fulfillment.pickupBranchId,
                pickupWindowId: fulfillment.pickupWindowId
            ),
            deliveryAddress: deliveryAddress.map {
                .init(
                    street: $0.street,
                    latitude: $0.latitude,
                    longitude: $0.longitude,
                    city: $0.city,
                    reference: $0.reference,
                    addressType: $0.addressType,
                    buildingName: $0.buildingName,
                    floor: $0.floor,
                    apartment: $0.apartment,
                    deliveryInstructions: $0.deliveryInstructions
                )
            },
            paymentMethod: paymentMethod,
            paymentIntentId: paymentIntentId,
            comments: comments,
            promoCode: promoCode,
            scheduledFor: scheduledFor.map { iso8601String(from: $0) },
            idempotencyKey: idempotencyKey
        )

        do {
            if idempotencyKey == nil {
                guard let userID = AuthManager.shared.userId, !userID.isEmpty else {
                    throw NSError(domain: "CreateOrderRepository", code: 401,
                                  userInfo: [NSLocalizedDescriptionKey: "No se pudo identificar la sesión"])
                }
                jsonEncoder.outputFormatting = .sortedKeys
                let input = try jsonEncoder.encode(payload)
                payload.idempotencyKey = try pendingCheckout.key(
                    for: input, userID: userID, endpoint: SharedApi.baseURL)
                checkoutUserID = userID
            }
            checkoutKey = payload.idempotencyKey
            send(payload, jwt: jwt, rememberOrder: idempotencyKey == nil, completion: completion)
        } catch {
            completion(.failure(error))
        }
    }

    func recoverPending(userID: String, completion: @escaping @Sendable (Result<CreatedOrder, Error>) -> Void) {
        guard let jwt = AuthManager.shared.getAccessToken(), !jwt.isEmpty,
              let pending = pendingCheckout.pendingPayload(userID: userID, endpoint: SharedApi.baseURL) else {
            completion(.failure(NSError(domain: "CreateOrderRepository", code: -5,
                userInfo: [NSLocalizedDescriptionKey: "No se encontró el pedido pendiente para esta sesión"])))
            return
        }
        do {
            var input = try jsonDecoder.decode(CheckoutPayload.self, from: pending.payload)
            input.idempotencyKey = pending.key
            checkoutKey = pending.key
            checkoutUserID = userID
            send(input, jwt: jwt, rememberOrder: true, completion: completion)
        } catch {
            completion(.failure(error))
        }
    }

    private func send(_ payload: CheckoutPayload, jwt: String, rememberOrder: Bool,
                      completion: @escaping @Sendable (Result<CreatedOrder, Error>) -> Void) {
        let requestUserID = checkoutUserID
        let requestGeneration = AuthManager.shared.sessionGeneration
        SharedApi.deliver(to: completion) { [self] in
            let order = try await submit(payload, jwt)
            guard SessionErrorPolicy.isCurrent(token: jwt, generation: requestGeneration,
                currentToken: AuthManager.shared.getAccessToken(),
                currentGeneration: AuthManager.shared.sessionGeneration) else {
                throw NSError(domain: "CreateOrderRepository", code: 401,
                    userInfo: [NSLocalizedDescriptionKey: "La sesión cambió; revisa Mis pedidos"])
            }
            if rememberOrder, let requestKey = payload.idempotencyKey, let requestUserID {
                try pendingCheckout.rememberOrder(for: requestKey, userID: requestUserID,
                                                  endpoint: SharedApi.baseURL, id: order.id,
                                                  number: order.orderNumber)
            }
            return order
        }
    }

    private static func submitToBackend(_ payload: CheckoutPayload, jwt: String) async throws -> CreatedOrder {
        var code: String?
        do {
            let outcome = try await SharedApi.run(jwt: jwt) {
                tokenType -> ExportedKotlinPackages.cu.llego.shared.checkout.CreateOrderOutcome in
                let outcome = try await ExportedKotlinPackages.cu.llego.shared.api.CheckoutApi.shared.createOrder(
                    accessToken: jwt, tokenType: tokenType, order: payload.shared)
                code = outcome.errorCode
                return outcome
            }
            guard let order = outcome.order else {
                throw NSError(domain: "CreateOrderRepository", code: -4,
                    userInfo: [NSLocalizedDescriptionKey: "No se pudo crear el pedido"])
            }
            return CreatedOrder(
                id: order.id,
                orderNumber: order.orderNumber,
                total: order.total,
                currency: order.currency,
                paymentMethod: order.paymentMethod,
                items: order.lines.map {
                    CreatedOrderItem(productId: $0.productId, name: $0.name, price: $0.price,
                                     quantity: Int($0.quantity), imageUrl: $0.imageUrl ?? "")
                },
                branchName: order.branchName,
                branchImageUrl: order.branchImageUrl,
                deliveryStreet: order.street
            )
        } catch where code != nil {
            throw CreateOrderError(code: code, message: error.localizedDescription)
        }
    }

    /// Converts a Date to ISO 8601 UTC string for the backend (e.g. "2026-04-10T00:00:00.000Z")
    private func iso8601String(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }
}

// MARK: - Input Models

struct OrderRequestItem {
    let itemType: CartOrderItemType
    let quantity: Int
    let productId: String?
    let comboId: String?
    let comboSelections: [OrderRequestComboSlotSelection]?
    let showcaseId: String?
    let description: String?
}

struct OrderRequestComboSlotSelection {
    let slotId: String
    let slotName: String
    let selectedOptions: [OrderRequestComboSelectedOption]
}

struct OrderRequestComboSelectedOption {
    let productId: String
    let quantity: Int
    let modifiers: [OrderRequestComboModifier]
}

struct OrderRequestComboModifier {
    let name: String
}

struct DeliveryAddressInput {
    let street: String
    let city: String?
    let reference: String?
    let latitude: Double
    let longitude: Double
    var addressType: String? = nil
    var buildingName: String? = nil
    var floor: String? = nil
    var apartment: String? = nil
    var deliveryInstructions: String? = nil
}

// MARK: - Result Models

struct CreatedOrder {
    let id: String
    let orderNumber: String
    let total: Double
    let currency: String
    let paymentMethod: String
    let items: [CreatedOrderItem]
    let branchName: String
    let branchImageUrl: String?
    /// Calle de entrega; en una recogida, la de la tienda.
    let deliveryStreet: String

    var formattedTotal: String {
        String(format: "$%.2f", total)
    }
}

struct CreatedOrderItem {
    let productId: String
    let name: String
    let price: Double
    let quantity: Int
    let imageUrl: String
}

/// Contenido del pedido. PendingCheckout guarda este JSON en disco para reintentar con la misma clave:
/// cambiar nombres o campos rompe la recuperación de pedidos ya guardados.
struct CheckoutPayload: Codable {
    let branchId: String
    let items: [Item]
    let fulfillment: Fulfillment
    let deliveryAddress: DeliveryAddress?
    let paymentMethod: String
    let paymentIntentId: String?
    let comments: String?
    let promoCode: String?
    let scheduledFor: String?
    // Con la misma clave, el backend devuelve el pedido ya creado en vez de duplicarlo.
    var idempotencyKey: String?

    struct Item: Codable {
        let quantity: Int
        let itemType: String
        let productId: String?
        let comboId: String?
        let comboSelections: [ComboSelection]?
        let showcaseId: String?
        let requestDescription: String?

        enum CodingKeys: String, CodingKey {
            case quantity
            case itemType
            case productId
            case comboId
            case comboSelections
            case showcaseId
            case requestDescription = "description"
        }
    }

    struct ComboSelection: Codable {
        let slotId: String
        let selectedOptions: [SelectedOption]
    }

    struct SelectedOption: Codable {
        let productId: String
        let quantity: Int
        let modifiers: [Modifier]
    }

    struct Modifier: Codable {
        let name: String
    }

    struct DeliveryAddress: Codable {
        let street: String
        let latitude: Double
        let longitude: Double
        let city: String?
        let reference: String?
        let addressType: String?
        let buildingName: String?
        let floor: String?
        let apartment: String?
        let deliveryInstructions: String?
    }

    struct Fulfillment: Codable {
        let type: String
        let pickupBranchId: String?
        let pickupWindowId: String?
    }
}

extension CheckoutPayload {
    private typealias Checkout = ExportedKotlinPackages.cu.llego.shared.checkout

    fileprivate var shared: ExportedKotlinPackages.cu.llego.shared.checkout.CheckoutOrder {
        Checkout.CheckoutOrder(
            branchId: branchId,
            lines: items.map { item in
                Checkout.CheckoutLine(
                    itemType: item.itemType, quantity: Int32(item.quantity), productId: item.productId,
                    comboId: item.comboId,
                    comboSlots: item.comboSelections?.map { slot in
                        Checkout.CheckoutComboSlot(slotId: slot.slotId, options: slot.selectedOptions.map {
                            Checkout.CheckoutComboOption(
                                productId: $0.productId, quantity: Int32($0.quantity),
                                modifierNames: $0.modifiers.map(\.name))
                        })
                    },
                    showcaseId: item.showcaseId, details: item.requestDescription)
            },
            fulfillmentType: fulfillment.type,
            pickupBranchId: fulfillment.pickupBranchId,
            pickupWindowId: fulfillment.pickupWindowId,
            address: deliveryAddress.map {
                Checkout.CheckoutAddress(
                    street: $0.street, latitude: $0.latitude, longitude: $0.longitude, city: $0.city,
                    reference: $0.reference, addressType: $0.addressType, buildingName: $0.buildingName,
                    floor: $0.floor, apartment: $0.apartment, deliveryInstructions: $0.deliveryInstructions)
            },
            paymentMethod: paymentMethod,
            paymentIntentId: paymentIntentId,
            comments: comments,
            promoCode: promoCode,
            scheduledFor: scheduledFor,
            idempotencyKey: idempotencyKey ?? ""
        )
    }
}
