import SwiftUI

struct EditorView: View {
    let model: EditorModel

    /// Wide enough for the whole toolbar, so Cancel and Done never overflow.
    static let minWidth: CGFloat = 800

    var body: some View {
        EditorCanvas(model: model)
            .background(Color(nsColor: .underPageBackgroundColor))
            .frame(minWidth: Self.minWidth, minHeight: 420)
            .background(EditorShortcuts(model: model))
            // Items are listed one by one: a ForEach in a customizable toolbar can pair
            // items with the wrong toolbar slots when it refreshes.
            .toolbar(id: "editor") {
                // All annotation tools in one item so they always stay together
                // (SwiftUI moves grouped controls to the trailing side on its own).
                ToolbarItem(id: "tools", placement: .navigation) { ToolPicker(model: model) }
                ToolbarItem(id: "color", placement: .navigation) { ColorMenu(model: model) }
                ToolbarItem(id: "undo", placement: .primaryAction) { UndoButton(model: model) }
                ToolbarItem(id: "redo", placement: .primaryAction) { RedoButton(model: model) }
                ToolbarItem(id: "save", placement: .primaryAction) {
                    Button { model.save() } label: { Label("Save…", systemImage: "square.and.arrow.down") }
                        .help("Save as PNG (⌘S)")
                }
                ToolbarItem(id: "copy", placement: .primaryAction) {
                    Button { model.copy() } label: { Label("Copy", systemImage: "doc.on.doc") }
                        .help("Copy to clipboard and keep editing (⇧⌘C)")
                }
                ToolbarItem(id: "cancel", placement: .primaryAction) {
                    // Labels (shown as text only) give the toolbar items names for the
                    // overflow menu and "Icon and Text" mode.
                    Button { model.cancel() } label: { Label("Cancel", systemImage: "xmark").labelStyle(.titleOnly) }
                        .help("Close without copying (Esc)")
                }
                ToolbarItem(id: "done", placement: .primaryAction) {
                    Button { model.done() } label: { Label("Done", systemImage: "checkmark").labelStyle(.titleOnly) }
                        .modifier(ProminentButtonStyle())
                        .help("Copy to clipboard and close (Return)")
                }
            }
    }
}

// Each toolbar control is its own view reading only what it shows, so a change
// elsewhere (a new stroke, say) doesn't re-render it. EditorView itself reads no
// model state, so the toolbar isn't rebuilt while you draw.

/// Arrow ▾ · Text · Highlight · Blur: icon buttons, the selected tool filled with
/// the accent color. The ▾ beside Arrow sets the width of new arrows (and picks
/// the Arrow tool).
private struct ToolPicker: View {
    let model: EditorModel

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(Tool.allCases.enumerated()), id: \.element) { index, tool in
                ToolButton(model: model, tool: tool, number: index + 1)
                if tool == .arrow { ArrowWidthMenu(model: model) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tools")
    }
}

private struct ToolButton: View {
    let model: EditorModel
    let tool: Tool
    let number: Int

    var body: some View {
        let selected = model.tool == tool
        Button { model.tool = tool } label: {
            Image(systemName: tool.symbol)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 30, height: 26)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.accentColor : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(tool.title) (⌘\(number))")
        .accessibilityLabel(tool.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ArrowWidthMenu: View {
    let model: EditorModel

    var body: some View {
        Menu {
            ForEach(ArrowWidth.allCases) { width in
                Toggle(isOn: Binding(get: { model.arrowWidth == width },
                                     set: { if $0 { model.arrowWidth = width; model.tool = .arrow } })) {
                    Label { Text(width.title) } icon: { Image(nsImage: width.sample) }
                }
            }
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .semibold))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: 14)
        .help("Arrow width: \(model.arrowWidth.title)")
        .accessibilityLabel("Arrow Width")
        .accessibilityValue(model.arrowWidth.title)
    }
}

private struct UndoButton: View {
    let model: EditorModel

    var body: some View {
        Button { model.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
            .disabled(!model.canUndo)
            .help("Undo (⌘Z)")
    }
}

private struct RedoButton: View {
    let model: EditorModel

    var body: some View {
        Button { model.redo() } label: { Label("Redo", systemImage: "arrow.uturn.forward") }
            .disabled(!model.canRedo)
            .help("Redo (⇧⌘Z)")
    }
}

/// Keyboard shortcuts live in invisible buttons rather than on the toolbar items,
/// so they keep working when the toolbar is customized or items overflow.
private struct EditorShortcuts: View {
    let model: EditorModel

    var body: some View {
        HStack {
            // Esc cancels: drops text being typed, otherwise closes without copying.
            Button("") { model.cancel() }
                .keyboardShortcut(.cancelAction)
            // Return is Done, except while typing text, where it finishes the text.
            Button("") { model.done() }
                .keyboardShortcut(.defaultAction)
                .disabled(model.pendingTextOrigin != nil)
            Button("") { model.done() }
                .keyboardShortcut(.return, modifiers: .command)
            ForEach(Array(Tool.allCases.enumerated()), id: \.element) { index, tool in
                Button("") { model.tool = tool }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
            Button("") { model.undo() }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!model.canUndo)
            Button("") { model.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!model.canRedo)
            Button("") { model.save() }
                .keyboardShortcut("s", modifiers: .command)
            Button("") { model.copy() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The main action's look: toolbars on macOS 26+ ignore .borderedProminent and
/// need the glass variant to show the button in the accent color.
private struct ProminentButtonStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.borderedProminent)
        }
    }
}

/// The mark color as one pop-up menu (as in Preview's markup), showing the current
/// color. Disabled for Blur, which has no color.
private struct ColorMenu: View {
    let model: EditorModel

    var body: some View {
        Menu {
            ForEach(MarkColor.allCases) { mark in
                Toggle(isOn: Binding(get: { model.color == mark }, set: { if $0 { model.color = mark } })) {
                    Label { Text(mark.title) } icon: { Image(nsImage: mark.swatch(size: 12)) }
                }
            }
        } label: {
            Label { Text("Color") } icon: { Image(nsImage: model.color.swatch(size: 16)) }
        }
        .disabled(model.tool == .blur)
        .help("Color: \(model.color.title)")
        .accessibilityValue(model.color.title)
    }
}

struct EditorCanvas: View {
    @Bindable var model: EditorModel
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
                        Renderer.draw(annotation, in: context, pixelated: pixelated, imageRect: imageRect)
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
