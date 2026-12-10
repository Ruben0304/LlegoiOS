import SwiftUI
import LlegoShared

@available(iOS 26.0, *)
struct OrderPendingAccessoryCard: View {
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    @ObservedObject var orderManager: OrderManager
    @ObservedObject private var gradientManager = GradientStateManager.shared
    var onTap: () -> Void

    private var storeImageURL: URL? {
        guard let raw = orderManager.currentOrder?.storeImageUrl, !raw.isEmpty else {
            return nil
        }
        return URL(string: raw)
    }

    private var storeName: String {
        orderManager.currentOrder?.restaurantLocation ?? "Tienda"
    }

    /// Si el backend ya informó el estado exacto se usa ese: así "Pendiente de pago"
    /// no se confunde con "Por confirmar" (ambos son `.pending` en OrderManager).
    private var statusText: String {
        orderManager.backendStatus?.displayName ?? orderManager.orderStatus.displayText
    }

    private var needsCustomerAction: Bool {
        orderManager.backendStatus?.requiresCustomerAction == true
    }

    private var statusColor: Color {
        if let backendStatus = orderManager.backendStatus {
            return backendStatus.color
        }
        switch orderManager.orderStatus {
        case .pending:
            return .orange
        case .confirmed:
            return .blue
        case .preparing:
            return .purple
        case .inTransit:
            return gradientManager.currentAccentColor
        case .nearDestination:
            return .llegoAccent
        case .delivered:
            return .green
        case .cancelled:
            return .red
        case .idle:
            return .secondary
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            storeImage
                .frame(width: placement == .inline ? 28 : 36, height: placement == .inline ? 28 : 36)
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .stroke(Color.llegoTertiary.opacity(0.35), lineWidth: 1.5)
                )

            if placement == .inline {
                Text(needsCustomerAction ? "Acción requerida" : "Pedido")
                    .scaledFont(size: 13, weight: .semibold, relativeTo: .footnote)
                    .foregroundColor(.primary)
                    .lineLimit(1)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(needsCustomerAction ? "Acción requerida" : "Pedido")
                        .scaledFont(size: 13, weight: .bold, design: .rounded, relativeTo: .footnote)
                        .foregroundColor(.primary)
                    Text(storeName)
                        .scaledFont(size: 11, weight: .medium, relativeTo: .caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            Text(statusText)
                .scaledFont(size: 11, weight: .bold, relativeTo: .caption)
                .foregroundColor(needsCustomerAction ? .white : statusColor)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(needsCustomerAction ? statusColor : statusColor.opacity(0.14))
                )

            Image(systemName: "chevron.right")
                .scaledFont(size: 11, weight: .semibold, relativeTo: .caption)
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .llegoGlassHighlights()
        .contentShape(Rectangle())
        .onTapGesture {
            onTap()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Pedido en \(storeName): \(statusText)")
        .accessibilityAddTraits(.isButton)
    }

    private var storeImage: some View {
        CachedAsyncImage(
            url: storeImageURL,
            cacheKey: "pending_store_\(orderManager.currentOrder?.id ?? "none")"
        ) { image in
            image
                .resizable()
                .aspectRatio(contentMode: .fill)
        } placeholder: {
            Image("generic_logo")
                .resizable()
                .aspectRatio(contentMode: .fill)
        } failure: {
            Image("generic_logo")
                .resizable()
                .aspectRatio(contentMode: .fill)
        }
    }
}
