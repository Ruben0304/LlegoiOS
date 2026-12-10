import Combine
import MapKit
import SwiftUI
import LlegoShared

struct OrderTrackingView: View {
    @StateObject private var viewModel: OrderTrackingViewModel
    @State private var region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 23.1136, longitude: -82.3666),
        span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
    )

    init(orderId: String) {
        _viewModel = StateObject(wrappedValue: OrderTrackingViewModel(orderId: orderId))
    }

    var body: some View {
        ZStack {
            if viewModel.isPickupOrder {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()
            } else {
                // Map
                Map(position: mapPositionBinding) {
                    ForEach(mapAnnotations) { item in
                        Annotation("", coordinate: item.coordinate) {
                            annotationView(for: item)
                        }
                    }
                }
                .ignoresSafeArea(edges: .top)
            }

            // Bottom sheet
            VStack {
                Spacer()
                trackingSheet
            }
        }
        .navigationTitle("Seguimiento")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            updateMapRegion()
            viewModel.startPolling()
        }
        .onDisappear {
            viewModel.stopPolling()
        }
        .onReceive(viewModel.$currentDeliveryLocation) { _ in
            updateMapRegion()
        }
    }

    // MARK: - Map Annotations

    private var mapAnnotations: [MapAnnotationItem] {
        var items: [MapAnnotationItem] = []

        if let store = viewModel.storeLocation {
            items.append(MapAnnotationItem(id: "store", coordinate: store, type: .store))
        }

        if let delivery = viewModel.deliveryLocation {
            items.append(MapAnnotationItem(id: "delivery", coordinate: delivery, type: .delivery))
        }

        if let driver = viewModel.currentDeliveryLocation {
            items.append(MapAnnotationItem(id: "driver", coordinate: driver, type: .driver))
        }

        return items
    }

    private func annotationView(for item: MapAnnotationItem) -> some View {
        ZStack {
            Circle()
                .fill(item.type.color)
                .frame(width: 36, height: 36)

            Image(systemName: item.type.icon)
                .scaledFont(size: 16, weight: .semibold, relativeTo: .body)
                .foregroundColor(.white)
        }
        .shadow(radius: 4)
    }

    private func updateMapRegion() {
        guard !viewModel.isPickupOrder else { return }
        guard let store = viewModel.storeLocation,
            let delivery = viewModel.deliveryLocation
        else { return }

        let center = CLLocationCoordinate2D(
            latitude: (store.latitude + delivery.latitude) / 2,
            longitude: (store.longitude + delivery.longitude) / 2
        )

        let latDelta = abs(store.latitude - delivery.latitude) * 1.5
        let lonDelta = abs(store.longitude - delivery.longitude) * 1.5

        region = MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(
                latitudeDelta: max(latDelta, 0.01), longitudeDelta: max(lonDelta, 0.01))
        )
    }

    private var mapPositionBinding: Binding<MapCameraPosition> {
        Binding(
            get: { .region(region) },
            set: { newPosition in
                _ = newPosition
            }
        )
    }

    // MARK: - Tracking Sheet

    private var trackingSheet: some View {
        VStack(spacing: 0) {
            if viewModel.isLoading && viewModel.order == nil {
                ProgressView()
                    .padding(40)
            } else if let order = viewModel.order {
                let displayStatus = order.displayStatus
                VStack(spacing: 16) {
                    // Status header
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(displayStatus.headline(isPickup: order.isPickup))
                                .font(.headline)
                            let eta = viewModel.formattedETA
                            if eta != "--", !order.isPickup, displayStatus == .onTheWay {
                                Text("Llega en ~\(eta)")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            } else {
                                Text(displayStatus.nextStep(isPickup: order.isPickup))
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        Spacer()

                        Image(systemName: displayStatus.icon)
                            .font(.title)
                            .foregroundColor(displayStatus.color)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 20)

                    if OrderPermissionPolicy.shouldShowDeadline(status: order.status),
                        let deadlineAt = order.deadlineAt
                    {
                        OrderDeadlineNotice(status: displayStatus, deadline: deadlineAt, compact: true)
                            .padding(.horizontal, 20)
                    }

                    OrderStatusStepper(status: displayStatus, isPickup: order.isPickup)
                        .padding(.horizontal, 20)

                    // Delivery person info
                    if let deliveryPerson = viewModel.deliveryPerson, !viewModel.isPickupOrder {
                        Divider()

                        HStack(spacing: 12) {
                            AsyncImage(url: URL(string: deliveryPerson.profileImageUrl ?? "")) {
                                image in
                                image.resizable().aspectRatio(contentMode: .fill)
                            } placeholder: {
                                Image(systemName: "person.circle.fill")
                                    .scaledFont(size: 44, relativeTo: .largeTitle)
                                    .foregroundColor(.gray)
                            }
                            .frame(width: 50, height: 50)
                            .clipShape(Circle())

                            VStack(alignment: .leading, spacing: 2) {
                                Text(deliveryPerson.name)
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                HStack(spacing: 4) {
                                    Image(systemName: "star.fill")
                                        .font(.caption2)
                                        .foregroundColor(.yellow)
                                    Text(deliveryPerson.formattedRating)
                                        .font(.caption)
                                    if let vehicle = deliveryPerson.vehicleType, !vehicle.isEmpty {
                                        Text("• \(vehicle)")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }

                            Spacer()

                            Button {
                                let phone = deliveryPerson.phone.replacingOccurrences(of: " ", with: "")
                                if let url = URL(string: "tel:\(phone)") {
                                    UIApplication.shared.open(url)
                                }
                            } label: {
                                Image(systemName: "phone.fill")
                                    .foregroundColor(.white)
                                    .padding(12)
                                    .background(Color.llegoPrimary)
                                    .clipShape(Circle())
                            }
                            .accessibilityLabel("Llamar al mensajero")
                        }
                        .padding(.horizontal, 20)
                    }

                    Divider()

                    // Order summary
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(order.branchName)
                                .font(.subheadline)
                                .fontWeight(.medium)
                            Text("\(itemCountText(order)) • \(order.formattedTotal)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }

                        Spacer()

                        let distance = viewModel.formattedDistance
                        if distance != "--", !viewModel.isPickupOrder {
                            Text(distance)
                                .font(.caption)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.gray.opacity(0.1))
                                .cornerRadius(8)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 20)
                }
            } else if let error = viewModel.errorMessage {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title)
                        .foregroundColor(.orange)
                    Text(error)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Button("Reintentar") { viewModel.load() }
                        .buttonStyle(.bordered)
                }
                .padding(40)
            }
        }
        .background(Color.white)
        .cornerRadius(24, corners: [.topLeft, .topRight])
        .shadow(color: .black.opacity(0.1), radius: 10, x: 0, y: -5)
    }

    private func itemCountText(_ order: OrderTrackingOrder) -> String {
        let count = order.items.reduce(0) { $0 + $1.quantity }
        return "\(count) producto\(count == 1 ? "" : "s")"
    }
}

// MARK: - Map Annotation Item

struct MapAnnotationItem: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let type: AnnotationType

    enum AnnotationType {
        case store, delivery, driver

        var icon: String {
            switch self {
            case .store: return "storefront.fill"
            case .delivery: return "house.fill"
            case .driver: return "car.fill"
            }
        }

        var color: Color {
            switch self {
            case .store: return .orange
            case .delivery: return .llegoPrimary
            case .driver: return .blue
            }
        }
    }
}

// MARK: - Corner Radius Extension

extension View {
    func cornerRadius(_ radius: CGFloat, corners: UIRectCorner) -> some View {
        clipShape(RoundedCorner(radius: radius, corners: corners))
    }
}

struct RoundedCorner: Shape {
    var radius: CGFloat = .infinity
    var corners: UIRectCorner = .allCorners

    func path(in rect: CGRect) -> Path {
        let path = UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: corners,
            cornerRadii: CGSize(width: radius, height: radius)
        )
        return Path(path.cgPath)
    }
}

#Preview {
    NavigationStack {
        OrderTrackingView(orderId: "test-order-id")
    }
}
