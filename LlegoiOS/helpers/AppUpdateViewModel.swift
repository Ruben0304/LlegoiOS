import Combine
import ExportedKotlinPackages
import Foundation
import LlegoShared
import SwiftUI

enum UpdateType {
    case none
    case optional  // Actualización disponible pero no obligatoria
    case required  // Versión instalada < minVersion
    case maintenance  // Servidor en mantenimiento
}

@MainActor
class AppUpdateViewModel: ObservableObject {
    static let shared = AppUpdateViewModel()

    @Published var showUpdateAlert = false
    @Published var updateType: UpdateType = .none
    @Published var appConfig: AppConfigData?
    @Published var isChecking = false

    private let repository = AppUpdateRepository()
    private var checkTimer: Timer?
    private let checkInterval: TimeInterval = 3600 // Verificar cada hora

    private init() {}

    // MARK: - Check for Updates
    func checkForUpdates(force: Bool = false) {
        guard !isChecking else { return }

        Task {
            isChecking = true
            defer { isChecking = false }

            do {
                let config = try await repository.fetchAppConfig()
                self.appConfig = config

                // La decisión (y la comparación de versiones) es la misma que en Android: LlegoShared.
                let action = ExportedKotlinPackages.cu.llego.shared.account.AppUpdatePolicy.shared.resolve(
                    maintenanceEnabled: config.maintenanceEnabled,
                    installedVersion: getCurrentAppVersion(),
                    minVersion: config.minVersion,
                    currentVersion: config.currentVersion,
                    optionalDismissed: !force && hasUserDismissedUpdate(version: config.currentVersion)
                )
                switch action {
                case .maintenance:
                    updateType = .maintenance
                    showUpdateAlert = true
                case .requiredUpdate:
                    // La pantalla es bloqueante y no se puede descartar (ver `canDismiss`).
                    updateType = .required
                    showUpdateAlert = true
                case .optionalUpdate:
                    updateType = .optional
                    showUpdateAlert = true
                default:
                    clearAlert()
                }
            } catch {
                print("❌ Error al verificar actualizaciones: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Start Periodic Check
    func startPeriodicCheck() {
        // Verificar inmediatamente al inicio
        checkForUpdates()

        // Configurar timer para verificaciones periódicas
        checkTimer?.invalidate()
        checkTimer = Timer.scheduledTimer(withTimeInterval: checkInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkForUpdates()
            }
        }
    }

    // MARK: - Stop Periodic Check
    func stopPeriodicCheck() {
        checkTimer?.invalidate()
        checkTimer = nil
    }

    // MARK: - User Actions
    func openAppStore() {
        guard let config = appConfig,
              let url = URL(string: config.storeUrl) else {
            print("❌ URL de App Store no válida")
            return
        }

        if UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url)
        }
    }

    func dismissOptionalUpdate() {
        guard updateType == .optional,
              let version = appConfig?.currentVersion else {
            return
        }

        // Guardar que el usuario descartó esta versión
        saveUserDismissedUpdate(version: version)
        showUpdateAlert = false
        updateType = .none
    }

    func dismissMaintenance() {
        guard updateType == .maintenance else {
            return
        }

        showUpdateAlert = false
        updateType = .none
    }

    /// Quita la pantalla cuando ya no hay nada que mostrar (el backend bajó `minVersion`,
    /// terminó el mantenimiento...). Una actualización obligatoria no se puede descartar
    /// a mano: solo desaparece cuando la versión instalada ya cumple `minVersion`.
    private func clearAlert() {
        updateType = .none
        showUpdateAlert = false
    }

    private func getCurrentAppVersion() -> String {
        return Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    // MARK: - User Defaults
    private func hasUserDismissedUpdate(version: String) -> Bool {
        let key = "dismissedUpdate_\(version)"
        return UserDefaults.standard.bool(forKey: key)
    }

    private func saveUserDismissedUpdate(version: String) {
        let key = "dismissedUpdate_\(version)"
        UserDefaults.standard.set(true, forKey: key)
    }

    // MARK: - Computed Properties
    var updateTitle: String {
        switch updateType {
        case .required:
            return "Actualización Requerida"
        case .optional:
            return "Actualización Disponible"
        case .maintenance:
            return "Mantenimiento"
        case .none:
            return ""
        }
    }

    var updateMessage: String {
        switch updateType {
        case .required:
            return appConfig?.updateMessage ?? "Se requiere actualizar a la versión \(appConfig?.currentVersion ?? "") para continuar usando la app."
        case .optional:
            return appConfig?.updateMessage ?? "Una nueva versión (\(appConfig?.currentVersion ?? "")) está disponible en el App Store."
        case .maintenance:
            return appConfig?.maintenanceMessage ?? "La aplicación está en mantenimiento. Por favor, intenta más tarde."
        case .none:
            return ""
        }
    }

    var changelog: String? {
        return appConfig?.changelog
    }

    var canDismiss: Bool {
        return updateType == .optional || updateType == .maintenance
    }
}
