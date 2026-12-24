import ExportedKotlinPackages
import Foundation
import LlegoShared

/// Fachada Swift sobre `PhoneNumberNormalizer` de LlegoShared (la lógica vive en Kotlin, con tests allí).
/// Mantiene la API de siempre (`Result` y `ValidationError`) para los llamadores de la app.
enum PhoneNumberNormalizer {
    fileprivate typealias Shared = ExportedKotlinPackages.cu.llego.shared.core.PhoneNumberNormalizer
    fileprivate typealias SharedError = ExportedKotlinPackages.cu.llego.shared.core.PhoneError

    enum ValidationError: LocalizedError, Equatable {
        case invalidCharacters
        case invalidCubanNumber
        case invalidInternationalNumber

        var errorDescription: String? { shared.message }

        private var shared: SharedError {
            switch self {
            case .invalidCharacters: return .invalidCharacters
            case .invalidCubanNumber: return .invalidCubanNumber
            case .invalidInternationalNumber: return .invalidInternationalNumber
            }
        }

        fileprivate init(_ error: SharedError) {
            switch error {
            case .invalidCharacters: self = .invalidCharacters
            case .invalidCubanNumber: self = .invalidCubanNumber
            case .invalidInternationalNumber: self = .invalidInternationalNumber
            @unknown default: self = .invalidInternationalNumber
            }
        }
    }

    /// - Returns: `""` si la entrada está vacía (borrar el teléfono); si no, el número normalizado
    ///   (`"+53XXXXXXXX"` para Cuba o `"+<código><número>"` para otros países).
    static func normalize(_ input: String) -> Result<String, ValidationError> {
        let result = Shared.shared.normalize(input: input)
        if let error = result.error { return .failure(ValidationError(error)) }
        return .success(result.phone ?? "")
    }

    /// Variante tolerante para flujos donde el teléfono es opcional y no se muestra error (registro).
    static func normalizedOrOriginal(_ input: String) -> String {
        Shared.shared.normalizedOrOriginal(input: input)
    }
}
