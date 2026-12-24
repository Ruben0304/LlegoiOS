import ExportedKotlinPackages
import Foundation
import LlegoShared

// MARK: - UI Models

struct BranchSchedule: Sendable {
    let days: [DaySchedule]
    let temporaryStatus: BranchTemporaryStatus?
}

struct DaySchedule: Sendable {
    /// 0 = Sunday, 1 = Monday, ..., 6 = Saturday (same as Calendar.weekday - 1)
    let day: Int
    let isOpen: Bool
    let hours: [TimeRange]
}

struct TimeRange: Sendable {
    let open: String   // "HH:MM" 24h
    let close: String  // "HH:MM" 24h
}

/// Override diario del horario (`temporaryStatus` del backend).
///
/// Con `date` aplica solo ese día en hora de Cuba; sin `date` (legacy) aplica siempre.
/// Qué decide (ver `BranchSchedule` en LlegoShared): `temporallyClosed` cierra el día; `openTime` y
/// `closeTime` válidos fijan un horario especial; `temporallyOpen` por sí solo no
/// decide nada y manda el horario semanal.
struct BranchTemporaryStatus: Sendable {
    let temporallyClosed: Bool
    let temporallyOpen: Bool
    let reason: String?
    /// YYYY-MM-DD (hora de Cuba) del día al que aplica; nil en overrides legacy.
    let date: String?
    /// Horario especial "HH:MM" 24h de ese día.
    let openTime: String?
    let closeTime: String?

    init(
        temporallyClosed: Bool, temporallyOpen: Bool, reason: String?,
        date: String? = nil, openTime: String? = nil, closeTime: String? = nil
    ) {
        self.temporallyClosed = temporallyClosed
        self.temporallyOpen = temporallyOpen
        self.reason = reason
        self.date = date
        self.openTime = openTime
        self.closeTime = closeTime
    }

    /// "10:00 – 14:00" para mostrar el horario especial del día, si es válido.
    var specialHoursLabel: String? { shared.specialHoursLabel }
}

// MARK: - Open/Closed Logic

enum BranchOpenStatus: Sendable {
    case openNow
    case closedNow
    case temporarilyClosed(reason: String?)
    case temporarilyOpen(reason: String?)
}

/// Hora de las tiendas. Las reglas de apertura viven en LlegoShared (`BranchSchedule`).
enum BranchHours {
    /// Todas las sucursales están en Cuba: quien pide desde fuera ve el horario de la tienda.
    static let timeZone = TimeZone(identifier: "America/Havana") ?? .current

    /// Día de la semana en Cuba: 0 = domingo ... 6 = sábado, igual que `DaySchedule.day`.
    static func weekday(of date: Date) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.component(.weekday, from: date) - 1
    }

    /// Hora de pared de Cuba en milisegundos, como la espera LlegoShared.
    fileprivate static func cubaMillis(_ date: Date) -> Int64 {
        Int64(((date.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: date))) * 1000).rounded(.down))
    }
}

// MARK: - LlegoShared

private typealias SharedCatalog = ExportedKotlinPackages.cu.llego.shared.catalog

extension BranchTemporaryStatus {
    fileprivate var shared: ExportedKotlinPackages.cu.llego.shared.catalog.BranchTemporaryStatus {
        SharedCatalog.BranchTemporaryStatus(
            temporallyClosed: temporallyClosed, temporallyOpen: temporallyOpen, reason: reason,
            date: date, openTime: openTime, closeTime: closeTime)
    }
}

extension BranchSchedule {
    init(shared schedule: ExportedKotlinPackages.cu.llego.shared.catalog.BranchSchedule) {
        self.init(
            days: schedule.days.map { day in
                DaySchedule(
                    day: Int(day.day), isOpen: day.isOpen,
                    hours: day.hours.map { TimeRange(open: $0.open, close: $0.close) })
            },
            temporaryStatus: schedule.temporaryStatus.map { status in
                BranchTemporaryStatus(
                    temporallyClosed: status.temporallyClosed, temporallyOpen: status.temporallyOpen,
                    reason: status.reason, date: status.date,
                    openTime: status.openTime, closeTime: status.closeTime)
            })
    }

    private var shared: ExportedKotlinPackages.cu.llego.shared.catalog.BranchSchedule {
        SharedCatalog.BranchSchedule(
            days: days.map { day in
                SharedCatalog.DaySchedule(
                    day: Int32(day.day), isOpen: day.isOpen,
                    hours: day.hours.map { SharedCatalog.TimeRange(open: $0.open, close: $0.close) })
            },
            temporaryStatus: temporaryStatus?.shared)
    }

    /// Override que aplica hoy (hora de Cuba), para mostrarlo en la UI. nil si no hay
    /// o si es de otra fecha.
    func applicableTemporaryStatus(at date: Date = Date()) -> BranchTemporaryStatus? {
        shared.applicableTemporaryStatus(cubaMillis: BranchHours.cubaMillis(date)) == nil ? nil : temporaryStatus
    }

    /// ¿Está abierta la sucursal ahora?
    func isOpen(at date: Date = Date()) -> Bool {
        shared.isOpen(cubaMillis: BranchHours.cubaMillis(date))
    }

    /// ¿Está abierta a la hora de un pedido programado? Un override sin fecha se ignora.
    func isOpenForScheduledOrder(at date: Date) -> Bool {
        shared.isOpenForScheduledOrder(cubaMillis: BranchHours.cubaMillis(date))
    }

    func currentStatus(at date: Date = Date()) -> BranchOpenStatus {
        let open = isOpen(at: date)

        guard let status = applicableTemporaryStatus(at: date) else {
            return open ? .openNow : .closedNow
        }
        if status.temporallyClosed {
            return .temporarilyClosed(reason: status.reason)
        }
        if status.specialHoursLabel != nil {
            return open ? .temporarilyOpen(reason: status.reason) : .closedNow
        }
        // temporallyOpen sin horas: no decide, manda el horario normal.
        return open ? .openNow : .closedNow
    }
}

// MARK: - Display Helpers

extension BranchOpenStatus {
    var isOpen: Bool {
        switch self {
        case .openNow, .temporarilyOpen: return true
        case .closedNow, .temporarilyClosed: return false
        }
    }

    var label: String {
        switch self {
        case .openNow:
            return "Abierto"
        case .closedNow:
            return "Cerrado"
        case .temporarilyClosed(let reason):
            if let reason = reason, !reason.isEmpty {
                return "Cerrado · \(reason)"
            }
            return "Cerrado temporalmente"
        case .temporarilyOpen(let reason):
            if let reason = reason, !reason.isEmpty {
                return "Abierto · \(reason)"
            }
            return "Abierto temporalmente"
        }
    }
}
