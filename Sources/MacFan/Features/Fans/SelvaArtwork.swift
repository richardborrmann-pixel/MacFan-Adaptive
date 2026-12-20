import Foundation
import MacFanCore

/// Display choice only. Does not identify or alter a learning profile.
enum SelvaArtwork: String, CaseIterable {
    case tree, hummingbird, morpho, orchid, technical

    static let batteryChoices: [Self] = [.hummingbird, .morpho, .orchid, .technical]

    var resource: String? {
        switch self {
        case .tree: "SelvaProgress"
        case .hummingbird: "SelvaHummingbird"
        case .morpho: "SelvaMorpho"
        case .orchid: "SelvaOrchid"
        case .technical: nil
        }
    }

    var markers: [Double] {
        switch self {
        case .tree, .technical: SelvaProgressScale.markers
        case .hummingbird: [0.11, 0.30, 0.484, 0.67, 0.86]
        case .morpho: [0.095, 0.27, 0.45, 0.65, 0.88]
        case .orchid: [0.12, 0.29, 0.47, 0.65, 0.87]
        }
    }

    var stageKeys: [String] {
        switch self {
        case .tree, .technical: ["selva.seed", "selva.seedling", "selva.sapling", "selva.tree", "selva.ancient"]
        case .hummingbird: ["selva.egg", "selva.hatchling", "selva.youngBird", "selva.fledged", "selva.hummingbird"]
        case .morpho: ["selva.egg", "selva.caterpillar", "selva.chrysalis", "selva.emerging", "selva.morpho"]
        case .orchid: ["selva.bud", "selva.buds", "selva.opening", "selva.partialBloom", "selva.fullBloom"]
        }
    }

    var labelKey: String { "selva.motif." + rawValue }
}
