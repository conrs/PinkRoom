import CoreText
import SwiftUI
import UIKit

enum Pink: String, CaseIterable, Identifiable {
    case draki, hot, rose, bubblegum

    var id: String { rawValue }

    var hex: UInt32 {
        switch self {
        case .draki: 0xFFBAFF
        case .hot: 0xFF2E8A
        case .rose: 0xE6007E
        case .bubblegum: 0xFF8AC4
        }
    }

    var color: Color { Color(hex: hex) }

    /// Linear RGBA for SceneKit vertex colours.
    var linear: SIMD4<Float> {
        func lin(_ c: UInt32) -> Float {
            let s = Float(c & 0xFF) / 255
            return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        return SIMD4(lin(hex >> 16), lin(hex >> 8), lin(hex), 1)
    }

    init(server: String?) {
        self = server.flatMap(Pink.init(rawValue:)) ?? .draki
    }
}

enum Theme {
    static let primary = Color(hex: 0xFFBAFF)
    static let ink = Color(hex: 0x2A0A1C)
    static let hot = Color(hex: 0xFF2E8A)

    /// Names of the bundled fonts, found when they register.
    private(set) static var displayFontName: String?
    private(set) static var bodyFamily: String?

    /// Registers every bundled .ttf (Shrikhand, DM Sans). Missing fonts fall back to the system font.
    static func registerFonts() {
        let urls = (Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [])
            + (Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? [])
        for url in urls {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] ?? []
            for descriptor in descriptors {
                let name = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String ?? ""
                let family = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) as? String ?? ""
                if family == "Shrikhand" { displayFontName = name }
                if family == "DM Sans" { bodyFamily = family }
            }
        }
    }

    static func display(_ size: CGFloat) -> Font {
        if let name = displayFontName { return .custom(name, size: size) }
        return .system(size: size, weight: .black, design: .rounded)
    }

    /// DM Sans is a variable font: match by family and weight, not by instance name.
    static func body(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        guard let family = bodyFamily else { return .system(size: size, weight: weight, design: .rounded) }
        let uiWeight: UIFont.Weight = switch weight {
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy, .black: .heavy
        default: .regular
        }
        let descriptor = UIFontDescriptor(fontAttributes: [
            .family: family,
            .traits: [UIFontDescriptor.TraitKey.weight: uiWeight],
        ])
        return Font(UIFont(descriptor: descriptor, size: size))
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
