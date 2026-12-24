import Combine
import ExportedKotlinPackages
import Foundation
import LlegoShared
import SwiftUI

@MainActor
class TutorialsViewModel: ObservableObject {
    @Published var tutorials: [Tutorial] = []
    @Published var selectedTutorial: Tutorial?
    @Published var isPlaying: Bool = false
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?

    init() {
        loadTutorials()
    }

    func loadTutorials() {
        guard !isLoading else { return }

        isLoading = true
        errorMessage = nil

        Task {
            defer { isLoading = false }
            do {
                tutorials = try await fetchActiveTutorials()
            } catch {
                tutorials = []
                errorMessage = "Error al cargar tutoriales: \(error.localizedDescription)"
            }
        }
    }

    func selectTutorial(_ tutorial: Tutorial) {
        selectedTutorial = tutorial
        isPlaying = true
    }

    func closeTutorial() {
        selectedTutorial = nil
        isPlaying = false
    }

    // MARK: - Private

    private func fetchActiveTutorials() async throws -> [Tutorial] {
        try await SharedApi.run(jwt: nil) { _ in
            try await ExportedKotlinPackages.cu.llego.shared.api.AppApi.shared.fetchTutorials()
        }.tutorials.map {
            Tutorial(
                id: $0.id,
                title: $0.title,
                description: $0.summary,
                duration: String(format: "%d:%02d", Int($0.durationSeconds) / 60, Int($0.durationSeconds) % 60),
                thumbnailUrl: $0.thumbnailUrl ?? "",
                videoUrl: $0.videoUrl,
                category: $0.tags.first
            )
        }
    }
}
