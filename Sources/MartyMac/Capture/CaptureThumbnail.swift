import AppKit
import SwiftUI

/// The little preview that appears in the corner after a capture. Click it to
/// annotate (or, for a GIF recording, to see it in the history); otherwise it
/// disappears after a few seconds.
@MainActor
final class CaptureThumbnailController {
    private var panel: FloatingPanel?
    private var dismissWork: DispatchWorkItem?
    private static let visibleSeconds: Double = 6

    func show(image: CGImage, onClick: @escaping () -> Void) {
        show(.still(image), size: CGSize(width: image.width, height: image.height),
             hint: "Click to annotate", onClick: onClick)
    }

    func show(animated url: URL, size: CGSize, onClick: @escaping () -> Void) {
        show(.animated(url), size: size, hint: "Click to show in history", onClick: onClick)
    }

    private func show(_ content: ThumbnailContent, size imageSize: CGSize, hint: String,
                      onClick: @escaping () -> Void) {
        close()
        let maxSide: CGFloat = 200
        let aspect = imageSize.width / max(imageSize.height, 1)
        let size = aspect >= 1
            ? NSSize(width: maxSide, height: max(60, maxSide / aspect))
            : NSSize(width: max(60, maxSide * aspect), height: maxSide)

        let panel = FloatingPanel.make(size: size)
        panel.becomesKeyOnlyIfNeeded = true
        let view = CaptureThumbnailView(
            content: content,
            hint: hint,
            onClick: { [weak self] in
                self?.close()
                onClick()
            },
            onClose: { [weak self] in self?.close() },
            onHover: { [weak self] hovering in
                if hovering { self?.dismissWork?.cancel() } else { self?.scheduleDismiss() }
            }
        )
        panel.contentView = FirstMouseHostingView(rootView: view)

        if let screen = NSScreen.current {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: frame.maxX - size.width - 20, y: frame.minY + 20))
        }
        panel.orderFrontRegardless()
        self.panel = panel
        scheduleDismiss()
    }

    func close() {
        dismissWork?.cancel()
        dismissWork = nil
        panel?.orderOut(nil)
        panel = nil
    }

    private func scheduleDismiss() {
        dismissWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.close() }
        }
        dismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.visibleSeconds, execute: work)
    }
}

private enum ThumbnailContent {
    case still(CGImage)
    case animated(URL)
}

private struct CaptureThumbnailView: View {
    let content: ThumbnailContent
    let hint: String
    let onClick: () -> Void
    let onClose: () -> Void
    let onHover: (Bool) -> Void
    @State private var hovering = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            picture
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .overlay(alignment: .bottom) {
                    if hovering {
                        Text(hint)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(6)
                    }
                }
            if hovering {
                Button(action: onClose) {
                    Label("Close", systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.6))
                }
                .buttonStyle(.plain)
                .padding(6)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.8), lineWidth: 2))
        .contentShape(Rectangle())
        .onTapGesture(perform: onClick)
        .onHover { inside in
            hovering = inside
            onHover(inside)
        }
    }

    @ViewBuilder
    private var picture: some View {
        switch content {
        case .still(let image):
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFill()
        case .animated(let url):
            // The panel has the GIF's proportions, so fitting it fills it.
            AnimatedImage(url: url)
        }
    }
}
