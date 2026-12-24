import ExportedKotlinPackages
import Foundation
import LlegoShared
import UIKit

@MainActor
class CartRepository {
    private typealias Api = ExportedKotlinPackages.cu.llego.shared.api.CheckoutApi
    private typealias Products = ExportedKotlinPackages.cu.llego.shared.api.ProductsApi

    private let cartManager = CartManager.shared
    private let authManager = AuthManager.shared

    // MARK: - GraphQL Fetching

    /// Obtener datos completos de los productos en el carrito desde GraphQL
    func fetchCartProducts(
        completion: @escaping @Sendable (Result<[CartProductGraphQL], Error>) -> Void
    ) {
        let localItems = cartManager.localItems

        // Si no hay items, retornar array vacío
        guard !localItems.isEmpty else {
            completion(.success([]))
            return
        }

        let productIds = localItems.reduce(into: (ids: [String](), seen: Set<String>())) {
            partial, item in
            if partial.seen.insert(item.productId).inserted {
                partial.ids.append(item.productId)
            }
        }.ids
        SharedApi.deliver(to: completion) {
            let products = try await SharedApi.optionallyAuthenticated {
                try await Products.shared.fetchProductsByIds(accessToken: $0, tokenType: $1, ids: productIds)
            }.products

            // Combina los productos del backend con las cantidades locales.
            // Soporta múltiples líneas para el mismo productId con variantes distintas.
            let productsById = Dictionary(
                uniqueKeysWithValues: products.map { ($0.id, $0) })
            return localItems.compactMap { localItem -> CartProductGraphQL? in
                guard let productNode = productsById[localItem.productId] else {
                    print(
                        "⚠️ CartRepository: Product \(localItem.productId) no longer available in backend response"
                    )
                    return nil
                }

                let selected = localItem.selectedVariants
                let computedUnit = NSDecimalNumber(
                    decimal: computeFinalUnitPrice(
                        base: Decimal(productNode.price), selected: selected)
                ).doubleValue
                let resolvedBase = localItem.basePrice ?? productNode.price
                let resolvedUnit = localItem.finalUnitPrice ?? computedUnit
                let resolvedTotal = resolvedUnit * Double(localItem.quantity)

                return CartProductGraphQL(
                    id: localItem.cartItemId,
                    cartItemId: localItem.cartItemId,
                    productId: productNode.id,
                    comboGroupId: localItem.comboGroupId,
                    comboId: localItem.comboId,
                    comboName: localItem.comboName,
                    comboComponentSlotId: localItem.comboComponentSlotId,
                    comboComponentSlotName: localItem.comboComponentSlotName,
                    comboComponentOrder: localItem.comboComponentOrder,
                    comboModifierNames: localItem.comboModifierNames,
                    branchId: productNode.branchId,
                    name: productNode.name,
                    description: "",
                    weight: productNode.weight ?? "",
                    basePrice: resolvedBase,
                    finalUnitPrice: resolvedUnit,
                    finalTotalPrice: resolvedTotal,
                    currency: productNode.currency,
                    convertedPrice: productNode.convertedPrice,
                    convertedCurrency: productNode.convertedCurrency,
                    exchangeRate: productNode.exchangeRate.map { Int($0) },
                    image: productNode.imageUrl,
                    availability: productNode.available,
                    quantity: localItem.quantity,
                    businessName: productNode.business?.name ?? "Tienda",
                    selectedVariants: selected
                )
            }
        }
    }

    // MARK: - Delivery Fee Estimation

    /// Obtener moneda aceptada por la sucursal (CUP, USD, BOTH) y su tasa de cambio
    func fetchBranchAcceptedCurrency(
        branchId: String,
        completion: @escaping @Sendable (Result<BranchCurrencyInfo, Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            let info = try await self.branchInfo(branchId)
            return BranchCurrencyInfo(
                acceptedCurrency: info.acceptedCurrency, exchangeRate: info.exchangeRate.map { Int($0) })
        }
    }

    /// Siempre va a la red: la tienda puede haber cambiado desde que el usuario vio su ficha.
    private func branchInfo(_ branchId: String) async throws
        -> ExportedKotlinPackages.cu.llego.shared.checkout.BranchCheckoutInfo
    {
        let info = try await SharedApi.optionallyAuthenticated {
            try await Api.shared.fetchBranchInfo(accessToken: $0, tokenType: $1, branchId: branchId)
        }.info
        guard let info else {
            throw NSError(domain: "CartRepository", code: -1,
                          userInfo: [NSLocalizedDescriptionKey: "No se encontró la sucursal"])
        }
        return info
    }

    /// Horario y si la sucursal acepta pedidos, para validar el checkout; nil si ya no existe.
    /// Va siempre a la red: la tienda puede haber pausado los pedidos desde que el usuario vio su ficha.
    func fetchBranchOrderingInfo(
        branchId: String,
        completion: @escaping @Sendable (Result<BranchOrderingInfo?, Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            try await SharedApi.optionallyAuthenticated {
                try await ExportedKotlinPackages.cu.llego.shared.api.BranchesApi.shared.fetchBranchDetail(
                    accessToken: $0, tokenType: $1, id: branchId)
            }.branch.map {
                BranchOrderingInfo(schedule: BranchSchedule(shared: $0.schedule), acceptingOrders: $0.acceptingOrders)
            }
        }
    }

    /// Obtener businessId + nombre de una sucursal para scope de KYC por merchant.
    func fetchBranchBusinessContext(
        branchId: String,
        completion:
            @escaping @Sendable (
                Result<(businessId: String, branchId: String, branchName: String), Error>
            ) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            let info = try await self.branchInfo(branchId)
            return (businessId: info.businessId, branchId: info.branchId, branchName: info.name)
        }
    }

    /// Estimar el costo de envío para una sucursal hasta la dirección del pedido.
    /// Con coordenadas se estima para esa dirección (el pedido cobra el envío según su
    /// deliveryAddress); sin ellas, el backend usa la ubicación guardada del usuario.
    func estimateDeliveryFee(
        branchId: String,
        deliveryLatitude: Double? = nil,
        deliveryLongitude: Double? = nil,
        completion: @escaping @Sendable (Result<DeliveryFeeEstimate, Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            let fee = try await SharedApi.authenticated {
                try await Api.shared.estimateDeliveryFee(
                    accessToken: $0, tokenType: $1, branchId: branchId,
                    latitude: deliveryLatitude, longitude: deliveryLongitude)
            }.fee
            guard let fee else {
                throw NSError(domain: "CartRepository", code: -2,
                              userInfo: [NSLocalizedDescriptionKey: "No se recibieron datos de envío"])
            }
            return DeliveryFeeEstimate(
                deliveryFee: fee.amount, currency: fee.currency, distanceKm: fee.distanceKm,
                zoneName: fee.zoneName, branchId: fee.branchId, branchName: fee.branchName)
        }
    }

    // MARK: - Service Fee Rate

    /// Obtener la tasa de cargo de servicio configurada en el backend
    func fetchServiceFeeRate(
        completion: @escaping @Sendable (Result<Double, Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            try await SharedApi.run(jwt: nil) { _ in try await Api.shared.fetchServiceFeeRate() }.rate
        }
    }

    /// Obtener la tasa de cargo de servicio reducida (tras ver promociones)
    func fetchDiscountedServiceFeeRate(
        completion: @escaping @Sendable (Result<Double, Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            try await SharedApi.run(jwt: nil) { _ in try await Api.shared.fetchDiscountedServiceFeeRate() }.rate
        }
    }

    // MARK: - AI Suggestions

    /// Obtener todos los productos de un branch para enviar a Apple Intelligence
    func fetchAllBranchProducts(
        branchId: String,
        completion: @escaping @Sendable (Result<[BranchProduct], Error>) -> Void
    ) {
        let branchType = BranchTypeManager.shared.selectedType.rawValue
        SharedApi.deliver(to: completion) {
            try await SharedApi.optionallyAuthenticated {
                try await Products.shared.fetchProducts(
                    accessToken: $0, tokenType: $1, first: 100, after: nil, branchId: branchId, categoryId: nil,
                    availableOnly: true, branchType: branchType, radiusKm: nil, cacheFallback: false)
            }.products.map { BranchProduct($0) }
        }
    }

    /// Filtrar productos por IDs devueltos por Apple Intelligence
    func filterProductsByIds(
        productIds: [String],
        allProducts: [BranchProduct]
    ) -> [Product] {
        let productsDict = Dictionary(uniqueKeysWithValues: allProducts.map { ($0.id, $0) })

        return productIds.compactMap { id in
            guard let product = productsDict[id] else { return nil }
            return Product(
                id: product.id,
                name: product.name,
                shop: product.businessName,
                shopLogoUrl: "",
                weight: product.currency,
                price: "\(product.currency) \(product.price)",
                imageUrl: product.imageUrl
            )
        }
    }

    struct BranchProduct: Sendable {
        let id: String
        let name: String
        let price: Double
        let currency: String
        let imageUrl: String
        let businessName: String

        init(_ product: ExportedKotlinPackages.cu.llego.shared.catalog.Product) {
            id = product.id
            name = product.name
            price = product.price
            currency = product.currency
            imageUrl = product.imageUrl
            businessName = product.business?.name ?? "Tienda"
        }
    }

    // MARK: - Cloud AI Recommendations

    /// Obtener recomendaciones de productos desde la API de Llego en la nube
    /// - Parameters:
    ///   - productIds: IDs de los productos en el carrito
    ///   - limit: Número máximo de recomendaciones (default: 6)
    ///   - completion: Callback con el resultado
    func fetchCloudRecommendations(
        productIds: [String],
        limit: Int = 6,
        completion: @escaping @Sendable (Result<[Product], Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            try await SharedApi.optionallyAuthenticated {
                try await Api.shared.fetchRecommendations(
                    accessToken: $0, tokenType: $1, productIds: productIds, limit: Int32(limit))
            }.products.map {
                Product(
                    id: $0.id, name: $0.name,
                    shop: "Tienda",  // La recomendación no incluye la tienda
                    shopLogoUrl: "", weight: $0.currency, price: "\($0.currency) \($0.price)",
                    imageUrl: $0.imageUrl)
            }
        }
    }

    // MARK: - Payment Validation

    /// Validar imagen de transferencia bancaria usando OCR (Gemini)
    /// - Parameters:
    ///   - image: Imagen del comprobante de pago
    ///   - completion: Callback con el resultado de la validación
    func validatePaymentImage(
        image: UIImage,
        transferId: String,
        completion: @escaping @Sendable (Result<PaymentValidationResult, Error>) -> Void
    ) {
        print("🔍 CartRepository: Validating payment image...")

        // Convertir UIImage a datos JPEG
        guard let imageData = image.jpegData(compressionQuality: 0.85) else {
            print("❌ Error: No se pudo convertir la imagen a datos JPEG")
            completion(
                .failure(
                    NSError(
                        domain: "CartRepository",
                        code: -1,
                        userInfo: [NSLocalizedDescriptionKey: "No se pudo procesar la imagen"]
                    )))
            return
        }

        print("✅ Imagen convertida a JPEG: \(imageData.count) bytes")

        guard !transferId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            completion(
                .failure(
                    NSError(
                        domain: "CartRepository",
                        code: -2,
                        userInfo: [
                            NSLocalizedDescriptionKey:
                                "El identificador de transferencia está vacío"
                        ]
                    )))
            return
        }

        guard
            let url = URL(
                string: "https://llego-dev.suncarsrl.com/payments/validate")
        else {
            completion(
                .failure(
                    NSError(
                        domain: "CartRepository",
                        code: -3,
                        userInfo: [NSLocalizedDescriptionKey: "URL de validación inválida"]
                    )))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"

        let boundary = "Boundary-\(UUID().uuidString)"
        request.setValue(
            "multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        if let authorization = AuthManager.shared.getAuthorizationHeader() {
            request.setValue(authorization, forHTTPHeaderField: "Authorization")
        } else {
            print("⚠️ No hay token de autenticación, se enviará sin Authorization header")
        }

        // Construir cuerpo multipart/form-data
        var body = Data()
        let lineBreak = "\r\n"

        body.appendString("--\(boundary)\(lineBreak)")
        body.appendString(
            "Content-Disposition: form-data; name=\"transfer_id\"\(lineBreak)\(lineBreak)")
        body.appendString("\(transferId)\(lineBreak)")

        body.appendString("--\(boundary)\(lineBreak)")
        body.appendString(
            "Content-Disposition: form-data; name=\"file\"; filename=\"comprobante.jpg\"\(lineBreak)"
        )
        body.appendString("Content-Type: image/jpeg\(lineBreak)\(lineBreak)")
        body.append(imageData)
        body.appendString("\(lineBreak)")
        body.appendString("--\(boundary)--\(lineBreak)")

        request.httpBody = body
        request.timeoutInterval = 60

        print("📤 Enviando upload multipart al endpoint REST...")

        Task { @MainActor in
            do {
                let (data, response) = try await AuthenticatedURLSession.data(for: request)
                guard let httpResponse = response as? HTTPURLResponse else {
                    throw NSError(domain: "CartRepository", code: -4,
                                  userInfo: [NSLocalizedDescriptionKey: "Respuesta inválida del servidor"])
                }
                let decoder = JSONDecoder()
                decoder.keyDecodingStrategy = .convertFromSnakeCase
                guard (200...299).contains(httpResponse.statusCode) else {
                    let message = (try? decoder.decode(PaymentValidationErrorResponse.self, from: data).message)
                        ?? String(data: data, encoding: .utf8) ?? "Respuesta desconocida"
                    throw NSError(domain: "CartRepository", code: httpResponse.statusCode,
                                  userInfo: [NSLocalizedDescriptionKey: message])
                }
                completion(.success(try decoder.decode(PaymentValidationResult.self, from: data)))
            } catch {
                completion(.failure(error))
            }
        }
    }

    func fetchCloudCandidates(
        productIds: [String],
        limit: Int = 20,
        completion: @escaping @Sendable (Result<[Product], Error>) -> Void
    ) {
        fetchCloudRecommendations(productIds: productIds, limit: limit, completion: completion)
    }

    // MARK: - Branch Products for Apple Intelligence

    struct BranchProductForAI {
        let id: String
        let name: String
        let description: String
        let price: Double
        let currency: String
        let imageUrl: String
    }

    /// Obtiene productos del mismo branch usando la query `productsFromSameBranch`,
    /// para enviar a Apple Intelligence y generar recomendaciones locales.
    /// - Parameter productId: ID de cualquier producto del carrito (el backend retorna productos del mismo branch)
    func fetchBranchProductsForAI(
        productId: String,
        limit: Int = 50,
        completion: @escaping @Sendable (Result<[BranchProductForAI], Error>) -> Void
    ) {
        SharedApi.deliver(to: completion) {
            try await SharedApi.optionallyAuthenticated {
                try await Api.shared.fetchSameBranchProducts(
                    accessToken: $0, tokenType: $1, productId: productId, limit: Int32(limit))
            }.products.map {
                BranchProductForAI(
                    id: $0.id, name: $0.name, description: $0.details ?? "", price: $0.price,
                    currency: $0.currency, imageUrl: $0.imageUrl)
            }
        }
    }
}

// MARK: - Models

/// Item del carrito guardado localmente (solo id + cantidad)
struct CartItemLocal: Codable, Sendable {
    var cartItemId: String
    let productId: String
    var quantity: Int
    var selectedVariants: [SelectedVariantOption]
    var comboGroupId: String?
    var comboId: String?
    var comboName: String?
    var comboComponentSlotId: String?
    var comboComponentSlotName: String?
    var comboComponentOrder: Int?
    var comboModifierNames: [String]
    var basePrice: Double?
    var finalUnitPrice: Double?
    var finalTotalPrice: Double

    enum CodingKeys: String, CodingKey {
        case cartItemId
        case productId
        case quantity
        case selectedVariants
        case comboGroupId
        case comboId
        case comboName
        case comboComponentSlotId
        case comboComponentSlotName
        case comboComponentOrder
        case comboModifierNames
        case basePrice
        case finalUnitPrice
        case finalTotalPrice
    }

    init(
        productId: String,
        quantity: Int,
        selectedVariants: [SelectedVariantOption] = [],
        comboGroupId: String? = nil,
        comboId: String? = nil,
        comboName: String? = nil,
        comboComponentSlotId: String? = nil,
        comboComponentSlotName: String? = nil,
        comboComponentOrder: Int? = nil,
        comboModifierNames: [String] = [],
        basePrice: Double? = nil,
        finalUnitPrice: Double? = nil,
        finalTotalPrice: Double? = nil,
        cartItemId: String? = nil
    ) {
        self.productId = productId
        self.quantity = quantity
        self.selectedVariants = selectedVariants
        self.comboGroupId = comboGroupId
        self.comboId = comboId
        self.comboName = comboName
        self.comboComponentSlotId = comboComponentSlotId
        self.comboComponentSlotName = comboComponentSlotName
        self.comboComponentOrder = comboComponentOrder
        self.comboModifierNames = comboModifierNames
        self.basePrice = basePrice
        self.finalUnitPrice = finalUnitPrice
        let resolvedId =
            cartItemId
            ?? Self.buildCartItemId(productId: productId, selectedVariants: selectedVariants)
        self.cartItemId = resolvedId
        let resolvedUnit = finalUnitPrice ?? basePrice ?? 0
        self.finalTotalPrice = finalTotalPrice ?? (resolvedUnit * Double(quantity))
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        productId = try container.decode(String.self, forKey: .productId)
        quantity = try container.decode(Int.self, forKey: .quantity)
        selectedVariants =
            try container.decodeIfPresent([SelectedVariantOption].self, forKey: .selectedVariants)
            ?? []
        comboGroupId = try container.decodeIfPresent(String.self, forKey: .comboGroupId)
        comboId = try container.decodeIfPresent(String.self, forKey: .comboId)
        comboName = try container.decodeIfPresent(String.self, forKey: .comboName)
        comboComponentSlotId = try container.decodeIfPresent(
            String.self, forKey: .comboComponentSlotId)
        comboComponentSlotName = try container.decodeIfPresent(
            String.self, forKey: .comboComponentSlotName)
        comboComponentOrder = try container.decodeIfPresent(Int.self, forKey: .comboComponentOrder)
        comboModifierNames =
            try container.decodeIfPresent([String].self, forKey: .comboModifierNames) ?? []
        basePrice = try container.decodeIfPresent(Double.self, forKey: .basePrice)
        finalUnitPrice = try container.decodeIfPresent(Double.self, forKey: .finalUnitPrice)
        let decodedId = try container.decodeIfPresent(String.self, forKey: .cartItemId)
        cartItemId =
            decodedId
            ?? Self.buildCartItemId(productId: productId, selectedVariants: selectedVariants)
        let decodedTotal = try container.decodeIfPresent(Double.self, forKey: .finalTotalPrice)
        let resolvedUnit = finalUnitPrice ?? basePrice ?? 0
        finalTotalPrice = decodedTotal ?? (resolvedUnit * Double(quantity))
    }

    static func buildCartItemId(productId: String, selectedVariants: [SelectedVariantOption])
        -> String
    {
        guard !selectedVariants.isEmpty else {
            return productId
        }
        let signature =
            selectedVariants
            .sorted { lhs, rhs in
                if lhs.listId == rhs.listId {
                    return lhs.optionName < rhs.optionName
                }
                return lhs.listId < rhs.listId
            }
            .map { selected in
                let optionKey = selected.optionId ?? selected.optionName
                return "\(selected.listId):\(optionKey)"
            }
            .joined(separator: "|")
        return "\(productId)::\(signature)"
    }
}

/// Estimación de costo de envío desde el backend
struct DeliveryFeeEstimate: Sendable {
    let deliveryFee: Double
    let currency: String
    let distanceKm: Double
    let zoneName: String?
    let branchId: String
    let branchName: String
}

/// Producto completo del carrito (datos GraphQL + cantidad local)
struct CartProductGraphQL: Identifiable, Sendable {
    let id: String
    let cartItemId: String
    let productId: String
    let comboGroupId: String?
    let comboId: String?
    let comboName: String?
    let comboComponentSlotId: String?
    let comboComponentSlotName: String?
    let comboComponentOrder: Int?
    let comboModifierNames: [String]
    let branchId: String
    let name: String
    let description: String
    let weight: String
    let basePrice: Double
    let finalUnitPrice: Double
    let finalTotalPrice: Double
    let currency: String
    let convertedPrice: Double?
    let convertedCurrency: String?
    let exchangeRate: Int?
    let image: String
    let availability: Bool
    let quantity: Int  // Cantidad del carrito (desde local storage)
    let businessName: String
    let selectedVariants: [SelectedVariantOption]
}

/// Resultado de validación de pago
struct PaymentValidationResult: Decodable, Sendable {
    let matched: Bool
    let message: String
    let detectedTransferId: String?
    let extractedData: ExtractedData?
    let savedPayment: SavedPayment?

    struct ExtractedData: Decodable, Sendable {
        let quienEnvio: String?
        let banco: String?
        let fecha: String?
        let esMensajeBanco: Bool?
        let cantidadTransferida: Double?
        let numeroTransferencia: String?
        let primeros4Tarjeta: String?
        let ultimos4Tarjeta: String?

        private enum CodingKeys: String, CodingKey {
            case quienEnvio
            case banco
            case fecha
            case esMensajeBanco
            case cantidadTransferida
            case numeroTransferencia
            case primeros4Tarjeta
            case ultimos4Tarjeta
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            quienEnvio = try container.decodeIfPresent(String.self, forKey: .quienEnvio)
            banco = try container.decodeIfPresent(String.self, forKey: .banco)
            fecha = try container.decodeIfPresent(String.self, forKey: .fecha)
            esMensajeBanco = try container.decodeIfPresent(Bool.self, forKey: .esMensajeBanco)
            cantidadTransferida = container.decodeFlexibleDouble(forKey: .cantidadTransferida)
            numeroTransferencia = try container.decodeIfPresent(
                String.self, forKey: .numeroTransferencia)
            primeros4Tarjeta = try container.decodeIfPresent(String.self, forKey: .primeros4Tarjeta)
            ultimos4Tarjeta = try container.decodeIfPresent(String.self, forKey: .ultimos4Tarjeta)
        }
    }

    struct SavedPayment: Decodable, Sendable {
        let id: String?
        let quienEnvio: String?
        let banco: String?
        let fecha: String?
        let esMensajeBanco: Bool?
        let cantidadTransferida: Double?
        let numeroTransferencia: String?
        let primeros4Tarjeta: String?
        let ultimos4Tarjeta: String?

        private enum CodingKeys: String, CodingKey {
            case id = "_id"
            case quienEnvio
            case banco
            case fecha
            case esMensajeBanco
            case cantidadTransferida
            case numeroTransferencia
            case primeros4Tarjeta
            case ultimos4Tarjeta
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decodeIfPresent(String.self, forKey: .id)
            quienEnvio = try container.decodeIfPresent(String.self, forKey: .quienEnvio)
            banco = try container.decodeIfPresent(String.self, forKey: .banco)
            fecha = try container.decodeIfPresent(String.self, forKey: .fecha)
            esMensajeBanco = try container.decodeIfPresent(Bool.self, forKey: .esMensajeBanco)
            cantidadTransferida = container.decodeFlexibleDouble(forKey: .cantidadTransferida)
            numeroTransferencia = try container.decodeIfPresent(
                String.self, forKey: .numeroTransferencia)
            primeros4Tarjeta = try container.decodeIfPresent(String.self, forKey: .primeros4Tarjeta)
            ultimos4Tarjeta = try container.decodeIfPresent(String.self, forKey: .ultimos4Tarjeta)
        }
    }
}

private struct PaymentValidationErrorResponse: Decodable {
    let message: String
}

extension Data {
    fileprivate mutating func appendString(_ string: String) {
        if let data = string.data(using: .utf8) {
            append(data)
        }
    }
}

extension KeyedDecodingContainer {
    fileprivate func decodeFlexibleDouble(forKey key: Key) -> Double? {
        if let value = try? decode(Double.self, forKey: key) {
            return value
        }

        if let stringValue = try? decode(String.self, forKey: key) {
            let normalized =
                stringValue
                .replacingOccurrences(of: ",", with: ".")
                .filter { "0123456789.".contains($0) }
            return Double(normalized)
        }

        return nil
    }
}
