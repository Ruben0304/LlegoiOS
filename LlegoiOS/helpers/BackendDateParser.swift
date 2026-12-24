import ExportedKotlinPackages
import Foundation
import LlegoShared

/// Parsea el scalar `DateTime` del backend. La lógica vive en LlegoShared (`BackendDateParser`).
enum BackendDateParser {
    static func parse(_ raw: String?) -> Date? {
        ExportedKotlinPackages.cu.llego.shared.core.BackendDateParser.shared
            .parseMillis(raw: raw)
            .map { Date(timeIntervalSince1970: Double($0) / 1000) }
    }
}

extension Date {
    /// Fecha larga en español y hora de Cuba, p. ej. "1 de noviembre de 2026".
    var longDateInHavana: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "es_CU")
        formatter.timeZone = BranchHours.timeZone
        formatter.dateFormat = "d 'de' MMMM 'de' yyyy"
        return formatter.string(from: self)
    }
}
