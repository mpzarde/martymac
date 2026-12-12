import AppKit
import SwiftUI

enum Tool: String, CaseIterable, Identifiable {
    case arrow, text, highlight, blur

    var id: String { rawValue }

    var title: String {
        switch self {
        case .arrow: return "Arrow"
        case .text: return "Text"
        case .highlight: return "Highlight"
        case .blur: return "Blur"
        }
    }

    var symbol: String {
        switch self {
        case .arrow: return "arrow.up.right"
        case .text: return "textformat"
        case .highlight: return "highlighter"
        case .blur: return "eye.slash"
        }
    }
}

enum MarkColor: String, CaseIterable, Identifiable {
    case red, orange, yellow, green, blue, black, white

    var id: String { rawValue }

    var title: String { rawValue.capitalized }

    /// A filled circle in this color with a faint outline (so white shows up), as a
    /// non-template image so menus and toolbars keep its color.
    func swatch(size: CGFloat) -> NSImage {
        let fill = nsColor
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
            fill.setFill()
            circle.fill()
            NSColor.black.withAlphaComponent(0.25).setStroke()
            circle.lineWidth = 1
            circle.stroke()
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = title
        return image
    }

    var nsColor: NSColor {
        switch self {
        case .red: return NSColor(srgbRed: 0.93, green: 0.20, blue: 0.20, alpha: 1)
        case .orange: return NSColor(srgbRed: 1.00, green: 0.58, blue: 0.00, alpha: 1)
        case .yellow: return NSColor(srgbRed: 1.00, green: 0.86, blue: 0.10, alpha: 1)
        case .green: return NSColor(srgbRed: 0.20, green: 0.75, blue: 0.30, alpha: 1)
        case .blue: return NSColor(srgbRed: 0.10, green: 0.48, blue: 1.00, alpha: 1)
        case .black: return NSColor(srgbRed: 0.08, green: 0.08, blue: 0.08, alpha: 1)
        case .white: return NSColor(srgbRed: 1.00, green: 1.00, blue: 1.00, alpha: 1)
        }
    }

    var color: Color { Color(nsColor: nsColor) }
}

/// Arrow thickness, relative to the default for the image's size.
enum ArrowWidth: String, CaseIterable, Identifiable {
    case thin, medium, thick

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var scale: CGFloat {
        switch self {
        case .thin: return 0.5
        case .medium: return 1
        case .thick: return 2
        }
    }

    /// A horizontal line of this thickness, for the Width menu.
    var sample: NSImage {
        let thickness: CGFloat = [ArrowWidth.thin: 1, .medium: 2.5, .thick: 5][self] ?? 2
        let image = NSImage(size: NSSize(width: 24, height: 12), flipped: false) { rect in
            let line = NSBezierPath()
            line.move(to: NSPoint(x: 2, y: rect.midY))
            line.line(to: NSPoint(x: rect.maxX - 2, y: rect.midY))
            line.lineWidth = thickness
            line.lineCapStyle = .round
            NSColor.black.setStroke()
            line.stroke()
            return true
        }
        image.isTemplate = true // tinted like other menu images
        image.accessibilityDescription = title
        return image
    }
}

/// One mark on the image. All geometry is in image pixels, origin top-left.
struct Annotation: Identifiable {
    enum Kind {
        case arrow(CGPoint, CGPoint, CGFloat) // start, end, line width
        case text(CGPoint, String, CGFloat) // origin (top-left), string, font size
        case highlight(CGRect)
        case blur(CGRect)

        var isMeaningful: Bool {
            switch self {
            case let .arrow(start, end, _): return hypot(end.x - start.x, end.y - start.y) > 6
            case let .text(_, string, _): return !string.trimmingCharacters(in: .whitespaces).isEmpty
            case .highlight(let rect), .blur(let rect): return rect.width > 3 && rect.height > 3
            }
        }

        /// Draw order: blurs underneath, then highlights, then arrows and text.
        var layer: Int {
            switch self {
            case .blur: return 0
            case .highlight: return 1
            case .arrow, .text: return 2
            }
        }
    }

    let id = UUID()
    var kind: Kind
    var color: MarkColor
}
