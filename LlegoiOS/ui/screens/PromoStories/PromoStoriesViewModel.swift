import Combine
import ExportedKotlinPackages
import Foundation
import LlegoShared
import SwiftUI

@MainActor
final class PromoStoriesViewModel: ObservableObject {
    @Published var videos: [PromotionalVideo] = []
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?

    func load() {
        guard !isLoading else { return }

        isLoading = true
        errorMessage = nil

        Task {
            defer { isLoading = false }
            do {
                videos = try await fetchActivePromotionalVideos()
            } catch {
                videos = []
                errorMessage = "Error al cargar promociones: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Private

    private func fetchActivePromotionalVideos() async throws -> [PromotionalVideo] {
        try await SharedApi.run(jwt: nil) { _ in
            try await ExportedKotlinPackages.cu.llego.shared.api.AppApi.shared.fetchPromoVideos()
        }.videos.map {
            PromotionalVideo(
                id: $0.id,
                title: $0.title,
                description: $0.summary,
                duration: Int($0.durationSeconds),
                videoUrl: $0.videoUrl,
                thumbnailUrl: $0.thumbnailUrl,
                branchName: $0.branchName,
                branchAvatarUrl: $0.branchAvatarUrl
            )
        }
    }
}
