import SwiftUI
import AppKit

final class PanelModel: ObservableObject {
    let store: Store
    let settings: AppSettings

    @Published var items: [ClipItem] = []
    @Published var query: String = "" {
        didSet { if query != oldValue { scheduleReload() } }
    }
    @Published var kindFilter: ClipKind? = nil {
        didSet { if kindFilter != oldValue { reload() } }
    }
    @Published var selectedID: String? {
        didSet { if selectedID != oldValue { loadSelectedFullText() } }
    }
    @Published var selectedFullText: String = ""
    @Published var banner: String?
    @Published var focusToken: Int = 0
    @Published var multiSelection: Set<String> = []

    // 片段文件夹模式
    @Published var snippetFolders: [SnippetFolder] = []
    @Published var activeFolderID: String? {
        didSet { if activeFolderID != oldValue { reload() } }
    }
    @Published var snippets: [Snippet] = []
    @Published var selectedSnippetID: String?
    @Published var finderFolders: [(path: String, name: String)] = []
    @Published var activeFinderPath: String? {
        didSet { if activeFinderPath != oldValue { reload() } }
    }

    private var reloadWorkItem: DispatchWorkItem?
    private var queryGeneration = 0

    init(store: Store, settings: AppSettings) {
        self.store = store
        self.settings = settings
        reloadFolders()
        reloadFinderFolders()
        reload()
    }

    func reloadFolders() {
        snippetFolders = (try? store.folders()) ?? []
    }

    func reloadFinderFolders() {
        let paths = (UserDefaults.standard.array(forKey: "finderFolderPaths") as? [String]) ?? []
        finderFolders = paths.map { path in
            (path: path, name: URL(fileURLWithPath: path).lastPathComponent)
        }
    }

    /// 搜索输入防抖：停止输入 80ms 后再查询。
    private func scheduleReload() {
        reloadWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reloadAsync() }
        reloadWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    func reload() {
        if let finderPath = activeFinderPath {
            queryGeneration += 1
            let dir = URL(fileURLWithPath: finderPath)
            let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
            let files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? [])
                .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
                .sorted { a, b in
                    let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    return da > db
                }
                .prefix(30)
            items = files.map { url in
                let mod = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
                return ClipItem(
                    id: "finder:" + url.path, rowid: 0, kind: .file,
                    contentHash: "", title: url.lastPathComponent, customTitle: nil,
                    url: nil, urlDescription: nil, faviconPath: nil,
                    imagePath: nil, thumbnailPath: nil, imageWidth: nil, imageHeight: nil, imageByteCount: nil,
                    sourceAppName: dir.lastPathComponent, sourceBundleID: "co.yujie.app.clip-paw-paw.finder",
                    charCount: 0, createdAt: mod, lastUsedAt: mod, updatedAt: mod,
                    pinOrder: nil, generation: 0, deletedAt: nil,
                    contentPreview: url.path, ocrText: nil, filePaths: [url.path],
                    contentText: url.path, originalText: nil, isConcealed: false
                )
            }
            selectedID = items.first?.id
            multiSelection.removeAll()
            return
        }
        if activeFolderID != nil {
            let folderID = activeFolderID
            queryGeneration += 1
            let result = (try? store.snippets(folderID: folderID)) ?? []
            snippets = result
            if let selectedSnippetID, !result.contains(where: { $0.id == selectedSnippetID }) {
                self.selectedSnippetID = result.first?.id
            } else if selectedSnippetID == nil {
                selectedSnippetID = result.first?.id
            }
            return
        }
        reloadAsync()
    }

    /// 真正在后台执行的历史查询（供 reload 调用，避免主线程同步查库）。
    func reloadAsync() {
        guard activeFolderID == nil else { reload(); return }
        let kind = kindFilter
        let q = query
        queryGeneration += 1
        let gen = queryGeneration
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = (try? self.store.items(kind: kind, query: q, limit: 300)) ?? []
            DispatchQueue.main.async {
                guard gen == self.queryGeneration, self.activeFolderID == nil else { return }
                self.items = result
                if let selectedID = self.selectedID, !result.contains(where: { $0.id == selectedID }) {
                    self.selectedID = result.first?.id
                } else if self.selectedID == nil {
                    self.selectedID = result.first?.id
                }
                self.multiSelection = self.multiSelection.filter { id in result.contains(where: { $0.id == id }) }
                self.loadSelectedFullText()
            }
        }
    }

    private func loadSelectedFullText() {
        guard let selectedID else {
            selectedFullText = ""
            return
        }
        selectedFullText = (try? store.fullText(id: selectedID)) ?? ""
    }

    func fullItem(_ item: ClipItem) -> ClipItem {
        (try? store.item(id: item.id)) ?? item
    }

    func togglePin(_ item: ClipItem) {
        do {
            _ = try store.setPinned(id: item.id, pinned: !item.isPinned, limit: 20)
            banner = nil
        } catch {
            banner = error.localizedDescription
        }
        reload()
    }

    func delete(_ item: ClipItem) {
        try? store.softDelete(id: item.id)
        reload()
    }

    func clearHistory() {
        do {
            try store.clearHistory()
        } catch {
            banner = error.localizedDescription
        }
        reload()
    }

    func moveSelection(_ delta: Int) {
        if activeFolderID != nil {
            guard !snippets.isEmpty else { return }
            guard let current = selectedSnippetID, let idx = snippets.firstIndex(where: { $0.id == current }) else {
                selectedSnippetID = snippets.first?.id; return
            }
            selectedSnippetID = snippets[min(max(0, idx + delta), snippets.count - 1)].id
            return
        }
        guard !items.isEmpty else { return }
        guard let current = selectedID, let idx = items.firstIndex(where: { $0.id == current }) else {
            selectedID = items.first?.id
            return
        }
        selectedID = items[min(max(0, idx + delta), items.count - 1)].id
    }

    func selectedItem() -> ClipItem? {
        guard activeFolderID == nil else { return nil }
        guard let selectedID else { return items.first }
        return items.first(where: { $0.id == selectedID })
    }

    func selectedSnippet() -> Snippet? {
        guard activeFolderID != nil else { return nil }
        guard let selectedSnippetID else { return snippets.first }
        return snippets.first(where: { $0.id == selectedSnippetID })
    }

    func handleSelect(_ item: ClipItem) {
        if NSEvent.modifierFlags.contains(.command) {
            if multiSelection.contains(item.id) { multiSelection.remove(item.id) }
            else { multiSelection.insert(item.id) }
        } else {
            multiSelection.removeAll()
            selectedID = item.id
        }
    }

    func selectedMultiItems() -> [ClipItem] {
        items.filter { multiSelection.contains($0.id) }
    }
}

struct PanelView: View {
    @ObservedObject var model: PanelModel
    @ObservedObject var settings: AppSettings
    let onPaste: (ClipItem) -> Void
    let onPasteSnippet: (Snippet) -> Void
    let onPasteMultiple: ([ClipItem]) -> Void
    let onEditImage: (ClipItem) -> Void
    let onClose: () -> Void

    @FocusState private var searchFocused: Bool
    @Environment(\.colorScheme) private var scheme

    private var windowWidth: CGFloat { 700 }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            listCard
                .frame(width: 372, height: 560)

            if model.activeFolderID != nil {
                if let snippet = model.selectedSnippet() {
                    SnippetDetailCard(snippet: snippet, onPaste: { onPasteSnippet(snippet) })
                        .frame(width: 318, height: 560)
                }
            } else if let item = model.selectedItem() {
                DetailCard(
                    item: item,
                    fullText: model.selectedFullText,
                    onPaste: { onPaste(item) },
                    onCopy: { copyToPasteboard(item) },
                    onTogglePin: { model.togglePin(item) },
                    onDelete: { model.delete(item) },
                    onEditImage: { onEditImage(item) }
                )
                .frame(width: 318, height: 560)
            }
        }
        .frame(width: windowWidth, height: 560, alignment: .topLeading)
        .onExitCommand { onClose() }
        .onKeyPress(.downArrow) { model.moveSelection(1); return .handled }
        .onKeyPress(.upArrow) { model.moveSelection(-1); return .handled }
        .onKeyPress(.return) {
            if model.activeFolderID != nil {
                if let s = model.selectedSnippet() { onPasteSnippet(s) }
            } else if let item = model.selectedItem() {
                onPaste(item)
            }
            return .handled
        }
        .onKeyPress(.escape) { onClose(); return .handled }
        .onKeyPress(characters: CharacterSet(charactersIn: "pP")) { press in
            guard press.modifiers.contains(.command) else { return .ignored }
            if model.activeFolderID == nil, let item = model.selectedItem() { model.togglePin(item) }
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "oO")) { press in
            guard press.modifiers.contains(.command),
                  let item = model.selectedItem(), item.kind == .url,
                  let raw = item.url, let url = URL(string: raw) else { return .ignored }
            NSWorkspace.shared.open(url)
            onClose()
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "eE")) { press in
            guard press.modifiers.contains(.command),
                  let item = model.selectedItem(), item.kind == .image else { return .ignored }
            onEditImage(item)
            return .handled
        }
    }

    // MARK: - 左侧列表卡片

    private var listCard: some View {
        VStack(spacing: 0) {
            chipsRow
                .padding(.horizontal, 14)
                .padding(.top, 14)

            searchField
                .padding(.horizontal, 14)
                .padding(.top, 10)

            if model.activeFolderID != nil {
                if model.snippets.isEmpty { emptySnippetState } else { snippetList }
            } else if model.items.isEmpty {
                emptyState
            } else {
                list
            }

            if let banner = model.banner {
                Text(banner)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 4)
            }

            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(GlassCard())
    }

    private var chipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                kindChip(title: L10n.t("common.all"), color: Theme.accent, kind: nil)
                ForEach(ClipKind.allCases) { kind in
                    kindChip(title: kind.label, color: kind.dotColor, kind: kind)
                }
                if !model.snippetFolders.isEmpty {
                    Rectangle()
                        .fill(Color.primary.opacity(0.12))
                        .frame(width: 1, height: 20)
                        .padding(.horizontal, 2)
                    ForEach(model.snippetFolders) { folder in
                        folderChip(folder)
                    }
                }
                if !model.finderFolders.isEmpty {
                    if model.snippetFolders.isEmpty {
                        Rectangle()
                            .fill(Color.primary.opacity(0.12))
                            .frame(width: 1, height: 20)
                            .padding(.horizontal, 2)
                    }
                    ForEach(model.finderFolders, id: \.path) { folder in
                        finderChip(folder)
                    }
                }
            }
        }
    }

    private func finderChip(_ folder: (path: String, name: String)) -> some View {
        let active = model.activeFinderPath == folder.path
        return Button {
            model.activeFolderID = nil
            model.kindFilter = nil
            model.activeFinderPath = folder.path
        } label: {
            HStack(spacing: 6) {
                BrandIcon(name: "folder", size: 13, color: active ? .white : .secondary)
                Text(folder.name)
                    .font(.system(size: 13.5, weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? Color.white : Color.primary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Capsule(style: .continuous).fill(active ? Theme.accent : Theme.chipBackground(scheme)))
            .overlay(Capsule(style: .continuous).strokeBorder(Color.black.opacity(active ? 0 : 0.04), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.06), radius: 3, x: 0, y: 1)
        }
        .buttonStyle(.plain)
    }

    private func kindChip(title: String, color: Color, kind: ClipKind?) -> some View {
        let active = model.activeFolderID == nil && model.kindFilter == kind
        return Button {
            model.activeFolderID = nil
            model.activeFinderPath = nil
            model.kindFilter = (kind == nil) ? nil : ((model.kindFilter == kind) ? nil : kind)
        } label: {
            HStack(spacing: 7) {
                Circle()
                    .fill(active ? Color.white : color)
                    .frame(width: 8, height: 8)
                Text(title)
                    .font(.system(size: 13.5, weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? Color.white : Color.primary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(
                Capsule(style: .continuous)
                    .fill(active ? Theme.accent : Theme.chipBackground(scheme))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color.black.opacity(active ? 0 : 0.04), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.06), radius: 3, x: 0, y: 1)
        }
        .buttonStyle(.plain)
    }

    private func folderChip(_ folder: SnippetFolder) -> some View {
        let active = model.activeFolderID == folder.id
        let color = snippetColor(folder.color)
        return Button {
            model.activeFinderPath = nil
            model.activeFolderID = folder.id
            model.selectedSnippetID = nil
        } label: {
            HStack(spacing: 6) {
                BrandIcon(name: "folder-filled", size: 13, color: active ? .white : color)
                Text(folder.name)
                    .font(.system(size: 13.5, weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? Color.white : Color.primary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(
                Capsule(style: .continuous)
                    .fill(active ? Theme.accent : Theme.chipBackground(scheme))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color.black.opacity(active ? 0 : 0.04), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.06), radius: 3, x: 0, y: 1)
        }
        .buttonStyle(.plain)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            BrandIcon(name: "search", size: 15, color: .secondary)
            TextField(L10n.t("panel.searchPlaceholder"), text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($searchFocused)
            if !model.query.isEmpty {
                Button {
                    model.query = ""
                } label: {
                    BrandIcon(name: "x", size: 13, color: .secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Theme.fieldBackground(scheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.black.opacity(0.05), lineWidth: 1)
        )
        .onAppear {
            searchFocused = true
            model.reloadFolders()
            model.reloadFinderFolders()
            model.reloadAsync()
        }
        .onChange(of: model.focusToken) { _, _ in
            searchFocused = true
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "tray")
                .font(.system(size: 44))
                .foregroundStyle(.secondary.opacity(0.6))
            Text(L10n.t(model.query.isEmpty ? "panel.emptyTitle" : "panel.noResults"))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
            if !model.query.isEmpty {
                Text(L10n.t("panel.recentOnly"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptySnippetState: some View {
        VStack(spacing: 10) {
            Spacer()
            BrandIcon(name: "new-snippet", size: 56, color: .secondary.opacity(0.6))
            Text(L10n.t("snippet.noSnippets"))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
            Text(L10n.t("snippet.openManagerHint"))
                .font(.caption)
                .foregroundStyle(.tertiary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(model.items) { item in
                        PanelRow(
                            item: item,
                            selected: model.selectedID == item.id,
                            multiSelected: model.multiSelection.contains(item.id),
                            onSelect: { model.handleSelect(item) },
                            onPaste: { onPaste(item) },
                            onTogglePin: { model.togglePin(item) },
                            onDelete: { model.delete(item) }
                        )
                        .id(item.id)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 8)
                .padding(.bottom, 6)
            }
            .onChange(of: model.selectedID) { _, newValue in
                if let newValue {
                    withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(newValue, anchor: .center) }
                }
            }
        }
    }

    private var snippetList: some View {
        ScrollView {
            LazyVStack(spacing: 3) {
                ForEach(model.snippets) { s in
                    SnippetRow(
                        snippet: s,
                        selected: model.selectedSnippetID == s.id,
                        onSelect: { model.selectedSnippetID = s.id },
                        onPaste: { onPasteSnippet(s) }
                    )
                    .id(s.id)
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 8)
            .padding(.bottom, 6)
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if model.activeFolderID != nil {
                Text(L10n.tf("panel.snippetCount", model.snippets.count))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                Text(L10n.tf("panel.itemCount", model.items.count))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.activeFolderID == nil && model.multiSelection.count > 1 {
                Button {
                    let chosen = model.selectedMultiItems()
                    onClose()
                    onPasteMultiple(chosen)
                } label: {
                    Text(L10n.tf("panel.pasteMultiple", model.multiSelection.count))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background(Capsule().fill(Theme.accent))
                }
                .buttonStyle(.plain)
            }
            if model.activeFolderID == nil && model.activeFinderPath == nil {
                Button {
                    model.clearHistory()
                } label: {
                    HStack(spacing: 4) {
                        BrandIcon(name: "trash", size: 11, color: .secondary)
                        Text(L10n.t("panel.clearHistory"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
            Text(L10n.t("panel.footerHint"))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .frame(height: 32)
    }

    private func copyToPasteboard(_ item: ClipItem) {
        let full = model.fullItem(item)
        let pb = NSPasteboard.general
        pb.clearContents()
        switch full.kind {
        case .text, .url, .color:
            pb.setString(full.kind == .color ? full.title : full.contentText, forType: .string)
        case .image:
            if let path = full.imagePath, let image = ImageCache.image(path: path) { pb.writeObjects([image]) }
        case .file:
            if let paths = full.filePaths { pb.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL }) }
        }
    }
}

// MARK: - 列表行

struct PanelRow: View {
    let item: ClipItem
    let selected: Bool
    let multiSelected: Bool
    let onSelect: () -> Void
    let onPaste: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 11) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayTitle)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let preview = previewText, !preview.isEmpty {
                    Text(preview)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text("\(item.sourceAppName) · \(timeText)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if multiSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.accent)
            }
            if item.isPinned {
                BrandIcon(name: "pin-filled", size: 13, color: .orange)
                    .help(L10n.t("common.pinned"))
            }
            if hovering || selected {
                HStack(spacing: 6) {
                    Button(action: onTogglePin) {
                        BrandIcon(name: item.isPinned ? "pin-filled" : "pin", size: 13, color: item.isPinned ? .orange : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t(item.isPinned ? "common.unpin" : "common.pin"))

                    Button(action: onDelete) {
                        BrandIcon(name: "trash", size: 13, color: .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("common.delete"))
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(selected || multiSelected ? Theme.rowSelection(scheme) : (hovering ? Color.primary.opacity(0.04) : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { onPaste() }
        .onTapGesture(count: 1) { onSelect() }
        .contextMenu {
            Button(L10n.t("common.paste"), action: onPaste)
            Button(L10n.t(item.isPinned ? "common.unpin" : "common.pin"), action: onTogglePin)
            Divider()
            Button(L10n.t("common.delete"), role: .destructive, action: onDelete)
        }
    }

    @ViewBuilder private var icon: some View {
        if item.kind == .image, let path = item.thumbnailPath ?? item.imagePath, let image = ImageCache.image(path: path) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 42, height: 42)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.black.opacity(0.06), lineWidth: 1))
        } else if item.kind == .url, let favPath = item.faviconPath, let fav = ImageCache.image(path: favPath) {
            Image(nsImage: fav)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 26, height: 26)
                .frame(width: 42, height: 42)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.iconTile(scheme)))
        } else if item.kind == .color, let hex = ColorParsing.normalize(item.title) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(hexColor(hex))
                .frame(width: 42, height: 42)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.black.opacity(0.10), lineWidth: 1))
        } else {
            BrandIcon(name: item.kind.iconName, size: 19, color: .secondary)
                .frame(width: 42, height: 42)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.iconTile(scheme)))
        }
    }

    private var previewText: String? {
        if item.kind == .image { return item.ocrText }
        if item.kind == .url { return item.urlDescription ?? item.url }
        return (item.contentPreview ?? "").replacingOccurrences(of: "\n", with: " ")
    }

    private var timeText: String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f.localizedString(for: item.lastUsedAt, relativeTo: Date())
    }

    private func hexColor(_ hex: String) -> Color {
        let digits = hex.replacingOccurrences(of: "#", with: "")
        var value: UInt64 = 0
        Scanner(string: digits).scanHexInt64(&value)
        let r, g, b, a: Double
        if digits.count == 8 {
            r = Double((value >> 24) & 0xFF) / 255
            g = Double((value >> 16) & 0xFF) / 255
            b = Double((value >> 8) & 0xFF) / 255
            a = Double(value & 0xFF) / 255
        } else {
            r = Double((value >> 16) & 0xFF) / 255
            g = Double((value >> 8) & 0xFF) / 255
            b = Double(value & 0xFF) / 255
            a = 1
        }
        return Color(red: r, green: g, blue: b, opacity: a)
    }
}

struct SnippetRow: View {
    let snippet: Snippet
    let selected: Bool
    let onSelect: () -> Void
    let onPaste: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 11) {
            BrandIcon(name: snippet.kind == "image" ? "image" : "text", size: 19, color: .secondary)
                .frame(width: 42, height: 42)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.iconTile(scheme)))
            VStack(alignment: .leading, spacing: 2) {
                Text(snippet.title)
                    .font(.system(size: 14.5, weight: .medium))
                    .lineLimit(1)
                Text(snippet.body.replacingOccurrences(of: "\n", with: " "))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            BrandIcon(name: "new-snippet", size: 14, color: Color.secondary.opacity(0.5))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(selected ? Theme.rowSelection(scheme) : (hovering ? Color.primary.opacity(0.04) : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { onPaste() }
        .onTapGesture(count: 1) { onSelect() }
    }
}

extension ClipKind {
    var iconName: String {
        switch self {
        case .text: return "text"
        case .url: return "link"
        case .image: return "image"
        case .color: return "colors"
        case .file: return "file"
        }
    }

    var dotColor: Color {
        switch self {
        case .text: return Color(red: 0.42, green: 0.49, blue: 0.60)
        case .url: return Color(red: 0.20, green: 0.50, blue: 0.98)
        case .image: return Color(red: 0.98, green: 0.62, blue: 0.16)
        case .color: return Color(red: 0.98, green: 0.78, blue: 0.14)
        case .file: return Color(red: 0.20, green: 0.72, blue: 0.78)
        }
    }
}

func snippetColor(_ name: String) -> Color {
    switch name {
    case "orange": return Color(red: 0.98, green: 0.62, blue: 0.16)
    case "yellow": return Color(red: 0.98, green: 0.78, blue: 0.14)
    case "green": return Color(red: 0.25, green: 0.72, blue: 0.42)
    case "purple": return Color(red: 0.58, green: 0.42, blue: 0.92)
    case "pink": return Color(red: 0.94, green: 0.42, blue: 0.66)
    case "red": return Color(red: 0.92, green: 0.32, blue: 0.30)
    case "gray": return Color(red: 0.55, green: 0.58, blue: 0.63)
    default: return Theme.accent
    }
}

// MARK: - 片段详情卡片

struct SnippetDetailCard: View {
    let snippet: Snippet
    let onPaste: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                BrandIcon(name: snippet.kind == "image" ? "image" : "new-snippet", size: 16, color: Theme.accent)
                Text(L10n.t("snippet.snippets"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
            Text(snippet.title)
                .font(.system(size: 19, weight: .bold))
                .lineLimit(3)
            ScrollView {
                Text(snippet.body)
                    .font(.system(size: 13.5))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !PlaceholderParser.fields(in: snippet.body).isEmpty {
                Label(L10n.t("snippet.hasPlaceholders"), systemImage: "sparkles")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                PillButton(title: L10n.t("common.paste"), keys: ["↵"], action: onPaste)
            }
        }
        .padding(18)
        .background(GlassCard())
    }
}

// MARK: - 右侧详情卡片

struct DetailCard: View {
    let item: ClipItem
    let fullText: String
    let onPaste: () -> Void
    let onCopy: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void
    let onEditImage: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var page = 0

    private let pageSize = 6000

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            bottomBar
        }
        .padding(18)
        .background(GlassCard())
        .onChange(of: item.id) { _, _ in page = 0 }
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .url: urlContent
        case .text: textContent
        case .image: imageContent
        case .color: colorContent
        case .file: fileContent
        }
    }

    private var metaLine: some View {
        Text("\(item.sourceAppName) · \(dateText)")
            .font(.system(size: 11))
            .foregroundStyle(.tertiary)
    }

    private var dateText: String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: item.lastUsedAt)
    }

    private var urlContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(item.url ?? "")
                .font(.system(size: 15, weight: .regular, design: .monospaced))
                .foregroundStyle(Theme.accent)
                .lineLimit(3)
                .textSelection(.enabled)
            Text(item.displayTitle)
                .font(.system(size: 22, weight: .bold))
                .lineLimit(3)
            if let desc = item.urlDescription, !desc.isEmpty {
                Text(desc)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .lineLimit(6)
            }
            Spacer(minLength: 0)
            metaLine
        }
    }

    private var fullTextPages: [String] {
        let text = fullText.isEmpty ? item.contentText : fullText
        guard text.count > pageSize else { return [text] }
        var pages: [String] = []
        var index = text.startIndex
        while index < text.endIndex {
            let end = text.index(index, offsetBy: pageSize, limitedBy: text.endIndex) ?? text.endIndex
            pages.append(String(text[index..<end]))
            index = end
        }
        return pages
    }

    private var textContent: some View {
        let pages = fullTextPages
        let current = pages[min(page, max(0, pages.count - 1))]
        return VStack(alignment: .leading, spacing: 10) {
            Text(item.displayTitle)
                .font(.system(size: 18, weight: .bold))
                .lineLimit(2)
            ScrollView {
                Text(current)
                    .font(.system(size: 14))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if pages.count > 1 {
                HStack(spacing: 8) {
                    Button { if page > 0 { page -= 1 } } label: {
                        BrandIcon(name: "chevron-left", size: 12, color: page > 0 ? Color.secondary : Color.secondary.opacity(0.4))
                    }
                    .buttonStyle(.plain)
                    .disabled(page <= 0)
                    Text(L10n.tf("panel.pageIndicator", page + 1, pages.count))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Button { if page < pages.count - 1 { page += 1 } } label: {
                        BrandIcon(name: "chevron-right", size: 12, color: page < pages.count - 1 ? Color.secondary : Color.secondary.opacity(0.4))
                    }
                    .buttonStyle(.plain)
                    .disabled(page >= pages.count - 1)
                    Spacer()
                }
            }
            if let preview = item.contentPreview, preview != fullText, !fullText.isEmpty {
                Text(L10n.tf("panel.charCount", fullText.count))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            metaLine
        }
    }

    private var imageContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let path = item.imagePath, let image = ImageCache.image(path: path) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.black.opacity(0.08), lineWidth: 1))
            }
            if let w = item.imageWidth, let h = item.imageHeight {
                HStack {
                    Text(L10n.tf("panel.imageInfo", w, h))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(action: onEditImage) {
                        HStack(spacing: 4) {
                            BrandIcon(name: "edit", size: 12, color: Theme.accent)
                            Text(L10n.t("panel.editImage"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            if let ocr = item.ocrText, !ocr.isEmpty {
                Text(L10n.t("panel.ocrLabel"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                ScrollView {
                    Text(ocr)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Spacer(minLength: 0)
            metaLine
        }
    }

    private var colorContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(hexColor(item.title))
                .frame(maxWidth: .infinity)
                .frame(height: 170)
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.black.opacity(0.10), lineWidth: 1))
            Text(item.title)
                .font(.system(size: 24, weight: .bold, design: .monospaced))
                .textSelection(.enabled)
            if let preview = item.contentPreview, preview != item.title {
                Text(preview).font(.system(size: 13)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            metaLine
        }
    }

    private var fileContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            BrandIcon(name: "file", size: 40, color: Theme.accent)
            Text(item.displayTitle)
                .font(.system(size: 18, weight: .bold))
                .lineLimit(2)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(item.filePaths ?? [], id: \.self) { path in
                        Text(path)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            Spacer(minLength: 0)
            metaLine
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 8) {
            BrandIcon(name: "menu", size: 14, color: .secondary)
            Spacer()
            Button(action: onTogglePin) {
                BrandIcon(name: item.isPinned ? "pin-filled" : "pin", size: 14, color: item.isPinned ? .orange : .secondary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Theme.chipBackground(scheme)))
            }
            .buttonStyle(.plain)
            .help(L10n.t(item.isPinned ? "common.unpin" : "common.pin"))

            if item.kind == .url, let raw = item.url, let url = URL(string: raw) {
                PillButton(title: L10n.t("panel.openInBrowser"), keys: ["⌘", "O"], action: { NSWorkspace.shared.open(url) })
            } else if item.kind == .file, let first = item.filePaths?.first {
                PillButton(title: L10n.t("panel.revealInFinder"), keys: [], action: {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: first)])
                })
            } else {
                Button(action: onCopy) {
                    HStack(spacing: 6) {
                        BrandIcon(name: "copy", size: 13, color: .primary)
                        Text(L10n.t("common.copy"))
                            .font(.system(size: 13, weight: .medium))
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(Capsule().fill(Theme.chipBackground(scheme)))
                    .overlay(Capsule().strokeBorder(Color.black.opacity(0.06), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 12)
    }

    private func hexColor(_ hex: String) -> Color {
        let digits = hex.replacingOccurrences(of: "#", with: "")
        var value: UInt64 = 0
        Scanner(string: digits).scanHexInt64(&value)
        let r, g, b, a: Double
        if digits.count == 8 {
            r = Double((value >> 24) & 0xFF) / 255
            g = Double((value >> 16) & 0xFF) / 255
            b = Double((value >> 8) & 0xFF) / 255
            a = Double(value & 0xFF) / 255
        } else {
            r = Double((value >> 16) & 0xFF) / 255
            g = Double((value >> 8) & 0xFF) / 255
            b = Double(value & 0xFF) / 255
            a = 1
        }
        return Color(red: r, green: g, blue: b, opacity: a)
    }
}

struct PillButton: View {
    let title: String
    let keys: [String]
    let action: () -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                ForEach(keys, id: \.self) { key in
                    Text(key)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 20, minHeight: 20)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Theme.fieldBackground(scheme)))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.black.opacity(0.06), lineWidth: 1))
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Capsule().fill(Theme.chipBackground(scheme)))
            .overlay(Capsule().strokeBorder(Color.black.opacity(0.06), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 背景与卡片

struct GlassCard: View {
    var radius: CGFloat = 20
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            VisualEffectBackground()
            Theme.cardBackground(scheme)
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.border(scheme), lineWidth: 1)
        )
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        view.material = .popover
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

// MARK: - 面板窗口

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class PanelController {
    let panel: KeyPanel
    let model: PanelModel
    private let onPaste: (ClipItem) -> Void
    private let onPasteSnippet: (Snippet) -> Void
    private let onPasteMultiple: ([ClipItem]) -> Void
    private let onEditImage: (ClipItem) -> Void
    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?

    init(
        store: Store,
        settings: AppSettings,
        onPaste: @escaping (ClipItem) -> Void,
        onPasteSnippet: @escaping (Snippet) -> Void,
        onPasteMultiple: @escaping ([ClipItem]) -> Void,
        onEditImage: @escaping (ClipItem) -> Void
    ) {
        self.model = PanelModel(store: store, settings: settings)
        self.onPaste = onPaste
        self.onPasteSnippet = onPasteSnippet
        self.onPasteMultiple = onPasteMultiple
        self.onEditImage = onEditImage
        let panel = KeyPanel(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 560),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.panel = panel
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.animationBehavior = .utilityWindow
        panel.becomesKeyOnlyIfNeeded = false

        let root = PanelView(
            model: model,
            settings: settings,
            onPaste: { [weak self] item in
                self?.hide()
                self?.onPaste(item)
            },
            onPasteSnippet: { [weak self] snippet in
                self?.hide()
                self?.onPasteSnippet(snippet)
            },
            onPasteMultiple: { [weak self] items in
                self?.hide()
                self?.onPasteMultiple(items)
            },
            onEditImage: { [weak self] item in
                self?.hide()
                self?.onEditImage(item)
            },
            onClose: { [weak self] in self?.hide() }
        )

        let hosting = NSHostingView(rootView: root)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting
    }

    func show() {
        model.reloadFolders()
        model.reloadFinderFolders()
        model.reloadAsync()
        model.focusToken += 1
        positionIfNeeded()
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        panel.invalidateShadow()
        installClickOutsideMonitors()
    }

    func hide() {
        panel.orderOut(nil)
        removeClickOutsideMonitors()
    }

    private func positionIfNeeded() {
        guard !panel.isVisible, let screen = NSScreen.main else { return }
        let f = screen.visibleFrame
        let size = panel.frame.size
        let origin = NSPoint(x: f.midX - size.width / 2, y: f.midY - size.height / 2 + 60)
        panel.setFrameOrigin(origin)
    }

    private func installClickOutsideMonitors() {
        removeClickOutsideMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async { self?.hide() }
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self else { return event }
            if event.window != self.panel { self.hide() }
            return event
        }
    }

    private func removeClickOutsideMonitors() {
        if let m = globalClickMonitor { NSEvent.removeMonitor(m); globalClickMonitor = nil }
        if let m = localClickMonitor { NSEvent.removeMonitor(m); localClickMonitor = nil }
    }
}
