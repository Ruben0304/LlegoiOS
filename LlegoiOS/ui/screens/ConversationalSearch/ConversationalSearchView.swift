import os
//
//  ConversationalSearchView.swift
//  LlegoiOS
//
//  Pantalla de búsqueda conversacional minimalista
//  Input estilo iMessage + selector de modo
//

import Combine
import MapKit
import SwiftUI

enum SearchMode: CaseIterable {
    case search
    case purchase

    var title: String {
        switch self {
        case .search:
            return "Busqueda"
        case .purchase:
            return "Compra"
        }
    }
}

struct ConversationalSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel = ConversationalSearchViewModel()
    @ObservedObject private var gradientManager = GradientStateManager.shared
    @Environment(\.colorScheme) private var colorScheme

    // Índice de categoría desde HomeView para mantener el mismo fondo
    let categoryIndex: Int

    // Search mode
    @State private var searchMode: SearchMode = .search

    // Message input
    @State private var messageText: String = ""
    @State private var selectedProductId: String?
    @FocusState private var isMessageFocused: Bool

    var body: some View {
        ZStack {
            // Fondo gradiente sutil que se sincroniza con ProductFeedView
            feedGradientBackground
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.8), value: gradientManager.currentCategoryIndex)

            conversationList
        }
        .navigationBarBackButtonHidden(true)
        .toolbar {
            // Back button con animación de gradiente al regresar
            ToolbarItem(placement: .navigationBarLeading) {
                BackButton(action: {
                    dismiss()  // Acción para el botón plus (adjuntar archivos, etc.)
                })
            }

            // Input en el toolbar inferior
            ToolbarItem(placement: .bottomBar) {
                messageInputToolbar
            }

            // Botón de enviar en el toolbar inferior - estilo estándar
            ToolbarItem(placement: .bottomBar) {
                // Mientras responde, el mismo botón pasa a ser "parar".
                Button(action: sendOrStop) {
                    Image(systemName: viewModel.isGenerating ? "stop.circle.fill" : "paperplane")
                        .scaledFont(size: 16, weight: .semibold, relativeTo: .body)
                        .foregroundColor(gradientManager.currentAccentColor)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel(viewModel.isGenerating ? "Parar respuesta" : "Enviar mensaje")
                .disabled(!viewModel.isGenerating && !hasText)
            }
        }
        .onAppear {

            // Establecer el índice de categoría para mantener el mismo fondo de HomeView
            gradientManager.setCategoryIndex(categoryIndex)

            // Mensaje inicial del asistente
            if viewModel.messages.isEmpty {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.85).delay(0.15)) {
                    viewModel.sendWelcomeMessage(mode: searchMode)
                }
            }
        }
        .fullScreenCover(item: $selectedProductId) { productId in
            ProductDetailView(productId: productId)
        }
    }

    // MARK: - Conversación

    private var conversationList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 16) {
                    ForEach(viewModel.messages) { message in
                        MessageBubble(
                            message: message,
                            selectedProductId: $selectedProductId,
                            isLoadingProducts: viewModel.loadingProductsMessageId == message.id,
                            onRetry: { viewModel.retryLastMessage() }
                        )
                        .id(message.id)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    // Mientras no haya preguntado nada, se le enseña qué puede pedir.
                    if !viewModel.messages.isEmpty, !viewModel.messages.contains(where: \.isFromUser) {
                        AISuggestionChips { suggestion in
                            messageText = ""
                            viewModel.sendMessage(suggestion)
                        }
                        .transition(.opacity)
                    }

                    if viewModel.isTyping {
                        TypingIndicator()
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
                .animation(.spring(response: 0.45, dampingFraction: 0.86), value: viewModel.messages.count)
                .animation(.easeOut(duration: 0.25), value: viewModel.isTyping)
                .padding(.horizontal, 16)
                .padding(.vertical, 20)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.messages.count) { _, _ in
                scrollToBottom(proxy)
            }
            // La respuesta crece mientras llega: sin esto se quedaría por debajo de lo visible.
            .onChange(of: viewModel.messages.last?.text) { _, _ in
                scrollToBottom(proxy, animated: false)
            }
            .onChange(of: viewModel.isTyping) { _, typing in
                if typing { scrollToBottom(proxy) }
            }
        }
    }

    // MARK: - Feed Gradient Background (más notable para conversational search)
    private var feedGradientBackground: some View {
        let palette = gradientManager.getCurrentGradientPalette()

        return ZStack {
            // Base color - más visible
            palette.veryLight
                .opacity(0.6)

            // Gradiente más notable
            RadialGradient(
                gradient: Gradient(stops: [
                    .init(color: palette.light.opacity(0.3), location: 0.0),
                    .init(color: palette.veryLight.opacity(0.5), location: 0.4),
                    .init(
                        color: Color.white.opacity(colorScheme == .dark ? 0.1 : 0.9), location: 1.0),
                ]),
                center: UnitPoint(x: 0.85, y: 0.15),
                startRadius: 10,
                endRadius: 600
            )
        }
    }

    // MARK: - Message Input Toolbar
    private var messageInputToolbar: some View {
        TextField("Mensaje", text: $messageText)
            .autocorrectionDisabled()
            .focused($isMessageFocused)
            .submitLabel(.send)
            .onSubmit {
                handleSendAction()
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
    }

    private func sendOrStop() {
        if viewModel.isGenerating {
            viewModel.stopGenerating()
        } else {
            handleSendAction()
        }
    }

    private var hasText: Bool {
        !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool = true) {
        guard let last = viewModel.messages.last else { return }
        if animated {
            withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(last.id, anchor: .bottom) }
        } else {
            proxy.scrollTo(last.id, anchor: .bottom)
        }
    }

    // MARK: - Send Action Handler
    private func handleSendAction() {
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.llego", category: "Chat").debug("Mensaje: \(messageText, privacy: .private)")

        if messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {

            // Mostrar feedback de error
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.error)

        } else {
            sendMessage()
        }
    }

    // MARK: - Actions
    private func sendMessage() {
        guard !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        let textToSend = messageText
        messageText = ""

        Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.llego", category: "Chat").debug("Enviando mensaje: \(textToSend, privacy: .private)")

        // Enviar al ViewModel
        viewModel.sendMessage(textToSend)
    }

}

// MARK: - Supporting Components

struct MessageBubble: View {
    let message: ConversationalChatMessage
    @Binding var selectedProductId: String?
    var isLoadingProducts: Bool = false
    var onRetry: (() -> Void)? = nil
    @State private var containerWidth: CGFloat = 0

    /// 84 % del ancho que le da la pantalla (no `UIScreen`, que falla en iPad y pantalla dividida).
    private var maxAssistantWidth: CGFloat {
        containerWidth > 0 ? containerWidth * 0.84 : .infinity
    }

    var body: some View {
        Group {
            if message.isFromUser {
                userBody
            } else {
                assistantBody
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { containerWidth = $0 }
    }

    // MARK: - Mensaje del usuario
    private var userBody: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Spacer(minLength: 40)

            StreamingMarkdownText(text: message.text, isFromUser: true)
                .scaledFont(size: 16, relativeTo: .body)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background {
                    RoundedRectangle(cornerRadius: 18).fill(.regularMaterial)
                }
                .foregroundColor(.primary)
        }
    }

    // MARK: - Mensaje del asistente
    private var assistantBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Respuesta de texto — mismo ancho máximo que los cards
            StreamingMarkdownText(text: message.text, isFromUser: false)
                .scaledFont(size: 16, relativeTo: .body)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background {
                    RoundedRectangle(cornerRadius: 18).fill(.regularMaterial)
                }
                .foregroundColor(.primary)
                .frame(maxWidth: maxAssistantWidth, alignment: .leading)

            if message.isRetryable, let onRetry {
                Button(action: onRetry) {
                    Label("Reintentar", systemImage: "arrow.clockwise")
                        .scaledFont(size: 14, weight: .semibold, relativeTo: .subheadline)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(GradientStateManager.shared.currentAccentColor.opacity(0.14)))
                        .foregroundStyle(GradientStateManager.shared.currentAccentColor)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            // Indicador mientras se cargan los productos (tras el streaming)
            if isLoadingProducts {
                ProductsLoadingIndicator()
                    .frame(maxWidth: maxAssistantWidth, alignment: .leading)
            }

            // Entidades — mismo ancho que la respuesta
            if let responseType = message.responseType {
                let responseTypeLower = responseType.lowercased()

                if responseTypeLower == "search_products",
                    let productEntities = message.productEntities,
                    !productEntities.isEmpty
                {
                    VStack(spacing: 10) {
                        ForEach(Array(productEntities.enumerated()), id: \.element.id) { index, product in
                            AIProductCard(product: product)
                                .cascadeIn(index: index)
                                .onTapGesture {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    selectedProductId = product.id
                                }
                                .accessibilityElement(children: .combine)
                                .accessibilityAddTraits(.isButton)
                        }
                    }
                    .frame(maxWidth: maxAssistantWidth, alignment: .leading)
                } else if responseTypeLower == "search_branches",
                    let branchEntities = message.branchEntities,
                    !branchEntities.isEmpty
                {
                    VStack(spacing: 10) {
                        ForEach(Array(branchEntities.enumerated()), id: \.element.id) { index, branch in
                            NavigationLink(destination: StoreDetailView(store: branch.toStore())) {
                                AIStoreCard(branch: branch)
                            }
                            .buttonStyle(.plain)
                            .cascadeIn(index: index)
                        }
                    }
                    .frame(maxWidth: maxAssistantWidth, alignment: .leading)
                }
            }

            // Avatar de Llego al final de toda la respuesta
            HStack(spacing: 6) {
                Image("icon")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 22, height: 22)
                    .clipShape(Circle())
                    .shadow(color: .black.opacity(0.12), radius: 3, x: 0, y: 1)
                Text("Llego AI")
                    .scaledFont(size: 11, weight: .medium, relativeTo: .caption)
                    .foregroundColor(.secondary)
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Products Loading Indicator
struct ProductsLoadingIndicator: View {
    @State private var shimmerOffset: CGFloat = -1.0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ProgressView()
                    .scaleEffect(0.7)
                    .tint(.secondary)
                Text("Cargando productos…")
                    .scaledFont(size: 12.5, weight: .medium, relativeTo: .footnote)
                    .foregroundColor(.secondary)
            }

            // Skeleton de un card de producto con shimmer
            HStack(spacing: 12) {
                Circle()
                    .fill(skeletonFill)
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 8) {
                    RoundedRectangle(cornerRadius: 6).fill(skeletonFill)
                        .frame(height: 12).frame(maxWidth: 170, alignment: .leading)
                    RoundedRectangle(cornerRadius: 6).fill(skeletonFill)
                        .frame(height: 10).frame(maxWidth: 110, alignment: .leading)
                    RoundedRectangle(cornerRadius: 6).fill(skeletonFill)
                        .frame(width: 70, height: 12)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.regularMaterial)
            )
            .overlay(
                LinearGradient(
                    gradient: Gradient(colors: [
                        Color.white.opacity(0.0),
                        Color.white.opacity(0.55),
                        Color.white.opacity(0.0),
                    ]),
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 110)
                .offset(x: shimmerOffset * 320)
            )
            .mask(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .onAppear {
            withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) {
                shimmerOffset = 2.0
            }
        }
    }

    private var skeletonFill: Color { Color.primary.opacity(0.08) }
}

struct TypingIndicator: View {
    @State private var shimmerOffset: CGFloat = -1.0
    @State private var startedAt = Date()
    @ObservedObject private var gradientManager = GradientStateManager.shared

    private static let steps = [
        "Entendiendo lo que buscas…",
        "Buscando en los negocios cercanos…",
        "Comparando precios…",
        "Preparando tu respuesta…",
    ]

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Image("icon")
                .resizable()
                .scaledToFill()
                .frame(width: 32, height: 32)
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.15), radius: 4, x: 0, y: 2)

            VStack(alignment: .leading, spacing: 10) {
                // El texto avanza solo y se queda en el último paso si la respuesta tarda.
                TimelineView(.periodic(from: startedAt, by: 1.8)) { timeline in
                    let step = min(Self.steps.count - 1, Int(timeline.date.timeIntervalSince(startedAt) / 1.8))
                    Text(Self.steps[step])
                        .scaledFont(size: 13, weight: .medium, relativeTo: .footnote)
                        .foregroundStyle(.secondary)
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.3), value: step)
                }

                VStack(alignment: .leading, spacing: 8) {
                    skeletonLine(width: 220)
                    skeletonLine(width: 180)
                    skeletonLine(width: 140)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 18).fill(.regularMaterial))
            .overlay(
                LinearGradient(
                    colors: [.white.opacity(0), .white.opacity(0.6), .white.opacity(0)],
                    startPoint: .leading, endPoint: .trailing)
                    .frame(width: 100)
                    .offset(x: shimmerOffset * 300)
            )
            .mask(RoundedRectangle(cornerRadius: 18))

            Spacer()
        }
        .onAppear {
            startedAt = Date()
            withAnimation(.linear(duration: 1.5).repeatForever(autoreverses: false)) {
                shimmerOffset = 2.0
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Llego AI está preparando la respuesta")
    }

    private func skeletonLine(width: CGFloat) -> some View {
        let accent = gradientManager.currentAccentColor
        return RoundedRectangle(cornerRadius: 8)
            .fill(LinearGradient(colors: [accent.opacity(0.22), accent.opacity(0.10)],
                                 startPoint: .leading, endPoint: .trailing))
            .frame(width: width, height: 12)
    }
}

/// Sugerencias de qué pedir mientras la conversación no ha empezado.
struct AISuggestionChips: View {
    let onSelect: (String) -> Void
    @ObservedObject private var gradientManager = GradientStateManager.shared

    private static let suggestions: [(icon: String, text: String)] = [
        ("fork.knife", "Pizza y refresco para dos"),
        ("gift", "Algo dulce para regalar"),
        ("tag", "Lo más barato para almorzar"),
        ("storefront", "¿Qué negocios hay abiertos cerca?"),
    ]

    var body: some View {
        let accent = gradientManager.currentAccentColor
        VStack(alignment: .leading, spacing: 10) {
            Text("Prueba con…")
                .scaledFont(size: 13, weight: .semibold, relativeTo: .footnote)
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            ForEach(Array(Self.suggestions.enumerated()), id: \.offset) { index, item in
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onSelect(item.text)
                } label: {
                    Label(item.text, systemImage: item.icon)
                        .scaledFont(size: 15, weight: .medium, relativeTo: .subheadline)
                        .foregroundStyle(accent.mix(with: .black, by: 0.25))
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(accent.opacity(0.12)))
                        .overlay(Capsule().strokeBorder(accent.opacity(0.25), lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .cascadeIn(index: index + 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 6)
    }
}

/// Entrada escalonada: cada elemento aparece con un pequeño retraso respecto al anterior.
private struct CascadeIn: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 16)
            .scaleEffect(shown || reduceMotion ? 1 : 0.97)
            .onAppear {
                withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.82).delay(Double(index) * 0.07)) {
                    shown = true
                }
            }
    }
}

extension View {
    fileprivate func cascadeIn(index: Int) -> some View { modifier(CascadeIn(index: index)) }
}

// MARK: - StreamingMarkdownText
struct StreamingMarkdownText: View {
    let text: String
    let isFromUser: Bool

    @State private var displayedText: String = ""
    @State private var currentIndex: Int = 0
    @State private var opacity: Double = 0
    @State private var timer: Timer?

    var body: some View {
        Text(attributedText)
            .opacity(opacity)
            .onAppear {
                startStreaming()
            }
            .onChange(of: text) { _, newValue in
                updateForIncomingText(newValue)
            }
            .onDisappear {
                timer?.invalidate()
            }
    }

    private var attributedText: AttributedString {
        // Intentar parsear como Markdown
        if let attributed = try? AttributedString(
            markdown: displayedText,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace))
        {
            return attributed
        }
        // Si falla, devolver texto plano
        return AttributedString(displayedText)
    }

    private func startStreaming() {
        // Si es del usuario, mostrar todo de inmediato
        if isFromUser {
            displayedText = text
            withAnimation(.easeIn(duration: 0.2)) {
                opacity = 1.0
            }
            return
        }

        // Para mensajes del asistente, el backend ya entrega chunks;
        // reflejamos el texto directamente para no duplicar efecto de streaming.
        displayedText = text
        withAnimation(.easeIn(duration: 0.3)) {
            opacity = 1.0
        }
    }

    private func updateForIncomingText(_ newText: String) {
        timer?.invalidate()

        if isFromUser {
            displayedText = newText
            if opacity < 1.0 {
                withAnimation(.easeIn(duration: 0.2)) {
                    opacity = 1.0
                }
            }
            return
        }

        displayedText = newText
        if opacity < 1.0 {
            withAnimation(.easeIn(duration: 0.2)) {
                opacity = 1.0
            }
        }
    }
}

// MARK: - Preview
#Preview("Conversational Search") {
    NavigationStack {
        ConversationalSearchView(categoryIndex: 0)
    }
}
