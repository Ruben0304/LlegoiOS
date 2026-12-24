import ExportedKotlinPackages
import Foundation
import LlegoShared

/// Configuración de la app: adapta `AppApi` (LlegoShared) al modelo de UI.
@MainActor
final class AppUpdateRepository {
    private typealias Api = ExportedKotlinPackages.cu.llego.shared.api.AppApi

    // MARK: - Fetch App Config
    func fetchAppConfig() async throws -> AppConfigData {
        let outcome = try await SharedApi.run(jwt: nil) { _ in
            try await Api.shared.fetchAppConfig()
        }
        // `AppApi` informa la configuración ausente como error, así que sin error siempre la hay.
        guard let config = outcome.config else { throw URLError(.badServerResponse) }
        return AppConfigData(
            id: config.id,
            minVersion: config.ios.minVersion,
            currentVersion: config.ios.currentVersion,
            storeUrl: config.ios.storeUrl,
            maintenanceEnabled: config.maintenanceEnabled,
            maintenanceMessage: config.maintenanceMessage,
            updateMessage: config.updateMessage,
            changelog: config.changelog,
            releaseDate: config.releaseDate
        )
    }
}

// MARK: - Models
struct AppConfigData {
    let id: String
    let minVersion: String
    let currentVersion: String
    let storeUrl: String
    let maintenanceEnabled: Bool
    let maintenanceMessage: String?
    let updateMessage: String?
    let changelog: String?
    let releaseDate: String
}
