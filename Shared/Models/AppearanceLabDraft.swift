import Foundation

/// Value copies only: no SwiftData object or production-setting binding crosses into the Lab.
struct AppearanceLabCategory: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var symbolName: String
    var colorName: String
    var parentID: UUID?
    var isGroup: Bool
}

struct AppearanceLabPalette: Codable, Equatable {
    var categoryTheme: String
    var background: String
    var temporalBackground: String
    var sessionStyle: String
    var categories: [AppearanceLabCategory]
    var capturedAt: Date

    /// Read-only live background overlay; the captured theme/category palette remains intact.
    func followingBackground(background: String, temporalBackground: String) -> Self {
        var result = self
        result.background = background
        result.temporalBackground = temporalBackground
        return result
    }
}

struct WatercolorSettings: Codable, Equatable {
    var intensity: Double = 0.8
    var bloomOpacity: Double = 0.12
    var blurRadius: Double = 65
    var bloomScale: Double = 1.5

    var effectiveOpacity: Double {
        min(max(intensity, 0), 2) * min(max(bloomOpacity, 0), 0.3)
    }
}

enum AppearanceLabStyle: String, CaseIterable, Identifiable {
    case wetPigment
    case vintagePrint

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .wetPigment: "Wet Pigment"
        case .vintagePrint: "Vintage Print"
        }
    }
}

struct VintagePrintSettings: Codable, Equatable {
    var intensity: Double = 0.9
    var inkContrast: Double = 0.55
    var grain: Double = 0.65
    var scale: Double = 1

    var effectiveInkOpacity: Double {
        min(min(max(intensity, 0), 2) * min(max(inkContrast, 0), 1) * 0.6, 0.75)
    }
    var effectiveGrainOpacity: Double {
        min(min(max(intensity, 0), 2) * min(max(grain, 0), 1) * 0.24, 0.5)
    }
}

struct AppearanceLabDraft: Codable, Equatable {
    var version: Int = 1
    var palette: AppearanceLabPalette
    var textures: [String: WatercolorSettings] = [:]
    var printTextures: [String: VintagePrintSettings] = [:]

    init(version: Int = 1, palette: AppearanceLabPalette,
         textures: [String: WatercolorSettings] = [:],
         printTextures: [String: VintagePrintSettings] = [:]) {
        self.version = version
        self.palette = palette
        self.textures = textures
        self.printTextures = printTextures
    }

    private enum CodingKeys: String, CodingKey {
        case version, palette, textures, printTextures
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int.self, forKey: .version)
        palette = try values.decode(AppearanceLabPalette.self, forKey: .palette)
        textures = try values.decode([String: WatercolorSettings].self, forKey: .textures)
        printTextures = try values.decodeIfPresent([String: VintagePrintSettings].self, forKey: .printTextures) ?? [:]
    }

    func texture(for background: String) -> WatercolorSettings {
        textures[background] ?? WatercolorSettings()
    }

    func printTexture(for background: String) -> VintagePrintSettings {
        printTextures[background] ?? VintagePrintSettings()
    }
}

enum AppearanceLabStorage {
    static let key = "dayTimeline.appearanceLab.draft.v1"

    static func load(from defaults: UserDefaults = .standard) -> AppearanceLabDraft? {
        guard let data = defaults.data(forKey: key),
              let draft = try? JSONDecoder().decode(AppearanceLabDraft.self, from: data),
              draft.version == 1 else { return nil }
        return draft
    }

    static func save(_ draft: AppearanceLabDraft, to defaults: UserDefaults = .standard) throws {
        defaults.set(try JSONEncoder().encode(draft), forKey: key)
    }
}
