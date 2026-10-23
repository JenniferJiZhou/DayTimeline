import SwiftUI

@main
enum CustomAppearanceTests {
    static func main() {
        assert(CategoryTheme.allCases == [
            .default, .modernEarth, .auroraEmber, .electricBloom, .gradientFamilies,
        ])
        assert(CategoryTheme.presetRoles == [
            "lightPink", "pink", "orange", "yellow", "lightGreen",
            "green", "teal", "blue", "deepBlue", "purple",
        ])
        assert(CategoryTheme.allCases.filter { $0 != .gradientFamilies }.allSatisfy { $0.swatches.count == 10 })
        assert(CategoryTheme.allCases.filter { $0 != .gradientFamilies }.allSatisfy {
            Set($0.swatches.map(\.hex)).count == 10
        })

        assert(CategoryTheme.modernEarth.swatches.map(\.hex) == [
            "#F2E9D8", "#59718A", "#2F6F6D", "#E07A47", "#D4A72C",
            "#8FA68F", "#C47C8A", "#5B3462", "#303238", "#A58FA6",
        ])
        assert(CategoryTheme.auroraEmber.swatches.map(\.hex) == [
            "#07161B", "#0D3336", "#17545A", "#2B7378", "#86BEC1",
            "#D2AF78", "#F3A066", "#E9653F", "#F05F50", "#4C46C8",
        ])
        assert(CategoryTheme.electricBloom.swatches.map(\.hex) == [
            "#FE6237", "#FFB62E", "#7CC3FF", "#4164FF", "#FF6B75",
            "#8B5CF6", "#38D4C5", "#35A76F", "#18254A", "#AAB8C8",
        ])
        assert(CategoryColorFamily.allCases.map(\.rawValue) == [
            "gradientFamily01", "gradientFamily02", "gradientFamily03",
            "gradientFamily04", "gradientFamily05", "gradientFamily06",
            "gradientFamily07", "gradientFamily08",
        ])
        assert(CategoryColorFamily.gradient01.swatches.map(\.hex) == [
            "#FFCEE3", "#CCB9DA", "#9AA3D2", "#678EC9",
            "#516AAE", "#3C4692", "#262277",
        ])
        assert(CategoryColorFamily.gradient02.swatches.map(\.hex) == [
            "#FFE28D", "#FDD796", "#FCCC9F", "#FAC1A8",
            "#AD8984", "#605161", "#13193D",
        ])
        assert(CategoryColorFamily.gradient03.swatches.map(\.hex) == [
            "#F9D2E4", "#C8CFD4", "#98CCC5", "#67C9B5",
            "#45B0A1", "#22978D", "#007E79",
        ])
        assert(CategoryColorFamily.gradient04.swatches.map(\.hex) == [
            "#FFE28D", "#B5CEA3", "#6BBBB9", "#21A7CF",
            "#5DC4DD", "#98E2EC", "#D4FFFA",
        ])
        assert(CategoryColorFamily.gradient05.swatches.map(\.hex) == [
            "#FEDFCB", "#AFB78F", "#5F9052", "#106816",
            "#5F865D", "#ADA4A4", "#FCC2EB",
        ])
        assert(CategoryColorFamily.gradient06.swatches.map(\.hex) == [
            "#FEDFCB", "#BC9DAF", "#7B5C93", "#391A77",
            "#7A529E", "#BB8AC4", "#FCC2EB",
        ])
        let warmFamilies: [(String, [String])] = [
            ("gradientFamily07", ["#8F5B38", "#DFC05E", "#E9AF5D", "#DC9342", "#B9793C", "#9EAD90", "#73808A"]),
            ("gradientFamily08", ["#F8DED3", "#D5CBB8", "#E39A86", "#D87868", "#A86F83", "#9B87B4", "#69717B"]),
        ]
        for (identifier, expectedColors) in warmFamilies {
            guard let family = CategoryColorFamily(rawValue: identifier) else {
                fatalError("Approved warm family is unavailable: \(identifier)")
            }
            assert(family.swatches.map(\.hex) == expectedColors)
            for prefersLightBackground in [true, false] {
                assert(family.subcategoryColorNames.compactMap {
                    CategoryColorFamily.hex(for: $0, prefersLightBackground: prefersLightBackground)
                } == expectedColors, "Child colors must retain the approved palette in both appearances")
            }
        }
        assert(CategoryTheme.gradientFamilies.swatches(prefersLightBackground: true).map(\.hex) == [
            "#9AA3D2", "#FCCC9F", "#98CCC5", "#6BBBB9", "#5F9052", "#7B5C93",
            "#E9AF5D", "#E39A86",
        ])
        assert(CategoryTheme.gradientFamilies.swatches(prefersLightBackground: false).map(\.hex) == [
            "#678EC9", "#FAC1A8", "#67C9B5", "#21A7CF", "#106816", "#391A77",
            "#DC9342", "#D87868",
        ])
        assert((0..<10).map { CategoryColorFamily.assigned(toTopLevelIndex: $0).rawValue } == [
            "gradientFamily01", "gradientFamily02", "gradientFamily03",
            "gradientFamily04", "gradientFamily05", "gradientFamily06",
            "gradientFamily07", "gradientFamily08",
            "gradientFamily01", "gradientFamily02",
        ])
        assert(CategoryTheme.presetRoles.compactMap(CategoryTheme.gradientFamilies.mappedHex(forPresetRole:)) == [
            "#9AA3D2", "#FCCC9F", "#98CCC5", "#6BBBB9", "#5F9052", "#7B5C93",
            "#9AA3D2", "#FCCC9F", "#98CCC5", "#6BBBB9",
        ], "Adding families must not remap existing legacy preset colors")

        for family in CategoryColorFamily.allCases {
            assert(family.parentHex(prefersLightBackground: true) == family.swatches[2].hex)
            assert(family.parentHex(prefersLightBackground: false) == family.swatches[3].hex)
            assert(family.subcategoryColorNames.count == 7)
            let childColors = family.subcategoryColorNames.compactMap {
                CategoryColorFamily.hex(
                    for: $0,
                    prefersLightBackground: true
                )
            }
            assert(childColors == family.swatches.map(\.hex))
            assert(CategoryColorFamily.hex(
                for: family.rawValue,
                prefersLightBackground: true
            ) == family.swatches[2].hex)
            assert(CategoryColorFamily.hex(
                for: family.rawValue,
                prefersLightBackground: false
            ) == family.swatches[3].hex)
        }

        for theme in CategoryTheme.allCases where theme != .gradientFamilies {
            let mapped = CategoryTheme.presetRoles.compactMap(theme.mappedHex(forPresetRole:))
            assert(mapped.count == 10)
            assert(Set(mapped).count == 10)
            assert(mapped == CategoryTheme.presetRoles.compactMap(theme.mappedHex(forPresetRole:)))
            assert(theme.mappedHex(forPresetRole: "custom:#123456") == nil)
            assert(theme.mappedHex(forPresetRole: "removed") == nil)
        }

        assert(CategoryTheme.resolved(rawValue: "removed") == .default)
        assert(CategoryTheme.resolved(rawValue: nil) == .default)
        assert(AppBackgroundChoice.resolved(rawValue: "removed") == .system)
        assert(AppBackgroundChoice.resolved(rawValue: nil) == .system)
        let savedNavyBackground = AppBackgroundChoice.resolved(rawValue: "navyBlue")
        assert(savedNavyBackground.displayName == "Navy Blue", "Saved Navy Blue must not fall back to the system background")
        assert(savedNavyBackground.calendarColorScheme == .dark)
        assert(savedNavyBackground.resolvedForegroundRGB == RGBColor(hex: "#FFFFFF"))
        assert(savedNavyBackground.rgb == RGBColor(hex: "#153C5C"))
        assert(AppBackgroundChoice.allCases.map(\.hex) == [
            nil, "#0A3323", "#839958", "#F7F4D5", "#D3968C", "#105666",
            "#131940", "#153C5C", "#4D749F", "#3E6491", "#D6D1C0", "#030303", "#40342B", "#515159",
        ])
        assert(AppBackgroundChoice.allCases.map(\.foregroundHex) == [
            nil, "#839958", "#105666", "#839958", "#F7F4D5", "#D3968C",
            nil, nil, nil, nil, nil, nil, nil, nil,
        ])
        assert(AppBackgroundChoice.resolved(rawValue: "maroon") == .system)
        assert(AppBackgroundChoice.system.displayName == "None")

        assert(
            CalendarBackgroundPolicy.backgroundAfterSelectingTemporal(
                .midnightGreenBeige,
                currentBackground: .rosyBrown
            ) == .system
        )
        assert(
            CalendarBackgroundPolicy.backgroundAfterSelectingTemporal(
                .off,
                currentBackground: .rosyBrown
            ) == .rosyBrown
        )
        assert(
            CalendarBackgroundPolicy.effectiveBackground(
                selectedBackground: .system,
                temporalBackground: .midnightGreenBeige,
                systemColorScheme: .light
            ) == .beige
        )
        assert(
            CalendarBackgroundPolicy.effectiveBackground(
                selectedBackground: .system,
                temporalBackground: .midnightGreenBeige,
                systemColorScheme: .dark
            ) == .midnightGreen
        )
        assert(
            CalendarBackgroundPolicy.effectiveBackground(
                selectedBackground: .rosyBrown,
                temporalBackground: .midnightGreenBeige,
                systemColorScheme: .dark
            ) == .rosyBrown
        )

        assert(AppBackgroundChoice.darkGreen.resolvedForegroundRGB == RGBColor(hex: "#839958"))
        assert(AppBackgroundChoice.midnightGreen.resolvedForegroundRGB == RGBColor(hex: "#D3968C"))
        assert(AppBackgroundChoice.boneWhite.resolvedForegroundRGB == RGBColor(hex: "#000000"))
        assert(AppBackgroundChoice.neonNavy.resolvedForegroundRGB == RGBColor(hex: "#FFFFFF"))
        assert(AppBackgroundChoice.blackArmor.resolvedForegroundRGB == RGBColor(hex: "#FFFFFF"))

        let savedNavyBeige = TimelineTemporalBackgroundChoice.resolved(rawValue: "navyBlueBeige")
        assert(savedNavyBeige.pastBackground == .navyBlue, "Saved combination must resolve Navy Blue as the past surface")
        assert(savedNavyBeige.futureBackground == .beige)
        assert(savedNavyBeige.counterpart(to: .navyBlue) == .beige)
        assert(savedNavyBeige.counterpart(to: .beige) == .navyBlue)
        assert(CalendarBackgroundPolicy.effectiveBackground(selectedBackground: .system, temporalBackground: savedNavyBeige, systemColorScheme: .dark) == .navyBlue)
        assert(CalendarBackgroundPolicy.effectiveBackground(selectedBackground: .system, temporalBackground: savedNavyBeige, systemColorScheme: .light) == .beige)
        assert(TimelineTemporalBackgroundChoice.allCases == [
            .off,
            savedNavyBeige,
            .seaBlueBeige,
            .midnightGreenBeige,
            .midnightGreenRosyBrown,
            .midnightGreenBoneWhite,
            .beigeRosyBrown,
            .darkGreenMossGreen,
            .darkSoulBoneWhite,
        ])
        assert(TimelineTemporalBackgroundChoice.midnightGreenBeige.pastBackground == .midnightGreen)
        let seaBeige = TimelineTemporalBackgroundChoice.resolved(rawValue: "seaBlueBeige")
        assert(AppBackgroundChoice.resolved(rawValue: "seaBlue") == .skyBlue, "Existing saved selections must retain their original color after the rename")
        assert(AppBackgroundChoice.skyBlue.hex == "#4D749F")
        assert(AppBackgroundChoice.seaBlue.hex == "#3E6491")
        assert(seaBeige.pastBackground == .seaBlue && seaBeige.futureBackground == .beige)
        assert(CalendarBackgroundPolicy.foregroundRGB(for: .seaBlue, selectedBackground: .system, temporalBackground: seaBeige) == AppBackgroundChoice.beige.rgb)
        assert(CalendarBackgroundPolicy.foregroundRGB(for: .beige, selectedBackground: .system, temporalBackground: seaBeige) == AppBackgroundChoice.seaBlue.rgb)
        assert(CalendarBackgroundPolicy.effectiveBackground(selectedBackground: .system, temporalBackground: seaBeige, systemColorScheme: .dark) == .seaBlue)
        assert(CalendarBackgroundPolicy.effectiveBackground(selectedBackground: .system, temporalBackground: seaBeige, systemColorScheme: .light) == .beige)
        assert(TimelineTemporalBackgroundChoice.midnightGreenBeige.futureBackground == .beige)
        assert(TimelineTemporalBackgroundChoice.midnightGreenRosyBrown.pastBackground == .midnightGreen)
        assert(TimelineTemporalBackgroundChoice.midnightGreenRosyBrown.futureBackground == .rosyBrown)
        assert(TimelineTemporalBackgroundChoice.midnightGreenBoneWhite.pastBackground == .midnightGreen)
        assert(TimelineTemporalBackgroundChoice.midnightGreenBoneWhite.futureBackground == .boneWhite)
        assert(TimelineTemporalBackgroundChoice.beigeRosyBrown.pastBackground == .beige)
        assert(TimelineTemporalBackgroundChoice.beigeRosyBrown.futureBackground == .rosyBrown)
        assert(TimelineTemporalBackgroundChoice.darkGreenMossGreen.pastBackground == .darkGreen)
        assert(TimelineTemporalBackgroundChoice.darkGreenMossGreen.futureBackground == .mossGreen)
        assert(TimelineTemporalBackgroundChoice.darkSoulBoneWhite.pastBackground == .darkSoul)
        assert(TimelineTemporalBackgroundChoice.darkSoulBoneWhite.futureBackground == .boneWhite)
        assert(
            TimelineTemporalBackgroundChoice.midnightGreenBoneWhite.counterpart(
                to: .midnightGreen
            ) == .boneWhite
        )
        assert(
            TimelineTemporalBackgroundChoice.midnightGreenBoneWhite.counterpart(
                to: .boneWhite
            ) == .midnightGreen
        )
        assert(
            TimelineTemporalBackgroundChoice.midnightGreenBoneWhite.counterpart(
                to: .beige
            ) == nil
        )
        assert(TimelineTemporalBackgroundChoice.off.pastBackground == nil)
        assert(TimelineTemporalBackgroundChoice.off.futureBackground == nil)
        assert(TimelineTemporalBackgroundChoice.resolved(rawValue: nil) == .off)
        assert(TimelineTemporalBackgroundChoice.resolved(rawValue: "removed") == .off)

        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let referenceDay = utcCalendar.date(from: DateComponents(
            year: 2026, month: 9, day: 7
        ))!
        let noon = utcCalendar.date(byAdding: .hour, value: 12, to: referenceDay)!
        let morning = utcCalendar.date(byAdding: .hour, value: 9, to: referenceDay)!
        let evening = utcCalendar.date(byAdding: .hour, value: 18, to: referenceDay)!
        let previousDay = utcCalendar.date(byAdding: .day, value: -1, to: referenceDay)!
        let nextDay = utcCalendar.date(byAdding: .day, value: 1, to: referenceDay)!
        assert(TimelineTemporalBackgroundPolicy.pastFraction(
            for: referenceDay,
            comparedTo: noon,
            calendar: utcCalendar
        ) == 0.5)
        assert(TimelineTemporalBackgroundPolicy.pastFraction(
            for: previousDay,
            comparedTo: noon,
            calendar: utcCalendar
        ) == 1)
        assert(TimelineTemporalBackgroundPolicy.pastFraction(
            for: nextDay,
            comparedTo: noon,
            calendar: utcCalendar
        ) == 0)
        assert(
            CalendarBackgroundPolicy.background(
                at: morning,
                comparedTo: noon,
                selectedBackground: .system,
                temporalBackground: .midnightGreenBeige
            ) == .midnightGreen
        )
        assert(
            CalendarBackgroundPolicy.background(
                at: evening,
                comparedTo: noon,
                selectedBackground: .system,
                temporalBackground: .midnightGreenBeige
            ) == .beige
        )
        assert(
            CalendarBackgroundPolicy.background(
                at: morning,
                comparedTo: noon,
                selectedBackground: .rosyBrown,
                temporalBackground: .midnightGreenBeige
            ) == .rosyBrown
        )
        assert(
            CalendarBackgroundPolicy.foregroundRGB(
                at: morning,
                comparedTo: noon,
                selectedBackground: .system,
                temporalBackground: .midnightGreenBoneWhite
            ) == RGBColor(hex: "#D6D1C0")
        )
        assert(
            CalendarBackgroundPolicy.foregroundRGB(
                at: evening,
                comparedTo: noon,
                selectedBackground: .system,
                temporalBackground: .midnightGreenBoneWhite
            ) == RGBColor(hex: "#105666")
        )
        assert(
            CalendarBackgroundPolicy.foregroundRGB(
                at: evening,
                comparedTo: noon,
                selectedBackground: .mossGreen,
                temporalBackground: .midnightGreenBoneWhite
            ) == RGBColor(hex: "#105666")
        )
        assert(
            CalendarBackgroundPolicy.sessionTextBackgrounds(
                from: morning,
                to: evening,
                comparedTo: noon,
                selectedBackground: .system,
                temporalBackground: .midnightGreenBeige
            ) == [.midnightGreen, .beige]
        )
        assert(
            CalendarBackgroundPolicy.sessionTextBackgrounds(
                from: noon,
                to: evening,
                comparedTo: morning,
                selectedBackground: .system,
                temporalBackground: .midnightGreenBeige
            ) == [.beige]
        )

        let validHexValues = CategoryTheme.allCases.flatMap { $0.swatches.map(\.hex) }
            + CategoryColorFamily.allCases.flatMap { $0.swatches.map(\.hex) }
            + AppBackgroundChoice.allCases.compactMap(\.hex)
        assert(validHexValues.allSatisfy { RGBColor(hex: $0) != nil })
        assert(RGBColor(hex: "#12345") == nil)
        assert(RGBColor(hex: "not-a-color") == nil)

        assert(RGBColor(hex: "#FFFFFF")?.relativeLuminance == 1)
        assert(RGBColor(hex: "#000000")?.relativeLuminance == 0)
        assert(AppBackgroundChoice.system.calendarColorScheme == nil)
        assert(AppBackgroundChoice.boneWhite.calendarColorScheme == .light)
        assert(AppBackgroundChoice.darkGreen.calendarColorScheme == .dark)
        assert(AppBackgroundChoice.mossGreen.calendarColorScheme == .light)
        assert(AppBackgroundChoice.beige.calendarColorScheme == .light)
        assert(AppBackgroundChoice.rosyBrown.calendarColorScheme == .dark)
        assert(AppBackgroundChoice.midnightGreen.calendarColorScheme == .dark)
        assert(AppBackgroundChoice.neonNavy.calendarColorScheme == .dark)
        assert(AppBackgroundChoice.blackArmor.calendarColorScheme == .dark)
        assert(AppBackgroundChoice.demitasse.calendarColorScheme == .dark)
        assert(AppBackgroundChoice.darkSoul.calendarColorScheme == .dark)

        assert(SessionSurfaceStyle.allCases == [.clean, .ember])
        assert(SessionSurfaceStyle.clean.rawValue == "clean")
        assert(SessionSurfaceStyle.ember.rawValue == "ember")
        assert(SessionSurfaceStyle.resolved(rawValue: nil) == .clean)
        assert(SessionSurfaceStyle.resolved(rawValue: "removed") == .clean)
        assert(AppBackgroundChoice.neonNavy.rgb == RGBColor(hex: "#131940"))
        assert(AppBackgroundChoice.system.rgb == nil)

        assert(AppBackgroundChoice.system.calendarHeaderSurfaceStyle == .systemSecondary)
        assert(CalendarBackgroundPolicy.headerOpacity(reduceTransparency: false) == 0.932)
        assert(CalendarBackgroundPolicy.headerOpacity(reduceTransparency: true) == 1)

        assert(CalendarBackgroundPolicy.windowToolbarBackground(
            isCalendarActive: true, selectedBackground: .seaBlue, temporalBackground: .off,
            systemColorScheme: .dark
        ) == .seaBlue, "Calendar chrome must match its solid canvas")
        assert(CalendarBackgroundPolicy.windowToolbarBackground(
            isCalendarActive: false, selectedBackground: .seaBlue, temporalBackground: .off,
            systemColorScheme: .dark
        ) == nil, "Timer, Tasks and Stats must retain system chrome")
        assert(CalendarBackgroundPolicy.windowToolbarBackground(
            isCalendarActive: true, selectedBackground: .system, temporalBackground: .off,
            systemColorScheme: .dark
        ) == nil)
        assert(CalendarBackgroundPolicy.windowToolbarBackground(
            isCalendarActive: true, selectedBackground: .system, temporalBackground: .seaBlueBeige,
            systemColorScheme: .dark
        ) == .seaBlue)
        assert(CalendarBackgroundPolicy.windowToolbarBackground(
            isCalendarActive: true, selectedBackground: .system, temporalBackground: .seaBlueBeige,
            systemColorScheme: .light
        ) == .beige)

        guard case let .solid(darkGreenSurface) = AppBackgroundChoice.darkGreen.calendarHeaderSurfaceStyle else {
            assertionFailure("Dark Green must resolve to an opaque solid header surface")
            return
        }
        assert(darkGreenSurface == AppBackgroundChoice.darkGreen.rgb)

        guard case let .solid(boneSurface) = AppBackgroundChoice.boneWhite.calendarHeaderSurfaceStyle else {
            assertionFailure("Bone White must resolve to an opaque solid header surface")
            return
        }
        assert(boneSurface == AppBackgroundChoice.boneWhite.rgb)
    }
}
