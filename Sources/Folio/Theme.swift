import AppKit
import SwiftUI

enum Theme {
    // A small dusk palette, the sort a 16-bit window would have had.
    static let ink = Color(red: 22 / 255, green: 16 / 255, blue: 12 / 255)
    static let well = Color(red: 36 / 255, green: 24 / 255, blue: 16 / 255)
    static let line = Color(red: 92 / 255, green: 64 / 255, blue: 40 / 255)
    static let paper = Color(red: 240 / 255, green: 224 / 255, blue: 192 / 255)
    static let command = Color(red: 255 / 255, green: 244 / 255, blue: 214 / 255)
    static let mist = Color(red: 168 / 255, green: 144 / 255, blue: 112 / 255)
    static let wick = Color(red: 232 / 255, green: 160 / 255, blue: 48 / 255)
    static let sage = Color(red: 136 / 255, green: 192 / 255, blue: 112 / 255)
    static let dusk = Color(red: 104 / 255, green: 152 / 255, blue: 192 / 255)
    static let low = Color(red: 208 / 255, green: 88 / 255, blue: 72 / 255)
    static let hover = Color(red: 52 / 255, green: 32 / 255, blue: 20 / 255)

    static let inkNS = NSColor(srgbRed: 22 / 255, green: 16 / 255, blue: 12 / 255, alpha: 1)
    static let commandNS = NSColor(srgbRed: 255 / 255, green: 244 / 255, blue: 214 / 255, alpha: 1)
    static let wickNS = NSColor(srgbRed: 232 / 255, green: 160 / 255, blue: 48 / 255, alpha: 1)

    static let measure: CGFloat = 640

    static func prose(_ size: CGFloat) -> Font {
        .system(size: size, weight: .regular, design: .serif)
    }

    static func mono(_ size: CGFloat) -> Font {
        .system(size: size, weight: .regular, design: .monospaced)
    }

    static func chrome(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

struct PixelFrame<Content: View>: View {
    var tint: Color = Theme.wick
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(4)
            .background(Theme.ink)
            .overlay(Rectangle().strokeBorder(Theme.paper.opacity(0.9), lineWidth: 2))
            .padding(2)
            .background(tint)
    }
}

enum Pixelate {
    static func image(_ source: NSImage, across pixels: Int) -> NSImage? {
        guard pixels > 0 else { return nil }
        let size = source.size
        guard size.width > 1, size.height > 1 else { return nil }
        let width = pixels
        let height = max(1, Int((size.height / size.width * CGFloat(pixels)).rounded()))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        rep.size = NSSize(width: width, height: height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        source.draw(
            in: NSRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)),
            from: .zero,
            operation: .copy,
            fraction: 1
        )
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }

    static func image(from data: Data, across pixels: Int) -> NSImage? {
        guard let source = NSImage(data: data) else { return nil }
        return image(source, across: pixels)
    }
}
