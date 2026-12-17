import AppKit
import SwiftUI

/// The little preview that appears in the corner after a capture. Click it to
/// annotate; otherwise it disappears after a few seconds.
@MainActor
final class CaptureThumbnailController {
    private var panel: FloatingPanel?
    private var dismissWork: DispatchWorkItem?
    private static let visibleSeconds: Double = 6

    func show(image: CGImage, onClick: @escaping () -> Void) {
        close()
        let maxSide: CGFloat = 200
        let aspect = CGFloat(image.width) / CGFloat(max(image.height, 1))
        let size = aspect >= 1
            ? NSSize(width: maxSide, height: max(60, maxSide / aspect))
            : NSSize(width: max(60, maxSide * aspect), height: maxSide)

        let panel = FloatingPanel.make(size: size)
        panel.becomesKeyOnlyIfNeeded = true
        let view = CaptureThumbnailView(
            image: image,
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

private struct CaptureThumbnailView: View {
    let image: CGImage
    let onClick: () -> Void
    let onClose: () -> Void
    let onHover: (Bool) -> Void
    @State private var hovering = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .overlay(alignment: .bottom) {
                    if hovering {
                        Text("Click to annotate")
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
}
