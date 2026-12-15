import SwiftUI
import AppKit
import ApplicationServices

final class FloatingEditorModel: ObservableObject {
    @Published var text: String
    init(text: String) { self.text = text }
}

struct FloatingEditorView: View {
    @ObservedObject var model: FloatingEditorModel
    let onCopyAndClose: () -> Void
    let onPaste: () -> Void
    let onClose: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                BrandIcon(name: "edit", size: 14, color: Theme.accent)
                Text(L10n.t("editor.floatingTitle"))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(action: onClose) {
                    BrandIcon(name: "close", size: 12, color: .secondary)
                }
                .buttonStyle(.plain)
            }
            TextEditor(text: $model.text)
                .font(.system(size: 14))
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.fieldBackground(scheme))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.06), lineWidth: 1)
                )
            HStack(spacing: 8) {
                Button(action: onCopyAndClose) {
                    Text(L10n.t("editor.copyAndClose"))
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                        .background(Capsule().fill(Theme.chipBackground(scheme)))
                        .overlay(Capsule().strokeBorder(Color.black.opacity(0.06), lineWidth: 1))
                }
                .buttonStyle(.plain)
                Spacer()
                Button(action: onPaste) {
                    HStack(spacing: 5) {
                        BrandIcon(name: "copy", size: 12, color: .white)
                        Text(L10n.t("common.paste"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(Capsule().fill(Theme.accent))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(width: 400, height: 250)
        .background(Theme.cardBackground(scheme))
    }
}

final class FloatingEditorWindowController {
    let window: NSPanel
    let model: FloatingEditorModel

    init(text: String, onCopyAndClose: @escaping (String) -> Void, onPaste: @escaping (String) -> Void) {
        self.model = FloatingEditorModel(text: text)
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 250),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.window = panel
        let view = FloatingEditorView(
            model: model,
            onCopyAndClose: { [weak self, weak panel] in
                guard let self else { return }
                onCopyAndClose(self.model.text)
                panel?.orderOut(nil)
            },
            onPaste: { [weak self, weak panel] in
                guard let self else { return }
                onPaste(self.model.text)
                panel?.orderOut(nil)
            },
            onClose: { [weak panel] in panel?.orderOut(nil) }
        )
        let host = NSHostingView(rootView: view)
        host.wantsLayer = true
        host.layer?.cornerRadius = 16
        host.layer?.masksToBounds = true
        panel.contentView = host
    }

    func show(at origin: NSPoint? = nil) {
        if let origin {
            window.setFrameOrigin(origin)
        } else if let screen = NSScreen.main {
            let f = screen.visibleFrame
            window.setFrameOrigin(NSPoint(x: f.midX - 200, y: f.midY - 125 + 60))
        }
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }
}
