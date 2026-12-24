import ExportedKotlinPackages
import Foundation
import LlegoShared

/// Combos. Las peticiones y su respaldo sin red viven en LlegoShared (`ProductsApi`); aquí solo se adaptan a
/// los modelos de UI.
@MainActor
final class ComboDetailRepository {
    private typealias Api = ExportedKotlinPackages.cu.llego.shared.api.ProductsApi

    func fetchComboDetail(id: String, completion: @escaping @Sendable (Result<ComboDetailGraphQL, Error>) -> Void) {
        SharedApi.deliver(to: completion) {
            let outcome = try await SharedApi.optionallyAuthenticated { jwt, tokenType in
                try await Api.shared.fetchCombo(accessToken: jwt, tokenType: tokenType, comboId: id)
            }
            // Sin error siempre hay combo: lo garantiza ProductsApi.
            guard let combo = outcome.combo else {
                throw NSError(
                    domain: "ComboDetail", code: -1, userInfo: [NSLocalizedDescriptionKey: "Combo no encontrado"])
            }
            return ComboDetailGraphQL(shared: combo)
        }
    }

    func fetchCombosByBranch(branchId: String, completion: @escaping @Sendable (Result<[ComboDetailGraphQL], Error>) -> Void) {
        SharedApi.deliver(to: completion) {
            try await SharedApi.optionallyAuthenticated { jwt, tokenType in
                try await Api.shared.fetchCombosByBranch(accessToken: jwt, tokenType: tokenType, branchId: branchId)
            }.combos.map(ComboDetailGraphQL.init(shared:))
        }
    }
}

extension ComboDetailGraphQL {
    fileprivate init(shared combo: ExportedKotlinPackages.cu.llego.shared.catalog.Combo) {
        self.init(
            id: combo.id,
            branchId: combo.branchId,
            name: combo.name,
            description: combo.details,
            imageUrl: combo.imageUrl,
            currency: combo.currency,
            availability: combo.available,
            discountType: combo.discountType,
            discountValue: combo.discountValue,
            finalPrice: combo.finalPrice,
            savings: combo.savings,
            startingFinalPrice: combo.startingFinalPrice,
            startingSavings: combo.startingSavings,
            branchName: combo.branchName ?? "Tienda",
            branchLogoUrl: combo.branchAvatarUrl,
            representativeProducts: combo.representativeProducts.map {
                ComboRepresentativeProductGraphQL(id: $0.id, name: $0.name, imageUrl: $0.imageUrl)
            },
            slots: combo.slots.map(ComboSlotGraphQL.init(shared:)),
            giftOptions: combo.gifts.map {
                ComboGiftOptionGraphQL(
                    productId: $0.productId,
                    productName: $0.productName ?? "",
                    productImageUrl: $0.productImageUrl ?? ""
                )
            },
            createdAt: combo.createdAtMillis.map { Date(millis: $0).ISO8601Format() } ?? ""
        )
    }
}

extension ComboSlotGraphQL {
    fileprivate init(shared slot: ExportedKotlinPackages.cu.llego.shared.catalog.ComboSlot) {
        self.init(
            id: slot.id,
            name: slot.name,
            description: slot.details,
            minSelections: Int(slot.minSelections),
            maxSelections: Int(slot.maxSelections),
            isFree: slot.isFree,
            displayOrder: Int(slot.displayOrder),
            options: slot.options.map { option in
                ComboOptionGraphQL(
                    productId: option.productId,
                    isDefault: option.isDefault,
                    priceAdjustment: option.priceAdjustment,
                    productName: option.productName ?? "",
                    productImageUrl: option.productImageUrl ?? "",
                    productBasePrice: option.productPrice ?? 0,
                    productCurrency: option.productCurrency ?? "USD",
                    availableModifiers: option.modifiers.map {
                        ComboModifierGraphQL(name: $0.name, priceAdjustment: $0.priceAdjustment)
                    }
                )
            }
        )
    }
}

// MARK: - GraphQL Models

struct ComboDetailGraphQL: Identifiable, Sendable, Equatable {
    let id: String
    let branchId: String
    let name: String
    let description: String
    let imageUrl: String?
    let currency: String
    let availability: Bool
    let discountType: String
    let discountValue: Double
    /// Price after discount applied
    let finalPrice: Double
    /// Amount saved by this combo
    let savings: Double
    /// Minimum possible final price across all slot option combinations
    let startingFinalPrice: Double?
    /// Minimum savings across all combinations
    let startingSavings: Double?
    let branchName: String
    let branchLogoUrl: String?
    let representativeProducts: [ComboRepresentativeProductGraphQL]
    let slots: [ComboSlotGraphQL]
    let giftOptions: [ComboGiftOptionGraphQL]
    let createdAt: String

    /// Base price (before discount) = finalPrice + savings
    var basePrice: Double { finalPrice + savings }

    /// Starting base price across all option combinations
    var startingBasePrice: Double? {
        guard let startingFinalPrice, let startingSavings else { return nil }
        return startingFinalPrice + startingSavings
    }

    var hasDiscount: Bool { savings > 0.009 }
    var hasFreeSlots: Bool { slots.contains { $0.isFree } }
    var hasGifts: Bool { !giftOptions.isEmpty }

    var comboKind: ComboKind {
        if hasGifts { return .withGifts }
        if hasFreeSlots { return .withFreeSlots }
        switch discountType.uppercased() {
        case "PERCENTAGE", "FIXED": return .discounted
        default: return .bundle
        }
    }
}

enum ComboKind: Sendable, Equatable {
    case discounted    // PERCENTAGE or FIXED discount on paid slots
    case withGifts     // store-selected gift products (free, not selectable)
    case withFreeSlots // user-selected slots that are free/included
    case bundle        // plain bundle, no discount, no gifts, all paid
}

struct ComboRepresentativeProductGraphQL: Identifiable, Sendable, Equatable {
    let id: String
    let name: String
    let imageUrl: String
}

struct ComboSlotGraphQL: Identifiable, Sendable, Equatable {
    let id: String
    let name: String
    let description: String?
    let minSelections: Int
    let maxSelections: Int
    let isFree: Bool
    let displayOrder: Int
    let options: [ComboOptionGraphQL]

    var isRequired: Bool { minSelections > 0 }
}

struct ComboOptionGraphQL: Sendable, Equatable {
    let productId: String
    let isDefault: Bool
    let priceAdjustment: Double
    let productName: String
    let productImageUrl: String
    let productBasePrice: Double
    let productCurrency: String
    let availableModifiers: [ComboModifierGraphQL]

    var effectivePrice: Double {
        productBasePrice + priceAdjustment
    }
}

struct ComboModifierGraphQL: Sendable, Equatable {
    let name: String
    let priceAdjustment: Double
}

struct ComboGiftOptionGraphQL: Identifiable, Sendable, Equatable {
    let productId: String
    let productName: String
    let productImageUrl: String
    var id: String { productId }
}
