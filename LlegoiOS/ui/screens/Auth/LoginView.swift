import os
import SwiftUI
import AuthenticationServices
import GoogleSignIn
import GoogleSignInSwift

/// Acceso a la cuenta: Apple, Google o correo. Toma el color de la sección activa, igual que el resto de la app.
struct LoginView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var viewModel: ProfileViewModel
    @ObservedObject private var gradientManager = GradientStateManager.shared
    var onAuthenticated: (() -> Void)?

    @State private var selectedTab: AuthTab
    @State private var showLoginPassword = false
    @State private var showRegisterPassword = false
    @State private var showEmailAuth = false
    @State private var appeared = false
    @FocusState private var focusedLoginField: LoginField?
    @FocusState private var focusedRegisterField: RegisterField?
    @Namespace private var tabNamespace

    init(viewModel: ProfileViewModel, startWithRegister: Bool = false, onAuthenticated: (() -> Void)? = nil) {
        self.viewModel = viewModel
        self.onAuthenticated = onAuthenticated
        _selectedTab = State(initialValue: startWithRegister ? .register : .login)
        // Quien llega desde "Crear cuenta" quiere ver el formulario, no las opciones sociales.
        _showEmailAuth = State(initialValue: startWithRegister)
    }

    enum AuthTab: CaseIterable {
        case login
        case register

        var title: String {
            switch self {
            case .login: return "Entrar"
            case .register: return "Crear cuenta"
            }
        }
    }

    enum LoginField: Hashable {
        case email
        case password
    }

    enum RegisterField: Hashable {
        case name
        case email
        case phone
        case password
    }

    private var accent: Color { gradientManager.currentAccentColor }
    /// Versión oscurecida del acento: botones con texto blanco y textos de énfasis.
    private var accentDeep: Color { accent.mix(with: .black, by: 0.25) }
    private var isLoading: Bool {
        if case .loading = viewModel.state { return true }
        return false
    }

    // MARK: - Body

    var body: some View {
        ZStack {
            background

            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    authCard
                }
                .padding(.horizontal, 24)
                .padding(.top, 24)
                .padding(.bottom, 40)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)

            if onAuthenticated != nil {
                closeButton
            }

            if isLoading {
                loadingOverlay
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .alert("No se pudo continuar", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } })
        ) {
            Button("Entendido", role: .cancel) { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .onChange(of: selectedTab) { _, _ in
            focusedLoginField = nil
            focusedRegisterField = nil
            showLoginPassword = false
            showRegisterPassword = false
        }
        .onChange(of: viewModel.state) { _, newState in
            if case .authenticated = newState {
                onAuthenticated?()
            }
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(response: 0.7, dampingFraction: 0.86)) { appeared = true }
        }
    }

    // MARK: - Fondo y cabecera

    /// Mismo degradado suave que el feed y la búsqueda, con un resplandor del color de la sección.
    private var background: some View {
        let palette = gradientManager.getCurrentGradientPalette()
        return ZStack {
            Color(.systemBackground)
            palette.veryLight.opacity(0.55)
            RadialGradient(
                colors: [accent.opacity(0.30), accent.opacity(0)],
                center: UnitPoint(x: 0.85, y: 0.05), startRadius: 10, endRadius: 420)
            RadialGradient(
                colors: [palette.light.opacity(0.22), palette.light.opacity(0)],
                center: UnitPoint(x: 0.0, y: 0.95), startRadius: 10, endRadius: 360)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.8), value: gradientManager.currentCategoryIndex)
    }

    private var closeButton: some View {
        VStack {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .scaledFont(size: 15, weight: .bold, relativeTo: .body)
                        .foregroundStyle(accentDeep)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.llegoGlass(tint: nil, padded: false))
                .accessibilityLabel("Cerrar")
                Spacer()
            }
            .padding(.horizontal, 16)
            Spacer()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image("icon")
                .resizable()
                .scaledToFill()
                .frame(width: 60, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: accent.opacity(0.35), radius: 14, y: 6)
                .accessibilityHidden(true)

            Text(headerTitle)
                .scaledFont(size: 36, weight: .bold, design: .rounded, relativeTo: .largeTitle)
                .foregroundStyle(accentDeep)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
                .accessibilityAddTraits(.isHeader)

            Text(headerSubtitle)
                .scaledFont(size: 16, relativeTo: .body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, onAuthenticated != nil ? 44 : 20)
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared || reduceMotion ? 0 : 14)
    }

    private var headerTitle: String {
        guard showEmailAuth else { return "Bienvenido a Llego" }
        return selectedTab == .login ? "Qué bueno verte" : "Crea tu cuenta"
    }

    private var headerSubtitle: String {
        guard showEmailAuth else { return "Pide a los negocios de tu zona y sigue tus pedidos en un solo lugar." }
        return selectedTab == .login
            ? "Entra para ver tus pedidos, favoritos y direcciones."
            : "Solo te llevará un momento."
    }

    // MARK: - Tarjeta principal

    private var authCard: some View {
        VStack(spacing: 20) {
            if showEmailAuth {
                emailFlow
                    .transition(.asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal: .move(edge: .trailing).combined(with: .opacity)))
            } else {
                socialFlow
                    .transition(.asymmetric(
                        insertion: .move(edge: .leading).combined(with: .opacity),
                        removal: .move(edge: .leading).combined(with: .opacity)))
            }
        }
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared || reduceMotion ? 0 : 22)
    }

    private func setEmailMode(_ enabled: Bool) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.86)) {
            showEmailAuth = enabled
        }
    }

    // MARK: - Opciones sociales

    private var socialFlow: some View {
        VStack(spacing: 14) {
            SignInWithAppleButton(.continue) { request in
                viewModel.prepareAppleRequest(request)
            } onCompletion: { result in
                Task { await viewModel.signInWithApple(result: result) }
            }
            .signInWithAppleButtonStyle(.black)
            .environment(\.locale, Locale(identifier: "es"))
            .frame(height: 54)
            .frame(maxWidth: .infinity)
            .clipShape(Capsule())

            Button { handleSignInButton() } label: {
                HStack(spacing: 12) {
                    Image("gicon")
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 22, height: 22)
                        .accessibilityHidden(true)
                    Text("Continuar con Google")
                        .scaledFont(size: 17, weight: .semibold, relativeTo: .body)
                        .foregroundStyle(Color.black.opacity(0.85))
                }
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Capsule().fill(Color.white))
                .overlay(Capsule().strokeBorder(Color.black.opacity(0.1), lineWidth: 1))
                .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            HStack(spacing: 12) {
                Rectangle().fill(accentDeep.opacity(0.15)).frame(height: 1)
                Text("o")
                    .scaledFont(size: 14, weight: .medium, relativeTo: .subheadline)
                    .foregroundStyle(.secondary)
                Rectangle().fill(accentDeep.opacity(0.15)).frame(height: 1)
            }
            .padding(.vertical, 4)
            .accessibilityHidden(true)

            Button { setEmailMode(true) } label: {
                Label("Continuar con correo", systemImage: "envelope.fill")
                    .scaledFont(size: 17, weight: .semibold, relativeTo: .body)
                    .foregroundStyle(accentDeep)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .contentShape(Capsule())
            }
            .buttonStyle(.llegoGlass(tint: accent, padded: false))

            termsFooter
                .padding(.top, 10)
        }
    }

    private var termsFooter: some View {
        Text("Al continuar aceptas nuestros [Términos y Condiciones](\(LegalLinks.termsURL)) y nuestra [Política de Privacidad](\(LegalLinks.privacyURL)).")
            .scaledFont(size: 13, relativeTo: .footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .lineSpacing(3)
            .tint(accentDeep)
            .frame(maxWidth: .infinity)
    }

    // MARK: - Correo

    private var emailFlow: some View {
        VStack(spacing: 20) {
            Button { setEmailMode(false) } label: {
                Label("Otras opciones", systemImage: "chevron.left")
                    .scaledFont(size: 15, weight: .semibold, relativeTo: .subheadline)
                    .foregroundStyle(accentDeep)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)

            tabSwitcher

            if selectedTab == .login {
                loginForm
            } else {
                registerForm
            }
        }
    }

    private var tabSwitcher: some View {
        HStack(spacing: 0) {
            ForEach(AuthTab.allCases, id: \.self) { tab in
                let selected = selectedTab == tab
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.85)) {
                        selectedTab = tab
                    }
                } label: {
                    Text(tab.title)
                        .scaledFont(size: 15, weight: .semibold, relativeTo: .subheadline)
                        .foregroundStyle(selected ? Color.white : accentDeep.opacity(0.75))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if selected {
                                Capsule().fill(accentDeep)
                                    .matchedGeometryEffect(id: "authTab", in: tabNamespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(accent.opacity(0.14)))
    }

    private var loginForm: some View {
        VStack(spacing: 14) {
            authField(label: "Correo electrónico", icon: "envelope.fill", isFocused: focusedLoginField == .email) {
                TextField("", text: $viewModel.email, prompt: Text("tucorreo@ejemplo.com"))
                    .keyboardType(.emailAddress)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focusedLoginField, equals: .email)
                    .submitLabel(.next)
                    .onSubmit { focusedLoginField = .password }
            }

            authField(label: "Contraseña", icon: "lock.fill", isFocused: focusedLoginField == .password, dark: true) {
                passwordInput(text: $viewModel.password, visible: showLoginPassword, prompt: "Tu contraseña")
                    .textContentType(.password)
                    .focused($focusedLoginField, equals: .password)
                    .submitLabel(.go)
                    .onSubmit { Task { await viewModel.signIn() } }
            } trailing: {
                visibilityToggle(visible: $showLoginPassword)
            }

            primaryButton(title: "Entrar", isEnabled: viewModel.isLoginButtonEnabled) {
                Task { await viewModel.signIn() }
            }
            .padding(.top, 6)
        }
    }

    private var registerForm: some View {
        VStack(spacing: 14) {
            authField(label: "Nombre completo", icon: "person.fill", isFocused: focusedRegisterField == .name) {
                TextField("", text: $viewModel.registerName, prompt: Text("Cómo te llamas"))
                    .textContentType(.name)
                    .focused($focusedRegisterField, equals: .name)
                    .submitLabel(.next)
                    .onSubmit { focusedRegisterField = .email }
            }

            authField(label: "Correo electrónico", icon: "envelope.fill", isFocused: focusedRegisterField == .email) {
                TextField("", text: $viewModel.registerEmail, prompt: Text("tucorreo@ejemplo.com"))
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focusedRegisterField, equals: .email)
                    .submitLabel(.next)
                    .onSubmit { focusedRegisterField = .phone }
            }

            authField(label: "Teléfono (opcional)", icon: "phone.fill", isFocused: focusedRegisterField == .phone) {
                TextField("", text: $viewModel.registerPhone, prompt: Text("Para avisarte de tus pedidos"))
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
                    .focused($focusedRegisterField, equals: .phone)
            }

            authField(label: "Contraseña", icon: "lock.fill", isFocused: focusedRegisterField == .password, dark: true) {
                passwordInput(text: $viewModel.registerPassword, visible: showRegisterPassword, prompt: "Mínimo 6 caracteres")
                    .textContentType(.newPassword)
                    .focused($focusedRegisterField, equals: .password)
                    .submitLabel(.go)
                    .onSubmit { Task { await viewModel.register() } }
            } trailing: {
                visibilityToggle(visible: $showRegisterPassword)
            }

            primaryButton(title: "Crear cuenta", isEnabled: viewModel.isRegisterButtonEnabled) {
                Task { await viewModel.register() }
            }
            .padding(.top, 6)

            termsFooter
                .padding(.top, 8)
        }
    }

    /// Oculta, la contraseña se escribe en un `SecureField` real con el texto transparente y encima
    /// se dibuja una nube de partículas blancas, una por carácter. Al mostrarla, se dispersan.
    private func passwordInput(text: Binding<String>, visible: Bool, prompt: String) -> some View {
        let promptText = Text(prompt).foregroundStyle(.white.opacity(0.45))
        return ZStack(alignment: .leading) {
            if visible {
                TextField("", text: text, prompt: promptText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(.white)
                    .transition(.opacity.animation(.easeOut(duration: 0.4).delay(0.15)))
            } else {
                SecureField("", text: text, prompt: promptText)
                    .foregroundStyle(.clear)
            }
            PasswordParticleField(count: text.wrappedValue.count, progress: visible ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .tint(.white)
    }

    private func visibilityToggle(visible: Binding<Bool>) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.75)) { visible.wrappedValue.toggle() }
        } label: {
            Image(systemName: visible.wrappedValue ? "eye.slash.fill" : "eye.fill")
                .scaledFont(size: 16, weight: .medium, relativeTo: .body)
                .foregroundStyle(.white.opacity(0.8))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(visible.wrappedValue ? "Ocultar contraseña" : "Mostrar contraseña")
    }

    // MARK: - Componentes

    private func authField<Content: View, Trailing: View>(
        label: String,
        icon: String,
        isFocused: Bool,
        dark: Bool = false,
        @ViewBuilder content: () -> Content,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: icon)
                .scaledFont(size: 16, weight: .semibold, relativeTo: .body)
                .foregroundStyle(dark ? Color.white : (isFocused ? accentDeep : accent))
                .frame(width: 40, height: 40)
                .background(Circle().fill(dark ? Color.white.opacity(isFocused ? 0.26 : 0.16) : accent.opacity(isFocused ? 0.22 : 0.12)))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .scaledFont(size: 12, weight: .semibold, relativeTo: .caption)
                    .foregroundStyle(dark ? Color.white.opacity(0.75) : (isFocused ? accentDeep : .secondary))
                content()
                    .scaledFont(size: 16, relativeTo: .body)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trailing()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 66)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(dark ? accentDeep : Color.white))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    dark ? Color.white.opacity(isFocused ? 0.55 : 0.12) : (isFocused ? accent : Color.black.opacity(0.06)),
                    lineWidth: isFocused ? 1.75 : 1)
        }
        .shadow(color: (dark ? accentDeep : accent).opacity(isFocused ? 0.25 : 0.08), radius: isFocused ? 12 : 6, y: 3)
        .animation(.easeOut(duration: 0.18), value: isFocused)
    }

    private func primaryButton(title: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if isLoading {
                    ProgressView().tint(.white)
                }
                Text(title)
                    .scaledFont(size: 17, weight: .bold, design: .rounded, relativeTo: .body)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Capsule().fill(accentDeep))
            .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 1))
            .shadow(color: accentDeep.opacity(isEnabled ? 0.35 : 0), radius: 12, y: 6)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled || isLoading)
        .animation(.easeOut(duration: 0.2), value: isEnabled)
    }

    private var loadingOverlay: some View {
        ZStack {
            Color.black.opacity(0.22).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView().controlSize(.large).tint(accentDeep)
                Text(showEmailAuth && selectedTab == .register ? "Creando tu cuenta…" : "Entrando…")
                    .scaledFont(size: 16, weight: .semibold, relativeTo: .body)
                    .foregroundStyle(accentDeep)
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 28)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .transition(.opacity)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Google

    private func handleSignInButton() {
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let rootViewController = windowScene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
            print("Error: Root View Controller not found")
            return
        }

        // Configurar Google Sign-In
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(
            clientID: "309268628843-vafbp3o66ul2ea1g2bo6h9bpraqk5sj0.apps.googleusercontent.com"
        )

        GIDSignIn.sharedInstance.signIn(
            withPresenting: rootViewController) { signInResult, error in
            guard let result = signInResult else {
                if let error = error {
                     print("Google Sign In Error: \(error.localizedDescription)")
                     Task { @MainActor in
                         viewModel.errorMessage = "Error al iniciar sesión con Google: \(error.localizedDescription)"
                         viewModel.state = .unauthenticated
                     }
                }
                return
            }
            guard let idToken = result.user.idToken?.tokenString else {
                print("Google Sign In Error: idToken vacío")
                Task { @MainActor in
                    viewModel.errorMessage = "No se pudo obtener el token de Google"
                    viewModel.state = .unauthenticated
                }
                return
            }

            let authorizationCode = result.serverAuthCode
            let email = result.user.profile?.email

            Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.llego", category: "Auth").info("Inicio con Google exitoso")
            Task { @MainActor in
                await viewModel.signInWithGoogle(
                    idToken: idToken,
                    authorizationCode: authorizationCode,
                    email: email
                )
            }
        }
    }
}

/// Una nube de partículas blancas por cada carácter de la contraseña oculta. `progress` pasa de 0
/// (nube flotando) a 1 (dispersa y desvanecida); al ser `Animatable`, SwiftUI interpola el recorrido.
private struct PasswordParticleField: View, Animatable {
    var count: Int
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private static let slotWidth: CGFloat = 9
    private static let particlesPerCharacter = 7
    private static let maxCharacters = 40
    /// Margen extra del lienzo a cada lado y arriba/abajo, para que las partículas puedan dispersarse.
    private static let bleed: CGFloat = 36

    var body: some View {
        let bleed = Self.bleed
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: count == 0 || progress >= 1)) { timeline in
            Canvas { context, size in
                let time = timeline.date.timeIntervalSinceReferenceDate
                let ease = progress * progress * (3 - 2 * progress)
                let visible = min(count, Self.maxCharacters)
                for index in 0..<visible {
                    for k in 0..<Self.particlesPerCharacter {
                        let seed = Double(index * 31 + k * 7 + 3)
                        let a = Self.noise(seed), b = Self.noise(seed + 1.7), c = Self.noise(seed + 4.3)
                        let phase = c * 6.28
                        let driftX = sin(time * (0.8 + a) + phase) * 2.4
                        let driftY = cos(time * (0.7 + b) + phase) * 3.2
                        let angle = c * 6.28
                        let distance = (26 + a * 52) * ease
                        let x = bleed + Self.slotWidth * (CGFloat(index) + 0.5)
                            + (a - 0.5) * Self.slotWidth * 1.1 + driftX + cos(angle) * distance
                        let y = size.height / 2 + (b - 0.5) * 13 + driftY + sin(angle) * distance - 18 * ease
                        let radius = 0.9 + b * 1.3
                        let opacity = (0.5 + 0.5 * c) * pow(max(0, 1 - progress), 1.2)
                        guard opacity > 0.01 else { continue }
                        context.fill(
                            Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                            with: .color(.white.opacity(opacity)))
                    }
                }
            }
        }
        .frame(height: 24 + bleed * 2)
        .padding(.horizontal, -bleed)
        .padding(.vertical, -bleed)
    }

    /// Número pseudoaleatorio estable en 0...1: cada partícula conserva su sitio entre fotogramas.
    private static func noise(_ seed: Double) -> Double {
        let value = sin(seed * 12.9898) * 43758.5453
        return value - value.rounded(.down)
    }
}

#Preview {
    NavigationStack { LoginView(viewModel: ProfileViewModel()) }
}
