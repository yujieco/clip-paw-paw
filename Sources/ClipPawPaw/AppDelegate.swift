import AppKit
import SwiftUI
import ApplicationServices

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = AppSettings.shared

    var store: Store!
    var monitor: ClipboardMonitor!
    var panelController: PanelController!
    var statusItem: NSStatusItem?
    var snippetWindow: SnippetWindowController?
    var settingsWindow: SettingsWindowController?
    var onboardingWindow: OnboardingWindowController?
    var doubleCopy = DoubleCopyMonitor()
    var temporarySavedGeneration: Int?
    var snippetFillWindow: SnippetFillWindowController?
    var imageEditorWindow: ImageEditorWindowController?
    var floatingEditor: FloatingEditorWindowController?
    var temporaryMenuItem: NSMenuItem?
    var showMenuItem: NSMenuItem?
    var snippetsMenuItem: NSMenuItem?
    var settingsMenuItem: NSMenuItem?
    var screenTextMenuItem: NSMenuItem?
    var screenColorMenuItem: NSMenuItem?
    var screenshotMenuItem: NSMenuItem?
    var quitMenuItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            store = try Store()
        } catch {
            let alert = NSAlert()
            alert.messageText = "Cannot open ClipPawPaw database"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            NSApp.terminate(nil)
            return
        }

        panelController = PanelController(
            store: store,
            settings: settings,
            onPaste: { [weak self] item in self?.paste(item) },
            onPasteSnippet: { [weak self] snippet in self?.pasteSnippet(snippet) },
            onPasteMultiple: { [weak self] items in self?.pasteMultiple(items) },
            onEditImage: { [weak self] item in self?.openImageEditor(for: item) }
        )

        monitor = ClipboardMonitor(store: store, settings: settings)
        monitor.onCapture = { [weak self] in
            self?.panelController.model.reloadFolders()
            self?.panelController.model.reload()
        }
        monitor.start()

        setupStatusItem()
        setupHotKey()

        try? store.purgeExpired(
            itemRetentionDays: settings.itemRetentionPeriod,
            imageRetentionDays: settings.imageRetentionPeriod,
            maxItems: settings.maxHistoryItems
        )

        if !settings.hasCompletedOnboarding {
            let controller = OnboardingWindowController(settings: settings)
            onboardingWindow = controller
            controller.show()
        }

        NotificationCenter.default.addObserver(forName: .clipPawPawLanguageChanged, object: nil, queue: .main) { [weak self] _ in
            self?.refreshLocalizedChrome()
        }
        NotificationCenter.default.addObserver(forName: .clipPawPawMenuBarSettingChanged, object: nil, queue: .main) { [weak self] _ in
            self?.statusItem?.isVisible = self?.settings.showsMenuBarIcon ?? true
        }
        NotificationCenter.default.addObserver(forName: .clipPawPawFinderFoldersChanged, object: nil, queue: .main) { [weak self] _ in
            self?.panelController?.model.reloadFinderFolders()
            self?.panelController?.model.reload()
        }
    }

    @MainActor
    private func refreshLocalizedChrome() {
        refreshStatusMenuTitles()
        statusItem?.isVisible = settings.showsMenuBarIcon
        snippetWindow?.window.title = L10n.t("snippet.managerTitle")
        settingsWindow?.window.title = L10n.t("settings.windowTitle")
        panelController?.model.reloadFolders()
        panelController?.model.reload()
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor?.stop()
        doubleCopy.stop()
    }

    // MARK: - 状态栏菜单

    private func setupStatusItem() {
        if let existing = statusItem {
            refreshStatusMenuTitles()
            existing.isVisible = settings.showsMenuBarIcon
            return
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: L10n.t("app.name"))
            image?.isTemplate = true
            button.image = image
        }
        let menu = NSMenu()
        let show = NSMenuItem(title: L10n.t("menu.show"), action: #selector(showPanel), keyEquivalent: "v")
        show.image = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: L10n.t("app.name"))
        menu.addItem(show)
        showMenuItem = show
        menu.addItem(.separator())
        let snippets = NSMenuItem(title: L10n.t("menu.snippets"), action: #selector(showSnippets), keyEquivalent: "")
        snippets.image = Assets.icon("folder")
        menu.addItem(snippets)
        snippetsMenuItem = snippets
        let settingsItem = NSMenuItem(title: L10n.t("menu.settings"), action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.image = Assets.icon("settings")
        menu.addItem(settingsItem)
        settingsMenuItem = settingsItem
        menu.addItem(.separator())
        let screenText = NSMenuItem(title: L10n.t("menu.screenText"), action: #selector(captureScreenText), keyEquivalent: "")
        screenText.image = Assets.icon("scan-text")
        menu.addItem(screenText)
        screenTextMenuItem = screenText
        let screenColor = NSMenuItem(title: L10n.t("menu.screenColor"), action: #selector(pickScreenColor), keyEquivalent: "")
        screenColor.image = Assets.icon("eyedropper")
        menu.addItem(screenColor)
        screenColorMenuItem = screenColor
        let shot = NSMenuItem(title: L10n.t("menu.screenshot"), action: #selector(captureScreenshotRegion), keyEquivalent: "")
        shot.image = Assets.icon("camera")
        menu.addItem(shot)
        screenshotMenuItem = shot
        menu.addItem(.separator())
        let temp = NSMenuItem(title: L10n.t("menu.startTemp"), action: #selector(toggleTemporaryHistory), keyEquivalent: "")
        temp.image = Assets.icon("timer-pause")
        temp.target = self
        menu.addItem(temp)
        temporaryMenuItem = temp
        menu.addItem(.separator())
        let quit = NSMenuItem(title: L10n.t("menu.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.image = Assets.icon("quit")
        menu.addItem(quit)
        quitMenuItem = quit
        for entry in menu.items where entry.action != #selector(NSApplication.terminate(_:)) && entry.target == nil {
            entry.target = self
        }
        item.menu = menu
        statusItem = item
        item.isVisible = settings.showsMenuBarIcon
    }

    private func refreshStatusMenuTitles() {
        showMenuItem?.title = L10n.t("menu.show")
        snippetsMenuItem?.title = L10n.t("menu.snippets")
        settingsMenuItem?.title = L10n.t("menu.settings")
        screenTextMenuItem?.title = L10n.t("menu.screenText")
        screenColorMenuItem?.title = L10n.t("menu.screenColor")
        screenshotMenuItem?.title = L10n.t("menu.screenshot")
        temporaryMenuItem?.title = (temporarySavedGeneration == nil) ? L10n.t("menu.startTemp") : L10n.t("menu.endTemp")
        quitMenuItem?.title = L10n.t("menu.quit")
    }

    private func setupHotKey() {
        HotKeyManager.shared.register { [weak self] in
            self?.showPanel()
        }
        doubleCopy.onDoubleCopy = { [weak self] in
            self?.startSelectionEdit()
        }
        doubleCopy.start()
    }

    @objc func showPanel() {
        panelController.show()
        let app = NSWorkspace.shared.frontmostApplication
        try? store.recordStat(bundleID: app?.bundleIdentifier ?? "unknown", appName: app?.localizedName ?? L10n.t("common.unknown"), panelOpen: true)
        try? store.recordStat(bundleID: "co.yujie.app.clip-paw-paw", appName: L10n.t("app.name"), panelOpen: true)
    }

    @objc func showSnippets() {
        if snippetWindow == nil { snippetWindow = SnippetWindowController(store: store, settings: settings) }
        snippetWindow?.show()
    }

    @objc func showSettings() {
        if settingsWindow == nil { settingsWindow = SettingsWindowController(store: store, settings: settings) }
        settingsWindow?.show()
    }

    @objc func toggleTemporaryHistory() {
        if let saved = temporarySavedGeneration {
            try? store.endTemporaryHistory(restoreTo: saved)
            temporarySavedGeneration = nil
            refreshStatusMenuTitles()
        } else {
            temporarySavedGeneration = try? store.beginTemporaryHistory()
            refreshStatusMenuTitles()
        }
        panelController.model.reload()
    }

    // MARK: - 屏幕能力

    @objc func captureScreenText() {
        ScreenTools.captureText { [weak self] text in
            guard let self, let text, !text.isEmpty else { return }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if self.settings.screenTextCaptureSound {
                NSSound(named: NSSound.Name("Tink"))?.play()
            }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(trimmed, forType: .string)
            self.monitor.syncChangeCount()
            try? self.store.add(.init(
                kind: .text,
                title: String(trimmed.replacingOccurrences(of: "\n", with: " ").prefix(80)),
                contentText: trimmed,
                sourceAppName: L10n.t("menu.screenTextSource"),
                sourceBundleID: "co.yujie.app.clip-paw-paw"
            ))
            self.panelController.model.reload()
        }
    }

    @objc func pickScreenColor() {
        ScreenTools.pickColor { [weak self] hex in
            guard let self, let hex else { return }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(hex, forType: .string)
            self.monitor.syncChangeCount()
            try? self.store.add(.init(
                kind: .color,
                title: hex,
                contentText: hex,
                sourceAppName: L10n.t("menu.screenColorSource"),
                sourceBundleID: "co.yujie.app.clip-paw-paw"
            ))
            self.panelController.model.reload()
        }
    }

    @objc func captureScreenshotRegion() {
        ScreenTools.captureRegionToClipboard()
    }

    // MARK: - 文字编辑卡片（双击 C）

    private func startSelectionEdit() {
        guard AXIsProcessTrusted() else {
            showPanel()
            return
        }
        let before = NSPasteboard.general.changeCount
        ScreenTools.sendCopyKeystroke()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
            guard let self else { return }
            let after = NSPasteboard.general.changeCount
            guard after != before, let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
                self.showPanel()
                return
            }
            let controller = FloatingEditorWindowController(
                text: text,
                onCopyAndClose: { [weak self] newText in
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(newText, forType: .string)
                    self?.monitor.syncChangeCount()
                },
                onPaste: { [weak self] newText in
                    self?.pasteText(newText)
                }
            )
            self.floatingEditor = controller
            controller.show()
        }
    }

    // MARK: - 粘贴

    func paste(_ item: ClipItem) {
        let full = (try? store.item(id: item.id)) ?? item
        let pb = NSPasteboard.general
        pb.clearContents()
        switch full.kind {
        case .text, .url:
            pb.setString(full.contentText, forType: .string)
        case .color:
            pb.setString(full.title, forType: .string)
        case .image:
            if let path = full.imagePath, let image = ImageCache.image(path: path) {
                pb.writeObjects([image])
            }
        case .file:
            if let paths = full.filePaths {
                pb.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL })
                pb.setString(paths.joined(separator: "\n"), forType: .string)
            }
        }
        try? store.touch(id: full.id)
        monitor.syncChangeCount()
        try? store.recordStat(bundleID: full.sourceBundleID, appName: full.sourceAppName, pasted: true)

        if AXIsProcessTrusted() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                ScreenTools.sendPasteKeystroke()
            }
        }
    }

    func pasteText(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        monitor.syncChangeCount()
        if AXIsProcessTrusted() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                ScreenTools.sendPasteKeystroke()
            }
        }
    }

    func pasteSnippet(_ snippet: Snippet) {
        let fields = PlaceholderParser.fields(in: snippet.body)
        if fields.isEmpty {
            pasteText(snippet.body)
        } else {
            let controller = SnippetFillWindowController(snippet: snippet) { [weak self] text in
                self?.pasteText(text)
            }
            snippetFillWindow = controller
            controller.show()
        }
    }

    func pasteMultiple(_ items: [ClipItem]) {
        var texts: [String] = []
        for item in items {
            let full = (try? store.item(id: item.id)) ?? item
            let text: String
            switch full.kind {
            case .text, .url: text = full.contentText
            case .color: text = full.title
            default: continue
            }
            texts.append(settings.multiPasteTrimsWhitespace ? text.trimmingCharacters(in: .whitespacesAndNewlines) : text)
        }
        guard !texts.isEmpty else { return }
        var separator: String
        switch settings.multiPasteSeparatorMode {
        case "blankLine": separator = "\n\n"
        case "custom": separator = settings.multiPasteSeparatorCustomText.isEmpty ? "\n" : settings.multiPasteSeparatorCustomText
        default: separator = "\n"
        }
        if settings.multiPasteSeparatorWrapsNewlines { separator = "\n" + separator + "\n" }
        pasteText(texts.joined(separator: separator))
    }

    // MARK: - 图片编辑

    func openImageEditor(for item: ClipItem) {
        guard let path = item.imagePath else { return }
        let controller = ImageEditorWindowController(imagePath: path, onCancel: {}, onCopy: { [weak self] image in
            self?.saveEditedImage(image)
        })
        imageEditorWindow = controller
        controller.show()
    }

    private func saveEditedImage(_ cg: CGImage) {
        let id = UUID().uuidString.lowercased()
        let imageURL = store.imagesDirectory.appendingPathComponent("\(id).png")
        let thumbURL = store.thumbnailsDirectory.appendingPathComponent("\(id).png")
        guard let byteCount = try? ImageTools.writePNG(cg, to: imageURL) else { return }
        if let thumb = ImageTools.thumbnailFile(at: imageURL, maxPixel: 320) {
            _ = try? ImageTools.writePNG(thumb, to: thumbURL)
        }
        let title = L10n.tf("panel.imageTitle", cg.width, cg.height)
        let ocr = settings.ocrEnabled ? ImageTools.recognizeText(in: cg) : nil
        let added = try? store.add(.init(
            kind: .image, title: title, contentText: "",
            imagePath: imageURL.path, thumbnailPath: thumbURL.path,
            imageWidth: cg.width, imageHeight: cg.height, imageByteCount: byteCount,
            ocrText: ocr,
            sourceAppName: L10n.t("app.name"), sourceBundleID: "co.yujie.app.clip-paw-paw"
        ))
        if let added { try? store.touch(id: added.id) }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))])
        monitor.syncChangeCount()
        panelController.model.reload()
    }
}
