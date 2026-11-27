import SwiftUI

enum Theme {
    static let ink = Color(red: 20 / 255, green: 18 / 255, blue: 15 / 255)
    static let well = Color(red: 28 / 255, green: 25 / 255, blue: 21 / 255)
    static let line = Color(red: 50 / 255, green: 46 / 255, blue: 40 / 255)
    static let paper = Color(red: 232 / 255, green: 226 / 255, blue: 214 / 255)
    static let command = Color(red: 244 / 255, green: 239 / 255, blue: 230 / 255)
    static let mist = Color(red: 168 / 255, green: 160 / 255, blue: 148 / 255)
    static let wick = Color(red: 226 / 255, green: 161 / 255, blue: 74 / 255)
    static let sage = Color(red: 183 / 255, green: 199 / 255, blue: 160 / 255)
    static let dusk = Color(red: 143 / 255, green: 173 / 255, blue: 192 / 255)
    static let low = Color(red: 212 / 255, green: 122 / 255, blue: 98 / 255)
    static let hover = Color(red: 40 / 255, green: 36 / 255, blue: 30 / 255)

    static let inkNS = NSColor(srgbRed: 20 / 255, green: 18 / 255, blue: 15 / 255, alpha: 1)
    static let commandNS = NSColor(srgbRed: 244 / 255, green: 239 / 255, blue: 230 / 255, alpha: 1)
    static let wickNS = NSColor(srgbRed: 226 / 255, green: 161 / 255, blue: 74 / 255, alpha: 1)

    static let measure: CGFloat = 640

    static func prose(_ size: CGFloat) -> Font {
        .system(size: size, weight: .regular, design: .serif)
    }

    static func mono(_ size: CGFloat) -> Font {
        .system(size: size, weight: .regular, design: .monospaced)
    }

    static func chrome(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}
