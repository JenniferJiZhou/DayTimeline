import Foundation

@main
enum AppearanceLabDraftTests {
    static func main() throws {
        let suite = "AppearanceLabTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let production = ["dayTimeline.categoryTheme": "gradientFamilies",
                          "dayTimeline.appBackground": "system",
                          "dayTimeline.temporalBackground": "midnightGreenBeige",
                          "dayTimeline.sessionSurfaceStyle": "clean"]
        for (key, value) in production { defaults.set(value, forKey: key) }
        let parent = UUID()
        let palette = AppearanceLabPalette(categoryTheme: "gradientFamilies", background: "system",
                                           temporalBackground: "midnightGreenBeige", sessionStyle: "clean",
                                           categories: [.init(id: UUID(), name: "Study", symbolName: "book",
                                                              colorName: "gradientFamily03.child.4", parentID: parent, isGroup: false)],
                                           capturedAt: Date(timeIntervalSince1970: 1000))
        var draft = AppearanceLabDraft(palette: palette)
        draft.textures["midnightGreen"] = WatercolorSettings(intensity: 1.5, bloomOpacity: 0.2, blurRadius: 90, bloomScale: 2)
        try AppearanceLabStorage.save(draft, to: defaults)
        assert(AppearanceLabStorage.load(from: defaults) == draft)
        assert(draft.texture(for: "beige") == WatercolorSettings(), "Surface studies must be independent")
        let originalWatercolor = draft.textures
        draft.printTextures["midnightGreen"] = VintagePrintSettings(intensity: 1.2, inkContrast: 0.7, grain: 0.4, scale: 1.3)
        try AppearanceLabStorage.save(draft, to: defaults)
        let restoredPrintDraft = AppearanceLabStorage.load(from: defaults)!
        assert(restoredPrintDraft.printTexture(for: "midnightGreen") == draft.printTextures["midnightGreen"])
        assert(restoredPrintDraft.printTexture(for: "beige") == VintagePrintSettings())
        assert(restoredPrintDraft.textures == originalWatercolor, "Print studies must not overwrite watercolor studies")
        let livePalette = restoredPrintDraft.palette.followingBackground(
            background: "oceanBlue", temporalBackground: "off"
        )
        assert(livePalette.background == "oceanBlue")
        assert(livePalette.temporalBackground == "off")
        assert(livePalette.categoryTheme == palette.categoryTheme)
        assert(livePalette.categories == palette.categories)
        assert(livePalette.sessionStyle == palette.sessionStyle)
        assert(livePalette.capturedAt == palette.capturedAt)
        let liveCombination = livePalette.followingBackground(
            background: "system", temporalBackground: "seaBlueBeige"
        )
        assert(liveCombination.background == "system")
        assert(liveCombination.temporalBackground == "seaBlueBeige")
        assert(restoredPrintDraft.palette == palette, "Following backgrounds must not overwrite the captured palette")
        assert(AppearanceLabStorage.load(from: defaults) == restoredPrintDraft, "A live preview must not rewrite the saved draft")
        // A pre-print draft has no printTextures key; upgrading must retain its palette and studies.
        var oldJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(draft)) as! [String: Any]
        oldJSON.removeValue(forKey: "printTextures")
        defaults.set(try JSONSerialization.data(withJSONObject: oldJSON), forKey: AppearanceLabStorage.key)
        let upgradedDraft = AppearanceLabStorage.load(from: defaults)!
        assert(upgradedDraft.palette == palette)
        assert(upgradedDraft.textures == originalWatercolor)
        assert(upgradedDraft.printTextures.isEmpty)
        assert(VintagePrintSettings(intensity: 0).effectiveInkOpacity == 0)
        assert(VintagePrintSettings(intensity: 0).effectiveGrainOpacity == 0)
        assert(VintagePrintSettings(intensity: -1).effectiveInkOpacity == 0)
        assert(VintagePrintSettings(intensity: 100, inkContrast: 100, grain: 100).effectiveInkOpacity <= 0.75)
        assert(VintagePrintSettings(intensity: 100, inkContrast: 100, grain: 100).effectiveGrainOpacity <= 0.5)
        for (key, value) in production { assert(defaults.string(forKey: key) == value) }
        assert(AppearanceLabStorage.load(from: defaults)?.palette.categories.first?.parentID == parent)
        assert(AppearanceLabStorage.load(from: defaults)?.palette.categories.first?.colorName == "gradientFamily03.child.4")
        defaults.set(Data("broken".utf8), forKey: AppearanceLabStorage.key)
        assert(AppearanceLabStorage.load(from: defaults) == nil)
        draft.version = 999
        try AppearanceLabStorage.save(draft, to: defaults)
        assert(AppearanceLabStorage.load(from: defaults) == nil)
        assert(WatercolorSettings(intensity: 0).effectiveOpacity == 0)
        assert(WatercolorSettings(intensity: -1).effectiveOpacity == 0)
        print("Appearance Lab isolation and persistence tests passed")
    }
}
