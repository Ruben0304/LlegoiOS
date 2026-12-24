import MapKit
import SwiftUI
import UIKit

private enum StoreMapDisplayMode: String, CaseIterable {
    case map = "Mapa"
    case list = "Listado"
}

struct StoreMapView: View {
    @StateObject private var viewModel = StoreMapViewModel()
    @StateObject private var listViewModel = StoreListViewModel()
    @ObservedObject private var gradientManager = GradientStateManager.shared
    @ObservedObject private var cartManager = CartManager.shared
    @State private var showCart = false
    @State private var selectedStore: StoreWithCoordinates? = nil
    @State private var navigationDestination: StoreMapDestination? = nil
    @State private var pendingDestination: StoreMapDestination? = nil
    @State private var selectedStoreGradient: ExtractedGradient? = nil
    @State private var displayMode: StoreMapDisplayMode = .map
    @Environment(\.colorScheme) private var colorScheme

    @State private var mapRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 23.1345, longitude: -82.3589),
        span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
    )

    var body: some View {
        NavigationStack {
            Group {
                switch displayMode {
                case .map:
                    mapContent
                        .overlay {
                            if viewModel.isLoading {
                                loadingState
                            }
                        }
                case .list:
                    listContent
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            // En el mapa, el borde de scroll del sistema pinta una banda lisa con una línea bajo la barra:
            // se quita y manda el degradado propio. En el listado se mantiene (estilo suave).
            .modifier(MapTopEdgeModifier(hidden: displayMode == .map))
            .toolbar {
                // Título grande a la izquierda, igual que en Explorar (aquí no se encoge: el mapa no scrollea).
                if #available(iOS 26.0, *) {
                    ToolbarItem(placement: .navigationBarLeading) { storesTitle }
                        .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .navigationBarLeading) { storesTitle }
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            withAnimation { displayMode = .map }
                        } label: {
                            Label("Mapa", systemImage: "map")
                        }
                        Button {
                            withAnimation { displayMode = .list }
                        } label: {
                            Label("Listado", systemImage: "list.bullet")
                        }
                    } label: {
                        Text("Ver como")
                            .foregroundColor(gradientManager.currentAccentColor)
                    }
                }

                if #available(iOS 26.0, *) {
                    ToolbarSpacer(.fixed, placement: .navigationBarTrailing)
                }

                // Se añade al carrito desde las tiendas, así que el carrito tiene
                // que estar aquí: si no, hay que volver a Inicio solo para verlo.
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        showCart = true
                    } label: {
                        Image(systemName: "cart")
                            .scaledFont(size: 16, weight: .semibold, relativeTo: .body)
                    }
                    .badge(cartManager.cartItemCount)
                    .id("storemap-cart-badge-\(cartManager.cartItemCount)")
                    .accessibilityLabel("Carrito")
                }
            }
            .fullScreenCover(isPresented: $showCart) {
                CartView()
            }
            .navigationDestination(item: $navigationDestination) { destination in
                switch destination {
                case .detail(let store):
                    StoreDetailView(store: store.toStore())
                case .products(let branchId, let branchName, let gradient):
                    ProductListView(
                        branchId: branchId, branchName: branchName, storeGradient: gradient)
                }
            }
            .sheet(
                item: $selectedStore,
                onDismiss: {
                    if let destination = pendingDestination {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            navigationDestination = destination
                            pendingDestination = nil
                        }
                    }
                }
            ) { store in
                StoreMapOptionsModal(
                    store: store,
                    onViewProfile: {
                        pendingDestination = .detail(store)
                        selectedStore = nil
                    },
                    onViewProducts: {
                        pendingDestination = .products(
                            branchId: store.id,
                            branchName: store.name,
                            gradient: selectedStoreGradient
                        )
                        selectedStore = nil
                    }
                )
                .presentationDetents([.height(520)])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
            }
            .onAppear {
                viewModel.loadStores()
                listViewModel.loadStores()
                updateMapRegionFromUserLocation()
            }
        }
    }

    // MARK: - Map Content
    private var mapContent: some View {
        Map(position: mapPositionBinding) {
            ForEach(viewModel.stores) { store in
                Annotation("", coordinate: store.coordinate, anchor: .bottom) {
                    Button(action: {
                        selectedStore = store
                    }) {
                        VStack(spacing: 0) {
                        ZStack {
                            Circle()
                                .fill(gradientManager.currentAccentColor)
                                .frame(width: 50, height: 50)

                            CachedAsyncImage(
                                url: URL(string: store.logoUrl),
                                cacheKey: "store_map_\(store.id)",
                                content: { image in
                                    image
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 42, height: 42)
                                        .clipShape(Circle())
                                },
                                placeholder: {
                                    ZStack {
                                        Color.gray.opacity(0.2)
                                        ProgressView()
                                            .progressViewStyle(
                                                CircularProgressViewStyle(tint: .white)
                                            )
                                            .scaleEffect(0.7)
                                    }
                                    .frame(width: 42, height: 42)
                                    .clipShape(Circle())
                                },
                                failure: {
                                    ZStack {
                                        Color.gray.opacity(0.15)
                                        Image(systemName: "storefront")
                                            .scaledFont(size: 16, relativeTo: .body)
                                            .foregroundColor(.gray.opacity(0.5))
                                    }
                                    .frame(width: 42, height: 42)
                                    .clipShape(Circle())
                                }
                            )
                        }
                        .shadow(color: gradientManager.currentAccentColor.opacity(0.4), radius: 8, x: 0, y: 4)

                        PinTriangle()
                            .fill(gradientManager.currentAccentColor)
                            .frame(width: 16, height: 12)
                            .offset(y: -1)

                        }
                    }
                    .accessibilityLabel(store.name)
                    .buttonStyle(PlainButtonStyle())
                }
            }
        }
        .ignoresSafeArea()
        // Desvanecimiento bajo la barra: el título se lee sobre el mapa sin una banda translúcida.
        .overlay(alignment: .top) { topFade }
    }

    private var storesTitle: some View {
        Text("Tiendas")
            .font(.system(size: 22, weight: .semibold))
            .foregroundColor(Color.adaptiveOnBackground(colorScheme))
            .fixedSize()
            .accessibilityAddTraits(.isHeader)
    }

    /// Degradado del color del fondo que cubre la barra de estado y la de navegación y se desvanece hacia abajo.
    /// Es un degradado estático (sin blur): el mapa se mueve debajo y un desenfoque se recalcularía en cada fotograma.
    private var topFade: some View {
        let palette = gradientManager.getCurrentGradientPalette()
        let tone = Color(.systemBackground).mix(with: palette.veryLight, by: 0.4)
        let statusBar = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?.safeAreaInsets.top ?? 47
        // Curva suave desde arriba (sin tramo casi opaco, que se vería como una banda o un margen).
        return LinearGradient(
            stops: [
                .init(color: tone.opacity(0.62), location: 0),
                .init(color: tone.opacity(0.46), location: 0.3),
                .init(color: tone.opacity(0.22), location: 0.62),
                .init(color: tone.opacity(0.07), location: 0.85),
                .init(color: tone.opacity(0), location: 1),
            ],
            startPoint: .top, endPoint: .bottom)
            .frame(height: statusBar + 44 + 28)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var listContent: some View {
        Group {
            if listViewModel.isLoading {
                loadingState
            } else if listViewModel.stores.isEmpty {
                ContentUnavailableView(
                    "No hay tiendas disponibles",
                    systemImage: "storefront"
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 24) {
                        ForEach(listViewModel.stores, id: \.id) { store in
                            StoreProductsCard(
                                store: store,
                                products: listViewModel.products(for: store.id),
                                isLoadingProducts: listViewModel.isLoadingProductsFor(
                                    storeId: store.id),
                                onStoreTap: { gradient in
                                    selectedStore = store
                                    selectedStoreGradient = gradient
                                },
                                onProductTap: { _, gradient in
                                    navigationDestination = .products(
                                        branchId: store.id,
                                        branchName: store.name,
                                        gradient: gradient
                                    )
                                },
                                onFavoriteTap: { product in
                                    FavoritesManager.shared.toggleFavorite(productId: product.id)
                                },
                                onBodyTap: {
                                    navigationDestination = .detail(store)
                                }
                            )
                            .onAppear {
                                listViewModel.loadMoreIfNeeded(currentStore: store)
                            }
                        }

                        if listViewModel.isLoadingMore {
                            ProgressView()
                                .tint(gradientManager.currentAccentColor)
                                .padding(.vertical, 8)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
                // Mismo borde suave que Explorar: el contenido se desvanece bajo la barra sin una línea.
                .modifier(SoftTopScrollEdge())
            }
        }
    }

    // MARK: - Loading State
    private var loadingState: some View {
        VStack(spacing: 20) {
            ProgressView()
                .controlSize(.large)
                .tint(gradientManager.currentAccentColor)
            Text("Cargando tiendas...")
                .scaledFont(size: 16, weight: .medium, relativeTo: .body)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial)
    }

    // MARK: - Helpers
    private func updateMapRegionFromUserLocation() {
        if let location = UserLocationManager.shared.userLocation {
            mapRegion = MKCoordinateRegion(
                center: location,
                span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
            )
        }
    }

    private var mapPositionBinding: Binding<MapCameraPosition> {
        Binding(
            get: { .region(mapRegion) },
            set: { newPosition in
                _ = newPosition
            }
        )
    }
}

// MARK: - Navigation Destination
enum StoreMapDestination: Identifiable, Hashable {
    case detail(StoreWithCoordinates)
    case products(branchId: String, branchName: String, gradient: ExtractedGradient?)

    var id: String {
        switch self {
        case .detail(let store):
            return "detail-\(store.id)"
        case .products(let branchId, _, _):
            return "products-\(branchId)"
        }
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: StoreMapDestination, rhs: StoreMapDestination) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - Store Options Modal
private struct StoreMapOptionsModal: View {
    let store: StoreWithCoordinates
    let onViewProfile: () -> Void
    let onViewProducts: () -> Void

    @State private var isAnimated = false
    @ObservedObject private var gradientManager = GradientStateManager.shared

    var body: some View {
        VStack(spacing: 0) {
            // Header con imagen
            ZStack(alignment: .bottom) {
                Color.clear
                    .frame(height: 180)
                    .overlay(
                        AsyncImage(url: URL(string: store.bannerUrl)) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable().scaledToFill()
                            case .empty:
                                ZStack {
                                    Color.gray.opacity(0.15)
                                    ProgressView()
                                        .progressViewStyle(CircularProgressViewStyle(tint: .llegoPrimary))
                                }
                            default:
                                Color.gray.opacity(0.15)
                            }
                        }
                    )
                    .clipped()

                CachedAsyncImage(
                    url: URL(string: store.logoUrl),
                    cacheKey: "store_modal_\(store.id)",
                    content: { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    },
                    placeholder: {
                        ZStack {
                            Color.gray.opacity(0.2)
                            ProgressView()
                        }
                    },
                    failure: {
                        ZStack {
                            Color.gray.opacity(0.15)
                            Image(systemName: "storefront")
                                .scaledFont(size: 24, relativeTo: .title)
                                .foregroundColor(.gray.opacity(0.5))
                        }
                    }
                )
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color(.systemBackground), lineWidth: 4)
                )
                .shadow(color: Color.black.opacity(0.15), radius: 12, x: 0, y: 6)
                .offset(y: 44)
                .scaleEffect(isAnimated ? 1.0 : 0.8)
                .opacity(isAnimated ? 1 : 0)
            }

            Spacer().frame(height: 56)

            // Info
            VStack(spacing: 8) {
                Text(store.name)
                    .scaledFont(size: 24, weight: .bold, design: .rounded, relativeTo: .title)
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.center)

                // La tienda pausó los pedidos desde su app: se puede ver el catálogo
                // pero el backend rechaza el pedido (BRANCH_NOT_ACCEPTING_ORDERS).
                if !store.acceptingOrders {
                    HStack(spacing: 6) {
                        Image(systemName: "pause.circle.fill")
                            .scaledFont(size: 12, weight: .semibold, relativeTo: .caption)
                        Text(BranchOrderingMessages.notAcceptingOrdersShort)
                            .scaledFont(size: 13, weight: .semibold, relativeTo: .footnote)
                    }
                    .foregroundColor(.orange)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.orange.opacity(0.12)))
                }

                if let address = store.address {
                    HStack(spacing: 6) {
                        Image(systemName: "location.fill")
                            .scaledFont(size: 12, weight: .medium, relativeTo: .caption)
                            .foregroundColor(.secondary)
                        Text(address)
                            .scaledFont(size: 15, relativeTo: .subheadline)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(.horizontal, 24)
            .opacity(isAnimated ? 1 : 0)
            .offset(y: isAnimated ? 0 : 10)

            Spacer().frame(height: 20)

            // Pills
            HStack(spacing: 16) {
                if let rating = store.rating {
                    InfoPill(
                        icon: "star.fill",
                        iconColor: .orange,
                        value: String(format: "%.1f", rating),
                        label: "Rating"
                    )
                }

                InfoPill(
                    icon: "clock.fill",
                    iconColor: .llegoAccent,
                    value: "\(store.etaMinutes)",
                    label: "min"
                )

                // Estado real según el horario (incluido el horario temporal del día):
                // si la sucursal no trae horario no se afirma nada.
                if let isOpen = store.isOpenNow {
                    InfoPill(
                        icon: isOpen ? "checkmark.circle.fill" : "xmark.circle.fill",
                        iconColor: isOpen ? .green : .red,
                        value: isOpen ? "Abierto" : "Cerrado",
                        label: "Ahora"
                    )
                }
            }
            .padding(.horizontal, 24)
            .opacity(isAnimated ? 1 : 0)
            .offset(y: isAnimated ? 0 : 15)

            Spacer().frame(height: 28)

            // Botones
            VStack(spacing: 12) {
                Button(action: onViewProducts) {
                    HStack(spacing: 10) {
                        Image(systemName: "bag.fill")
                            .scaledFont(size: 18, weight: .semibold, relativeTo: .title3)
                            .foregroundColor(.white)
                        Text("Ver Productos")
                            .scaledFont(size: 17, weight: .semibold, relativeTo: .body)
                            .foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                }
                .modifier(GlassProminentButtonModifier())
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .tint(gradientManager.currentAccentColor)

                Button(action: onViewProfile) {
                    HStack(spacing: 10) {
                        Image(systemName: "storefront")
                            .scaledFont(size: 18, weight: .semibold, relativeTo: .title3)
                        Text("Ver Perfil de Tienda")
                            .scaledFont(size: 17, weight: .semibold, relativeTo: .body)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(Color(.secondarySystemBackground))
                    .foregroundColor(.primary)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(ScaleButtonStyle())
            }
            .padding(.horizontal, 20)
            .opacity(isAnimated ? 1 : 0)
            .offset(y: isAnimated ? 0 : 20)

            Spacer().frame(height: 16)
        }
        .background(Color(.systemBackground))
        .ignoresSafeArea(.container, edges: .bottom)
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.8).delay(0.1)) {
                isAnimated = true
            }
        }
    }
}

private struct GlassProminentButtonModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.borderedProminent)
        }
    }
}

#Preview {
    StoreMapView()
}

private struct MapTopEdgeModifier: ViewModifier {
    let hidden: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(hidden, for: .top)
        } else {
            content
        }
    }
}
