import SwiftUI
import AppKit
import UniformTypeIdentifiers

final class SnippetModel: ObservableObject {
    let store: Store
    @Published var folders: [SnippetFolder] = []
    @Published var snippets: [Snippet] = []
    @Published var selectedFolderID: String?
    @Published var selectedSnippetID: String?
    @Published var editTitle: String = ""
    @Published var editBody: String = ""
    @Published var status: String?
    @Published var draggingSnippetID: String?

    let palette: [(name: String, color: Color)] = [
        ("blue", Theme.accent),
        ("orange", Color(red: 0.98, green: 0.62, blue: 0.16)),
        ("yellow", Color(red: 0.98, green: 0.78, blue: 0.14)),
        ("green", Color(red: 0.25, green: 0.72, blue: 0.42)),
        ("purple", Color(red: 0.58, green: 0.42, blue: 0.92)),
        ("pink", Color(red: 0.94, green: 0.42, blue: 0.66)),
        ("red", Color(red: 0.92, green: 0.32, blue: 0.30)),
        ("gray", Color(red: 0.55, green: 0.58, blue: 0.63))
    ]

    init(store: Store) {
        self.store = store
        reloadFolders()
        if selectedFolderID == nil { selectedFolderID = folders.first?.id }
        reloadSnippets()
    }

    func reloadFolders() {
        folders = (try? store.folders()) ?? []
    }

    func reloadSnippets() {
        snippets = (try? store.snippets(folderID: selectedFolderID)) ?? []
        if let selectedSnippetID, let s = snippets.first(where: { $0.id == selectedSnippetID }) {
            editTitle = s.title
            editBody = s.body
        } else {
            selectedSnippetID = nil
            editTitle = ""
            editBody = ""
        }
    }

    func selectFolder(_ id: String) {
        selectedFolderID = id
        selectedSnippetID = nil
        reloadSnippets()
    }

    func selectSnippet(_ s: Snippet) {
        selectedSnippetID = s.id
        editTitle = s.title
        editBody = s.body
    }

    func addFolder() {
        let name = L10n.tf("snippet.newFolder", folders.count + 1)
        if let folder = try? store.addFolder(name: name, color: "blue") {
            reloadFolders()
            selectedFolderID = folder.id
            reloadSnippets()
        }
    }

    func deleteSelectedFolder() {
        guard let id = selectedFolderID else { return }
        try? store.deleteFolder(id: id)
        selectedFolderID = nil
        selectedSnippetID = nil
        reloadFolders()
        selectedFolderID = folders.first?.id
        reloadSnippets()
    }

    func setFolderColor(_ colorName: String) {
        guard let id = selectedFolderID, let folder = folders.first(where: { $0.id == id }) else { return }
        try? store.renameFolder(id: id, name: folder.name, color: colorName)
        reloadFolders()
    }

    func addSnippet() {
        guard let folderID = selectedFolderID else {
            status = L10n.t("snippet.createFolderFirst")
            return
        }
        let title = L10n.t("snippet.newSnippet")
        if let s = try? store.addSnippet(folderID: folderID, title: title, body: "") {
            reloadSnippets()
            selectSnippet(s)
        }
    }

    func saveEditor() {
        guard let id = selectedSnippetID else { return }
        try? store.updateSnippet(id: id, title: editTitle.isEmpty ? L10n.t("snippet.untitled") : editTitle, body: editBody)
        reloadSnippets()
        if let s = snippets.first(where: { $0.id == id }) { editTitle = s.title; editBody = s.body }
    }

    func deleteSelectedSnippet() {
        guard let id = selectedSnippetID else { return }
        try? store.deleteSnippet(id: id)
        selectedSnippetID = nil
        reloadSnippets()
    }

    func exportLibrary(to directory: URL) {
        do {
            try store.writeLibrary(to: directory)
            status = L10n.t("snippet.libraryExported")
        } catch {
            status = error.localizedDescription
        }
    }

    func importLibrary(from url: URL) {
        do {
            let result = try store.importLibrary(from: url)
            status = L10n.tf("snippet.imported", result.folders, result.snippets)
            reloadFolders()
            reloadSnippets()
        } catch {
            status = error.localizedDescription
        }
    }

    func color(for folder: SnippetFolder) -> Color {
        palette.first(where: { $0.name == folder.color })?.color ?? Theme.accent
    }

    func moveSnippet(_ snippet: Snippet, up: Bool) {
        try? store.moveSnippet(id: snippet.id, folderID: snippet.folderID, up: up)
        reloadSnippets()
    }

    func reorder(draggedID: String, to target: Snippet) {
        guard draggedID != target.id, var list: [Snippet] = Optional(snippets) else { return }
        guard let from = list.firstIndex(where: { $0.id == draggedID }),
              let to = list.firstIndex(where: { $0.id == target.id }) else { return }
        let item = list.remove(at: from)
        list.insert(item, at: to)
        try? store.reorderSnippets(folderID: target.folderID, ids: list.map(\.id))
        draggingSnippetID = nil
        reloadSnippets()
    }
}

struct SnippetDropDelegate: DropDelegate {
    let target: Snippet
    let model: SnippetModel

    func dropEntered(info: DropInfo) {
        guard let dragging = model.draggingSnippetID, dragging != target.id else { return }
        model.reorder(draggedID: dragging, to: target)
    }

    func performDrop(info: DropInfo) -> Bool {
        model.draggingSnippetID = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}

/// 轻量语法高亮：显示字符串、注释、数字与常见关键字。
enum SnippetSyntax {
    static func highlight(_ text: String) -> AttributedString {
        let baseFont = NSFont.monospacedSystemFont(ofSize: 13.5, weight: .regular)
        let result = NSMutableAttributedString(string: text, attributes: [
            .font: baseFont,
            .foregroundColor: NSColor.labelColor
        ])
        let ns = text as NSString
        func apply(_ pattern: String, _ color: NSColor) {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return }
            for match in regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length)) {
                result.addAttribute(.foregroundColor, value: color, range: match.range)
            }
        }
        apply(#""(?:[^"\]|\\.)*""#, .systemGreen)
        apply(#"//[^\n]*|(?m:^#.*$)"#, .systemGray)
        apply(#"\b\d+(?:\.\d+)?\b"#, .systemOrange)
        apply(#"\b(?:func|let|var|if|else|for|while|return|struct|class|import|true|false|null|const|def|SELECT|FROM|WHERE)\b"#, .systemPink)
        if let attr = try? AttributedString(result, including: \.appKit) {
            return attr
        }
        return AttributedString(text)
    }
}

struct SnippetManagerView: View {
    @ObservedObject var model: SnippetModel
    @ObservedObject var settings: AppSettings
    @Environment(\.colorScheme) private var scheme

    @State private var showPreview = false

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 214)
            Divider().opacity(0.5)
            snippetList
                .frame(width: 260)
            Divider().opacity(0.5)
            editor
                .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 900, minHeight: 580)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L10n.t("snippet.folders"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: model.addFolder) {
                    BrandIcon(name: "folder-plus", size: 15, color: .secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.t("snippet.addFolder"))
            }
            .padding(.horizontal, 14)
            .padding(.top, 16)
            .padding(.bottom, 8)

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(model.folders) { folder in
                        let active = model.selectedFolderID == folder.id
                        Button {
                            model.selectFolder(folder.id)
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(model.color(for: folder))
                                    .frame(width: 9, height: 9)
                                Text(folder.name)
                                    .font(.system(size: 13.5, weight: active ? .semibold : .regular))
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(active ? Theme.accentSoft : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
            }

            if let folder = model.folders.first(where: { $0.id == model.selectedFolderID }) {
                HStack(spacing: 6) {
                    ForEach(model.palette, id: \.name) { entry in
                        let selected = folder.color == entry.name
                        Button {
                            model.setFolderColor(entry.name)
                        } label: {
                            Circle()
                                .fill(entry.color)
                                .frame(width: 14, height: 14)
                                .overlay(Circle().strokeBorder(selected ? Color.primary.opacity(0.75) : Color.clear, lineWidth: 1.6))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
            }

            Button(L10n.t("snippet.deleteFolder"), action: model.deleteSelectedFolder)
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.top, 8)

            Divider().padding(.horizontal, 14).padding(.vertical, 12)

            VStack(alignment: .leading, spacing: 8) {
                Toggle(L10n.t("snippet.syncToggle"), isOn: $settings.snippetSyncEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11.5))
                Text(L10n.t("snippet.icloudFolder"))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Button {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        if panel.runModal() == .OK, let url = panel.url { model.exportLibrary(to: url) }
                    } label: {
                        HStack(spacing: 4) {
                            BrandIcon(name: "download", size: 12, color: .secondary)
                            Text(L10n.t("snippet.exportShort")).font(.system(size: 11))
                        }
                    }
                    .buttonStyle(.plain)

                    Button {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        if panel.runModal() == .OK, let dir = panel.url {
                            model.importLibrary(from: dir.appendingPathComponent("clippawpaw-library.json"))
                        }
                    } label: {
                        HStack(spacing: 4) {
                            BrandIcon(name: "file-down", size: 12, color: .secondary)
                            Text(L10n.t("snippet.importShort")).font(.system(size: 11))
                        }
                    }
                    .buttonStyle(.plain)
                }
                if let status = model.status {
                    Text(status)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(scheme == .dark ? Color.white.opacity(0.03) : Color.black.opacity(0.025))
    }

    private var snippetList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L10n.t("snippet.snippets"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: model.addSnippet) {
                    BrandIcon(name: "plus", size: 14, color: .secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.t("snippet.newSnippet"))
            }
            .padding(.horizontal, 14)
            .padding(.top, 16)
            .padding(.bottom, 8)

            if model.snippets.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    BrandIcon(name: "new-snippet", size: 34, color: .secondary.opacity(0.6))
                    Text(L10n.t("snippet.noSnippets"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 3) {
                        ForEach(model.snippets) { s in
                            let active = model.selectedSnippetID == s.id
                            Button {
                                model.selectSnippet(s)
                            } label: {
                                HStack(spacing: 9) {
                                    BrandIcon(name: "text", size: 14, color: .secondary)
                                        .frame(width: 30, height: 30)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.iconTile(scheme)))
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(s.title)
                                            .font(.system(size: 13, weight: .medium))
                                            .lineLimit(1)
                                        Text(s.body.replacingOccurrences(of: "\n", with: " "))
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(active ? Theme.rowSelection(scheme) : Color.clear)
                                )
                            }
                            .buttonStyle(.plain)
                            .onDrag {
                                model.draggingSnippetID = s.id
                                return NSItemProvider(object: s.id as NSString)
                            }
                            .onDrop(of: [UTType.text], delegate: SnippetDropDelegate(target: s, model: model))
                            .contextMenu {
                                Button(L10n.t("snippet.moveUp")) { model.moveSnippet(s, up: true) }
                                Button(L10n.t("snippet.moveDown")) { model.moveSnippet(s, up: false) }
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                }
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(model.selectedSnippetID == nil ? L10n.t("snippet.newSnippet") : L10n.t("snippet.titlePlaceholder"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    showPreview.toggle()
                } label: {
                    HStack(spacing: 4) {
                        BrandIcon(name: "sparkles-filled", size: 12, color: showPreview ? Theme.accent : .secondary)
                        Text(L10n.t("snippet.preview"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(showPreview ? Theme.accent : .secondary)
                    }
                }
                .buttonStyle(.plain)
                .disabled(model.selectedSnippetID == nil)

                Button {
                    model.saveEditor()
                } label: {
                    Text(L10n.t("common.save"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(model.selectedSnippetID == nil ? Color.secondary : Color.white)
                        .padding(.horizontal, 15)
                        .frame(height: 28)
                        .background(Capsule().fill(model.selectedSnippetID == nil ? Color.primary.opacity(0.08) : Theme.accent))
                }
                .buttonStyle(.plain)
                .disabled(model.selectedSnippetID == nil)

                Button {
                    model.deleteSelectedSnippet()
                } label: {
                    BrandIcon(name: "trash", size: 14, color: .secondary)
                }
                .buttonStyle(.plain)
                .disabled(model.selectedSnippetID == nil)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)

            VStack(spacing: 10) {
                TextField(L10n.t("snippet.titlePlaceholder"), text: $model.editTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 19, weight: .bold))
                    .disabled(model.selectedSnippetID == nil)

                Divider().opacity(0.5)

                if showPreview {
                    ScrollView {
                        Text(SnippetSyntax.highlight(model.editBody))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .disabled(model.selectedSnippetID == nil)
                } else {
                    TextEditor(text: $model.editBody)
                        .font(.system(size: 13.5))
                        .scrollContentBackground(.hidden)
                        .disabled(model.selectedSnippetID == nil)
                }
            }
            .padding(18)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(scheme == .dark ? Color.white.opacity(0.05) : Color.white.opacity(0.85))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.black.opacity(scheme == .dark ? 0.25 : 0.05), lineWidth: 1)
            )
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

final class SnippetWindowController {
    let window: NSWindow
    let model: SnippetModel

    init(store: Store, settings: AppSettings) {
        self.model = SnippetModel(store: store)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 620),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        w.title = L10n.t("snippet.managerTitle")
        w.isReleasedWhenClosed = false
        w.center()
        w.minSize = NSSize(width: 820, height: 520)
        w.contentView = NSHostingView(rootView: SnippetManagerView(model: model, settings: settings))
        self.window = w
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
