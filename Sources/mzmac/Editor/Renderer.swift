import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Drawing shared by the on-screen canvas (SwiftUI) and the exported image (Core Graphics).
enum Renderer {
    static let highlightAlpha: CGFloat = 0.45

    // MARK: Geometry

    static func arrowParts(from start: CGPoint, to end: CGPoint, width: CGFloat) -> (shaft: CGPath, head: CGPath) {
        let angle = atan2(end.y - start.y, end.x - start.x)
        let length = hypot(end.x - start.x, end.y - start.y)
        let headLength = min(width * 4.5, length * 0.6)
        let spread = CGFloat.pi / 7

        let shaft = CGMutablePath()
        let shaftEnd = CGPoint(x: end.x - cos(angle) * headLength * 0.7, y: end.y - sin(angle) * headLength * 0.7)
        shaft.move(to: start)
        shaft.addLine(to: shaftEnd)

        let head = CGMutablePath()
        head.move(to: end)
        head.addLine(to: CGPoint(x: end.x - cos(angle - spread) * headLength, y: end.y - sin(angle - spread) * headLength))
        head.addLine(to: CGPoint(x: end.x - cos(angle + spread) * headLength, y: end.y - sin(angle + spread) * headLength))
        head.closeSubpath()
        return (shaft, head)
    }

    static func ordered(_ annotations: [Annotation]) -> [Annotation] {
        annotations.enumerated()
            .sorted { ($0.element.kind.layer, $0.offset) < ($1.element.kind.layer, $1.offset) }
            .map(\.element)
    }

    /// A pixelated copy of the whole image; blur regions show this through a clip.
    static func pixelated(_ image: CGImage) -> CGImage {
        let input = CIImage(cgImage: image)
        let filter = CIFilter.pixellate()
        filter.inputImage = input.clampedToExtent()
        filter.scale = Float(max(10, Double(max(image.width, image.height)) / 90))
        filter.center = .zero
        guard let output = filter.outputImage?.cropped(to: input.extent),
              let result = CIContext().createCGImage(output, from: input.extent) else { return image }
        return result
    }

    // MARK: SwiftUI canvas (context already scaled to image pixels)

    static func draw(_ annotation: Annotation, in context: GraphicsContext, pixelated: Image, imageRect: CGRect, lineWidth: CGFloat) {
        let color = annotation.color.color
        switch annotation.kind {
        case let .arrow(start, end):
            let parts = arrowParts(from: start, to: end, width: lineWidth)
            context.stroke(Path(parts.shaft), with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            context.fill(Path(parts.head), with: .color(color))
        case let .text(origin, string, size):
            context.drawLayer { layer in
                layer.addFilter(.shadow(color: .black.opacity(0.5), radius: size / 12))
                layer.draw(Text(string).font(.system(size: size, weight: .bold)).foregroundColor(color),
                           at: origin, anchor: .topLeading)
            }
        case .highlight(let rect):
            context.drawLayer { layer in
                layer.blendMode = .multiply
                layer.fill(Path(rect), with: .color(color.opacity(highlightAlpha)))
            }
        case .blur(let rect):
            context.drawLayer { layer in
                layer.clip(to: Path(rect))
                layer.draw(pixelated, in: imageRect)
            }
        }
    }

    // MARK: Export

    static func render(base: CGImage, pixelated: CGImage, annotations: [Annotation], lineWidth: CGFloat) -> CGImage? {
        let width = base.width, height = base.height
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let size = CGSize(width: width, height: height)
        context.draw(base, in: CGRect(origin: .zero, size: size))

        // Flip so annotation geometry (top-left origin) can be used as-is.
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        for annotation in ordered(annotations) {
            draw(annotation, in: context, pixelated: pixelated, size: size, lineWidth: lineWidth)
        }
        return context.makeImage()
    }

    private static func draw(_ annotation: Annotation, in context: CGContext, pixelated: CGImage, size: CGSize, lineWidth: CGFloat) {
        let nsColor = annotation.color.nsColor
        context.saveGState()
        defer { context.restoreGState() }
        switch annotation.kind {
        case let .arrow(start, end):
            let parts = arrowParts(from: start, to: end, width: lineWidth)
            context.setStrokeColor(nsColor.cgColor)
            context.setLineWidth(lineWidth)
            context.setLineCap(.round)
            context.addPath(parts.shaft)
            context.strokePath()
            context.setFillColor(nsColor.cgColor)
            context.addPath(parts.head)
            context.fillPath()
        case let .text(origin, string, fontSize):
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.5)
            shadow.shadowBlurRadius = fontSize / 12
            shadow.shadowOffset = .zero
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: fontSize),
                .foregroundColor: nsColor,
                .shadow: shadow,
            ]
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            NSAttributedString(string: string, attributes: attributes).draw(at: origin)
            NSGraphicsContext.restoreGraphicsState()
        case .highlight(let rect):
            context.setBlendMode(.multiply)
            context.setFillColor(nsColor.withAlphaComponent(highlightAlpha).cgColor)
            context.fill(rect)
        case .blur(let rect):
            context.clip(to: rect)
            // Undo the flip locally so the image isn't drawn upside down.
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
            context.draw(pixelated, in: CGRect(origin: .zero, size: size))
        }
    }
}
