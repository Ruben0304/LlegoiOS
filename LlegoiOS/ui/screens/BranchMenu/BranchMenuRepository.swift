//
//  BranchMenuRepository.swift
//  LlegoiOS
//
//  Cartas (menú OCR) de sucursales: búsqueda por texto y carta de una sucursal
//

import ExportedKotlinPackages
import Foundation
import LlegoShared

struct BranchMenuInfo: Identifiable, Sendable {
    let id: String
    let branchId: String
    let imageUrl: URL?
    let ocrStatus: String
    let isActive: Bool
}

struct MenuSearchHit: Identifiable, Sendable {
    var id: String { menu.id }
    let menu: BranchMenuInfo
    let branchName: String
    let matchCount: Int
    /// Polígonos normalizados (0-1) de cada coincidencia sobre la imagen de la carta.
    let matches: [[CGPoint]]
}

@MainActor
final class BranchMenuRepository {
    func searchMenus(query: String) async throws -> [MenuSearchHit] {
        try await SharedApi.run(jwt: nil) { _ in
            try await ExportedKotlinPackages.cu.llego.shared.api.SearchApi.shared.searchMenus(
                accessToken: nil, tokenType: nil, query: query, branchType: nil)
        }.results.map { result in
            MenuSearchHit(
                menu: BranchMenuInfo(shared: result.menu),
                branchName: result.branchName ?? "Sucursal",
                matchCount: Int(result.matchCount),
                matches: result.matches.map { $0.polygon.map { CGPoint(x: $0.x, y: $0.y) } })
        }
    }

    func fetchBranchMenu(branchId: String) async throws -> BranchMenuInfo? {
        try await SharedApi.run(jwt: nil) { _ in
            try await ExportedKotlinPackages.cu.llego.shared.api.BranchesApi.shared.fetchBranchMenu(
                accessToken: nil, tokenType: nil, branchId: branchId)
        }.menu.map(BranchMenuInfo.init(shared:))
    }
}

extension BranchMenuInfo {
    fileprivate init(shared menu: ExportedKotlinPackages.cu.llego.shared.catalog.BranchMenu) {
        self.init(
            id: menu.id, branchId: menu.branchId, imageUrl: URL(string: menu.imageUrl),
            ocrStatus: menu.ocrStatus, isActive: menu.isActive)
    }
}
