import ExportedKotlinPackages
import Foundation
import LlegoShared

/// Direcciones guardadas. Las peticiones viven en LlegoShared (`ProfileApi`); aquí se adaptan al modelo
/// de UI y se refleja el resultado en el usuario de `AuthManager`.
@MainActor
final class SavedAddressRepository {
    private typealias Api = ExportedKotlinPackages.cu.llego.shared.api.ProfileApi

    func addSavedAddress(
        jwt: String, input: ExportedKotlinPackages.cu.llego.shared.account.NewSavedAddress
    ) async throws -> [SavedAddress] {
        nonisolated(unsafe) let input = input  // Objeto de Kotlin inmutable: se puede compartir entre hilos.
        return try await addresses(jwt: jwt) {
            try await Api.shared.addSavedAddress(accessToken: jwt, tokenType: $0, address: input)
        }
    }

    func removeSavedAddress(jwt: String, id: String) async throws -> [SavedAddress] {
        try await addresses(jwt: jwt) {
            try await Api.shared.removeSavedAddress(accessToken: jwt, tokenType: $0, addressId: id)
        }
    }

    func setDefaultAddress(jwt: String, id: String) async throws -> [SavedAddress] {
        try await addresses(jwt: jwt) {
            try await Api.shared.setDefaultAddress(accessToken: jwt, tokenType: $0, addressId: id)
        }
    }

    private func addresses(
        jwt: String,
        _ request: (String?) async throws -> ExportedKotlinPackages.cu.llego.shared.account.SavedAddressesOutcome
    ) async throws -> [SavedAddress] {
        let outcome = try await SharedApi.run(jwt: jwt, request)
        let addresses = outcome.addresses.map(SavedAddress.init(shared:))
        updateCurrentUser(savedAddresses: addresses, defaultAddressId: outcome.defaultAddressId)
        return addresses
    }

    private func updateCurrentUser(savedAddresses: [SavedAddress], defaultAddressId: String?) {
        guard let user = AuthManager.shared.currentUser else { return }

        let updatedUser = User(
            id: user.id,
            email: user.email,
            fullName: user.fullName,
            username: user.username,
            phone: user.phone,
            role: user.role,
            appleUserId: user.appleUserId,
            avatar: user.avatar,
            avatarUrl: user.avatarUrl,
            savedAddresses: savedAddresses,
            defaultAddressId: defaultAddressId,
            scheduledDeletionAt: user.scheduledDeletionAt
        )
        AuthManager.shared.applyCurrentUser(updatedUser)
    }
}

extension SavedAddress {
    init(shared address: ExportedKotlinPackages.cu.llego.shared.account.SavedAddress) {
        self.init(
            id: address.id,
            label: address.label,
            street: address.street,
            city: address.city,
            reference: address.reference,
            addressType: address.addressType,
            buildingName: address.buildingName,
            floor: address.floor,
            apartment: address.apartment,
            deliveryInstructions: address.deliveryInstructions,
            latitude: address.latitude,
            longitude: address.longitude
        )
    }
}
