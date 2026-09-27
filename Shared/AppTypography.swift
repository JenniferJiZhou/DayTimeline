import SwiftUI
import CoreText

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum AppTypography {
    private static let pointSizeIncrease: CGFloat = 2
    private static let ordinaryTextPointSizeIncrease: CGFloat = 1
    static let chineseFallbackFontName = "LongCang-Regular"
    private static let bundledFontRegistration: Void = {
        ["LongCang-Regular", "Neucha"].forEach { resourceName in
            guard let fontURL = Bundle.main.url(
                forResource: resourceName,
                withExtension: "ttf"
            ) else { return }
            CTFontManagerRegisterFontsForURL(fontURL as CFURL, .process, nil)
        }
    }()

    struct FontPlan: Equatable {
        var primaryName: String
        var fallbackNames: [String]
    }

    enum Role: Equatable {
        case text
        case number
        case dateHeader
    }

    static func fontName(for role: Role) -> String {
        switch role {
        case .text:
            return "Neucha"
        case .number:
            return "Herculanum"
        case .dateHeader:
            return "Chalkduster"
        }
    }

    static func fontPlan(for role: Role) -> FontPlan {
        FontPlan(
            primaryName: fontName(for: role),
            fallbackNames: [chineseFallbackFontName]
        )
    }

    static func role(for preferredRole: Role, containsDigits: Bool) -> Role {
        if preferredRole == .dateHeader {
            return .dateHeader
        }
        return containsDigits ? .number : preferredRole
    }

    static func text(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        font(role: .text, style: style, weight: weight)
    }

    static func number(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        font(role: .number, style: style, weight: weight)
    }

    static func dateHeader(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        font(role: .dateHeader, style: style, weight: weight)
    }

    static func text(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        platformFont(
            role: .text,
            size: adjustedPointSize(size, for: .text)
        )
        .weight(weight)
    }

    static func number(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        platformFont(
            role: .number,
            size: adjustedPointSize(size, for: .number)
        )
        .weight(weight)
    }

    static func dateHeader(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        platformFont(
            role: .dateHeader,
            size: adjustedPointSize(size, for: .dateHeader)
        )
        .weight(weight)
    }

    static func adjustedPointSize(_ baseSize: CGFloat) -> CGFloat {
        baseSize + pointSizeIncrease
    }

    static func adjustedPointSize(_ baseSize: CGFloat, for role: Role) -> CGFloat {
        adjustedPointSize(baseSize) + (role == .text ? ordinaryTextPointSizeIncrease : 0)
    }

    private static func font(
        role: Role,
        style: Font.TextStyle,
        weight: Font.Weight
    ) -> Font {
        platformFont(
            role: role,
            size: adjustedPointSize(basePointSize(for: style), for: role),
            relativeTo: style
        )
        .weight(weight)
    }

    private static func platformFont(
        role: Role,
        size: CGFloat,
        relativeTo style: Font.TextStyle? = nil
    ) -> Font {
        _ = bundledFontRegistration
        let plan = fontPlan(for: role)

#if canImport(UIKit)
        let fallbackDescriptors = plan.fallbackNames.map {
            UIFontDescriptor(name: $0, size: size)
        }
        let descriptor = UIFontDescriptor(fontAttributes: [
            .name: plan.primaryName,
            .cascadeList: fallbackDescriptors,
        ])
        let baseFont = UIFont(descriptor: descriptor, size: size)
        if let style {
            return Font(
                UIFontMetrics(forTextStyle: uiTextStyle(for: style))
                    .scaledFont(for: baseFont)
            )
        }
        return Font(baseFont)
#elseif canImport(AppKit)
        let fallbackDescriptors = plan.fallbackNames.map {
            NSFontDescriptor(name: $0, size: size)
        }
        let descriptor = NSFontDescriptor(fontAttributes: [
            .name: plan.primaryName,
            .cascadeList: fallbackDescriptors,
        ])
        if let baseFont = NSFont(descriptor: descriptor, size: size) {
            return Font(baseFont)
        }
        return .custom(plan.primaryName, size: size)
#else
        return .custom(plan.primaryName, size: size, relativeTo: style ?? .body)
#endif
    }

#if canImport(UIKit)
    private static func uiTextStyle(for style: Font.TextStyle) -> UIFont.TextStyle {
        switch style {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .body: .body
        case .callout: .callout
        case .subheadline: .subheadline
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        @unknown default: .body
        }
    }
#endif

    private static func basePointSize(for style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline, .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        @unknown default: 17
        }
    }
}
