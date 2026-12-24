import SwiftUI
import UIKit

struct ComposeView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        // Placeholder implementation - replace with your actual view controller
        let viewController = UIViewController()
        viewController.view.backgroundColor = .systemBackground
        return viewController
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}

struct ContentView: View {
    @State private var selectedTab = 0
    @State private var showOnboarding = OnboardingHelper.shouldShowOnboardingOnLaunch
    @State private var isOnboardingCompleted = false
    // Capturado una sola vez al inicio: si hay onboarding en esta sesión, no mostrar el banner de actualización
    private let sessionHadOnboarding = OnboardingHelper.shouldShowOnboardingOnLaunch

    var body: some View {
        ZStack {
            // Home siempre renderizado en el fondo. Su animación de entrada
            // se ejecuta mientras el onboarding lo cubre — cuando el overlay
            // se desvanece, el carousel ya está en posición final.
            MainAppView(selectedTab: $selectedTab, suppressUpdateBanner: sessionHadOnboarding)

            // Onboarding como overlay: corte directo al Home (el restaurante ya queda sobre el del Home).
            //
            // Sin `preferredColorScheme` aquí: la raíz (iOSApp) ya fuerza `.light`, y un
            // hijo del ZStack que escribe la preferencia contraria hace que SwiftUI
            // rehaga el subárbol una y otra vez (el estado del onboarding se perdía y
            // la pantalla dejaba de refrescarse). El onboarding usa colores explícitos
            // y blurs `...Dark`, así que no depende del esquema de color.
            if showOnboarding {
                OnboardingView(isOnboardingCompleted: $isOnboardingCompleted)
                    .zIndex(1000)
                    .onAppear { OnboardingHelper.markOnboardingShown() }
            }
        }
        .onChange(of: isOnboardingCompleted) { _, completed in
            if completed {
                OnboardingHelper.completeOnboarding()
                showOnboarding = false   // sin animación → corte seco, sin fade
            }
        }
        //        MainAppView(selectedTab: $selectedTab)
        //            .onAppear {
        //                testGraphQLConnection()
        //            }
    }

    // Test GraphQL connection
    //    private func testGraphQLConnection() {
    //        print("🚀 Testing GraphQL connection...")
    //
    //        productRepository.fetchProducts { result in
    //            switch result {
    //            case .success(let products):
    //                print("✅ Successfully fetched \(products.count) products:")
    //                print("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
    //                for (index, product) in products.enumerated() {
    //                    print("\n📦 Product #\(index + 1):")
    //                    print("   ID: \(product.id)")
    //                    print("   Name: \(product.name)")
    //                    print("   Description: \(product.description)")
    //                    print("   Price: \(product.currency) \(product.price)")
    //                    print("   Weight: \(product.weight)")
    //                    print("   Available: \(product.availability ? "Yes" : "No")")
    //                    print("   Image: \(product.image)")
    //                    print("   Branch ID: \(product.branchId)")
    //                    print("   Created: \(product.createdAt)")
    //                }
    //                print("\n━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━")
    //
    //            case .failure(let error):
    //                print("❌ Failed to fetch products: \(error.localizedDescription)")
    //            }
    //        }
    //    }
}

struct MainAppView: View {
    @Binding var selectedTab: Int
    var suppressUpdateBanner: Bool = false
    @StateObject private var orderManager = OrderManager.shared
    @StateObject private var gradientManager = GradientStateManager.shared
    @ObservedObject private var branchTypeManager = BranchTypeManager.shared
    @ObservedObject private var appUpdateViewModel = AppUpdateViewModel.shared
    @ObservedObject private var requiredUpdateWindow = RequiredUpdateWindowPresenter.shared
    @ObservedObject private var appModeManager = AppModeManager.shared
    @State private var searchText = ""
    @State private var selectedOrderId = ""
    @State private var showOrdersFromCheckout = false

    // Determinar si hay un pedido activo
    private var hasActiveOrder: Bool {
        orderManager.currentOrder != nil && orderManager.orderStatus != .idle
            && orderManager.orderStatus != .cancelled && orderManager.orderStatus != .delivered
    }

    /// Overlay de actualización dentro de la vista. La obligatoria NO va aquí: se presenta
    /// en su propia ventana (`RequiredUpdateWindowPresenter`) para que ninguna hoja ni
    /// `fullScreenCover` abierto quede por encima. Solo sirve de respaldo si esa ventana
    /// no se pudo crear todavía.
    private var showsInlineUpdateOverlay: Bool {
        guard appUpdateViewModel.showUpdateAlert else { return false }
        if appUpdateViewModel.updateType == .required {
            return requiredUpdateWindow.needsInlineFallback
        }
        // Opcional/mantenimiento: no mostrar si el onboarding se mostró en esta sesión.
        return !suppressUpdateBanner
    }

    var body: some View {
        ZStack {
            Group {
                if #available(iOS 26.0, *) {
                    // La selección es explícita (mismos tags que el TabView de
                    // iOS 17) para poder devolver al usuario a Inicio cuando el
                    // juego de pestañas cambia al cambiar de modo.
                    TabView(selection: $selectedTab) {
                        // Modo simple: el inicio es el catálogo directo (sin 3D) y
                        // la pestaña "Explorar" desaparece porque sería la misma vista.
                        if appModeManager.isSimple {
                            Tab("Inicio", systemImage: "house", value: 0) {
                                ProductFeedView()
                                    .ignoresSafeArea(.container, edges: .bottom)
                            }
                            Tab("Tiendas", systemImage: "map", value: 2) {
                                StoreMapView()
                                    .ignoresSafeArea(.container, edges: .bottom)
                            }
                            Tab("Cuenta", systemImage: "person", value: 3) {
                                NavigationStack {
                                    ProfileView()
                                }
                                .ignoresSafeArea(.container, edges: .bottom)
                            }
                        } else {
                            Tab("Inicio", systemImage: "house", value: 0) {
                                HomeView()
                                    .ignoresSafeArea(.container, edges: .bottom)
                            }
                            Tab("Explorar", systemImage: "flame", value: 1) {
                                ProductFeedView()
                                    .ignoresSafeArea(.container, edges: .bottom)
                            }
                            Tab("Tiendas", systemImage: "map", value: 2) {
                                StoreMapView()
                                    .ignoresSafeArea(.container, edges: .bottom)
                            }
                        }

                        // Tab de búsqueda con role: .search
                        // Cuando se selecciona, el campo de búsqueda reemplaza la barra de pestañas
                        Tab(value: 4, role: .search) {
                            SearchView(searchText: $searchText)
                        }

                    }
                    .withTrackingAccessory(
                        hasActiveOrder: hasActiveOrder,
                        orderManager: orderManager
                    ) {
                        selectedOrderId = orderManager.currentOrder?.id ?? ""
                    }
                    // .searchToolbarBehavior(.minimize)
                    .tabBarMinimizeBehavior(.onScrollDown)
                    .sensoryFeedback(.selection, trigger: selectedTab)
                    .tint(gradientManager.currentAccentColor)

                    // .toolbarBackground(.hidden, for: .tabBar)
                    // .background(.clear)
                } else {
                    TabView(selection: $selectedTab) {
                        if appModeManager.isSimple {
                            // Inicio = catálogo directo (el feed), sin modelos 3D.
                            ProductFeedView()
                                .ignoresSafeArea(.container, edges: .bottom)
                                .tabItem {
                                    Image(systemName: "house")
                                    Text("Inicio")
                                }
                                .tag(0)
                        } else {
                            HomeView()
                                .ignoresSafeArea(.container, edges: .bottom)
                                .tabItem {
                                    Image(systemName: "house")
                                    Text("Inicio")
                                }
                                .tag(0)

                            ProductFeedView()
                                .ignoresSafeArea(.container, edges: .bottom)
                                .tabItem {
                                    Image(systemName: "flame")
                                    Text("Explorar")
                                }
                                .tag(1)
                        }

                        StoreMapView()
                            .ignoresSafeArea(.container, edges: .bottom)
                            .tabItem {
                                Image(systemName: "map")
                                Text("Tiendas")
                            }
                            .tag(2)

                        NavigationStack {
                            ProfileView()
                        }
                        .ignoresSafeArea(.container, edges: .bottom)
                        .tabItem {
                            Image(systemName: "person")
                            Text("Cuenta")
                        }
                        .tag(3)
                    }
                    .tint(gradientManager.currentAccentColor)
                    .toolbarBackground(.hidden, for: .tabBar)
                    .background(.clear)
                }
            }

            // Overlay de actualización de app (opcional/mantenimiento, o respaldo de la
            // obligatoria). La obligatoria es bloqueante siempre, incluso tras el onboarding.
            if showsInlineUpdateOverlay {
                AppUpdateModal(viewModel: appUpdateViewModel)
                    .transition(.opacity)
                    .zIndex(200)  // Mayor que el overlay de ubicación
            }
        }
        .animation(.easeInOut(duration: 0.3), value: appUpdateViewModel.showUpdateAlert)
        .onChange(of: appModeManager.mode) { _, _ in
            // Cada modo tiene su propio juego de pestañas ("Cuenta" solo existe
            // en simple, "Explorar" solo en elegante). Sin esto el usuario se
            // queda en la posición de una pestaña que ya no es la misma vista.
            withAnimation(.easeInOut(duration: 0.25)) {
                selectedTab = 0
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { !selectedOrderId.isEmpty },
            set: { if !$0 { selectedOrderId = "" } }
        )) {
            NavigationStack {
                OrderDetailView(orderId: selectedOrderId)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            CloseButton {
                                selectedOrderId = ""
                            }
                        }
                }
            }
        }
        .fullScreenCover(isPresented: $showOrdersFromCheckout) {
            NavigationStack {
                OrderListView()
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            CloseButton {
                                showOrdersFromCheckout = false
                                selectedTab = 0
                            }
                        }
                    }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openOrdersFromCheckout)) { _ in
            showOrdersFromCheckout = true
        }
        // $pendingRoute emite el valor actual al suscribirse, así se atiende también
        // la push que abrió la app en frío antes de que esta vista existiera
        .onReceive(PushNotificationManager.shared.$pendingRoute) { route in
            guard let route else { return }
            switch route {
            case .order(let id):
                selectedOrderId = id
            }
            PushNotificationManager.shared.consumePendingRoute()
        }
        .onChange(of: hasActiveOrder) { _, isActive in
            if !isActive {
                selectedOrderId = ""
            }
        }
        .onAppear {
            // El presentador se suscribe antes de lanzar la primera comprobación
            RequiredUpdateWindowPresenter.shared.start()
            appUpdateViewModel.startPeriodicCheck()
            // Si el GPS no llegó antes de renderizar Home, usar La Habana como fallback
            UserLocationManager.shared.applyHavanaFallbackIfNeeded()
        }
        .onDisappear {
            // Detener verificación cuando la vista desaparece
            appUpdateViewModel.stopPeriodicCheck()
        }
    }
}

@available(iOS 26.0, *)
extension View {
    @ViewBuilder
    fileprivate func withTrackingAccessory(
        hasActiveOrder: Bool,
        orderManager: OrderManager,
        onTap: @escaping () -> Void
    ) -> some View {
        let showOrderStatusCard = orderManager.orderStatus == .pending
            || orderManager.orderStatus == .confirmed
            || orderManager.orderStatus == .preparing

        if #available(iOS 26.1, *) {
            self.tabViewBottomAccessory(isEnabled: hasActiveOrder) {
                if showOrderStatusCard {
                    OrderPendingAccessoryCard(
                        orderManager: orderManager,
                        onTap: onTap
                    )
                } else {
                    OrderTrackingCard(
                        orderManager: orderManager,
                        onTap: onTap
                    )
                }
            }
        } else if hasActiveOrder {
            self.tabViewBottomAccessory {
                if showOrderStatusCard {
                    OrderPendingAccessoryCard(
                        orderManager: orderManager,
                        onTap: onTap
                    )
                } else {
                    OrderTrackingCard(
                        orderManager: orderManager,
                        onTap: onTap
                    )
                }
            }
        } else {
            self
        }
    }
}
