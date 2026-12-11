import SwiftUI

struct EditorView: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        VStack(spacing: 0) {
            toolbar
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            Divider()
            EditorCanvas(model: model)
                .background(Color(nsColor: .underPageBackgroundColor))
        }
        .frame(minWidth: 640, minHeight: 420)
        .background(toolShortcuts)
    }

    private var toolbar: some View {
        HStack(spacing: 14) {
            Picker("Tool", selection: $model.tool) {
                ForEach(Tool.allCases) { tool in
                    Label(tool.title, systemImage: tool.symbol).tag(tool)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("⌘1 Arrow · ⌘2 Text · ⌘3 Highlight · ⌘4 Blur")

            HStack(spacing: 6) {
                ForEach(MarkColor.allCases) { mark in
                    Circle()
                        .fill(mark.color)
                        .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 1))
                        .frame(width: 18, height: 18)
                        .padding(3)
                        .overlay(Circle().stroke(Color.accentColor, lineWidth: model.color == mark ? 2 : 0))
                        .contentShape(Circle())
                        .onTapGesture { model.color = mark }
                        .help(mark.rawValue.capitalized)
                }
            }
            .opacity(model.tool == .blur ? 0.35 : 1)

            Spacer()

            Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!model.canUndo)
                .help("Undo (⌘Z)")
            Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!model.canRedo)
                .help("Redo (⇧⌘Z)")

            Button("Save…") { model.save() }
                .keyboardShortcut("s", modifiers: .command)
            Button("Copy") { model.copy() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .help("Copy to clipboard (⇧⌘C)")
            Button("Done") { model.done() }
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.borderedProminent)
                .help("Copy to clipboard and close (⌘↩)")
        }
    }

    /// Invisible buttons that give the tools ⌘1–⌘4 shortcuts, and Esc.
    private var toolShortcuts: some View {
        HStack {
            // Esc drops text being typed; otherwise it does the same as Done.
            Button("") {
                if model.pendingTextOrigin != nil {
                    model.cancelPendingText()
                } else {
                    model.done()
                }
            }
            .keyboardShortcut(.cancelAction)
            ForEach(Array(Tool.allCases.enumerated()), id: \.element) { index, tool in
                Button("") { model.tool = tool }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
        }
        .opacity(0)
        .allowsHitTesting(false)
    }
}

struct EditorCanvas: View {
    @ObservedObject var model: EditorModel
    @FocusState private var textFocused: Bool

    var body: some View {
        GeometryReader { geometry in
            let fit = fitRect(in: geometry.size)
            let scale = fit.width / model.pixelSize.width

            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    context.translateBy(x: fit.minX, y: fit.minY)
                    context.scaleBy(x: scale, y: scale)
                    let imageRect = CGRect(origin: .zero, size: model.pixelSize)
                    context.draw(Image(decorative: model.image, scale: 1), in: imageRect)
                    let pixelated = Image(decorative: model.pixelated, scale: 1)
                    var visible = model.annotations
                    if let draft = model.draft { visible.append(draft) }
                    for annotation in Renderer.ordered(visible) {
                        Renderer.draw(annotation, in: context, pixelated: pixelated, imageRect: imageRect, lineWidth: model.lineWidth)
                    }
                    if let draft = model.draft, case .blur(let rect) = draft.kind {
                        context.stroke(Path(rect), with: .color(.white.opacity(0.8)),
                                       style: StrokeStyle(lineWidth: 1 / scale, dash: [4 / scale, 4 / scale]))
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            model.dragChanged(from: toImage(value.startLocation, fit: fit, scale: scale),
                                              to: toImage(value.location, fit: fit, scale: scale))
                        }
                        .onEnded { value in
                            model.dragEnded(from: toImage(value.startLocation, fit: fit, scale: scale),
                                            to: toImage(value.location, fit: fit, scale: scale))
                            if model.pendingTextOrigin != nil { textFocused = true }
                        }
                )
                .onHover { inside in
                    if inside { (model.tool == .text ? NSCursor.iBeam : NSCursor.crosshair).push() } else { NSCursor.pop() }
                }

                if let origin = model.pendingTextOrigin {
                    TextField("Type, then press Return", text: $model.pendingText)
                        .textFieldStyle(.plain)
                        .font(.system(size: model.fontSize * scale, weight: .bold))
                        .foregroundStyle(model.color.color)
                        .frame(minWidth: 160, maxWidth: max(160, fit.maxX - (fit.minX + origin.x * scale)), alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(2)
                        .background(Color.black.opacity(0.08))
                        .overlay(Rectangle().stroke(Color.accentColor.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                        .offset(x: fit.minX + origin.x * scale - 2, y: fit.minY + origin.y * scale - 2)
                        .focused($textFocused)
                        .onSubmit { model.commitPendingText() }
                        .onExitCommand { model.cancelPendingText() }
                }
            }
        }
    }

    /// The image rect inside the canvas: fitted, centered, never larger than 100%.
    private func fitRect(in container: CGSize) -> CGRect {
        let padding: CGFloat = 20
        let available = CGSize(width: max(1, container.width - padding * 2), height: max(1, container.height - padding * 2))
        let pixels = model.pixelSize
        let actualSize = 1 / model.backingScale // points per pixel at 100%
        let scale = min(available.width / pixels.width, available.height / pixels.height, actualSize)
        let size = CGSize(width: pixels.width * scale, height: pixels.height * scale)
        return CGRect(x: (container.width - size.width) / 2, y: (container.height - size.height) / 2,
                      width: size.width, height: size.height)
    }

    private func toImage(_ point: CGPoint, fit: CGRect, scale: CGFloat) -> CGPoint {
        let x = (point.x - fit.minX) / scale
        let y = (point.y - fit.minY) / scale
        return CGPoint(x: min(max(x, 0), model.pixelSize.width), y: min(max(y, 0), model.pixelSize.height))
    }
}
