import AppKit
import Foundation

func runSelfTest() -> Int32 {
    let fm = FileManager.default
    let tempDir = fm.temporaryDirectory.appendingPathComponent("ClipPawPawSelfTest-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: tempDir) }
    do {
        let store = try Store(rootDirectory: tempDir)
        var failures = 0
        func check(_ name: String, _ condition: Bool) {
            print("\(condition ? "PASS" : "FAIL") \(name)")
            if !condition { failures += 1 }
        }

        // 1. 文本捕获 + 去重
        let a = try store.add(.init(kind: .text, title: "hello", contentText: "hello world clippawpaw clipboard", sourceAppName: "Finder", sourceBundleID: "com.apple.finder"))
        let a2 = try store.add(.init(kind: .text, title: "hello", contentText: "hello world clippawpaw clipboard", sourceAppName: "Finder", sourceBundleID: "com.apple.finder"))
        check("dedupe returns same item", a.id == a2.id)

        // 2. URL
        let u = try store.add(.init(kind: .url, title: "example", contentText: "https://example.com/x", url: "https://example.com/x", sourceAppName: "Safari", sourceBundleID: "com.apple.Safari"))
        check("url kind", u.kind == .url)

        // 3. 搜索（trigram FTS）
        let q1 = try store.items(query: "clippawpaw")
        check("fts substring match", q1.count == 1 && q1.first?.id == a.id)
        let q2 = try store.items(query: "example")
        check("fts url match", q2.count == 1 && q2.first?.id == u.id)
        let q3 = try store.items(kind: .text, query: "")
        check("kind filter", q3.count == 1)

        // 4. pin / unpin / custom title
        let pinned = try store.setPinned(id: a.id, pinned: true)
        check("pin", pinned.isPinned)
        let renamed = try store.setCustomTitle(id: a.id, title: "My Snippet Link")
        check("custom title", renamed.customTitle == "My Snippet Link")
        let unpinned = try store.setPinned(id: a.id, pinned: false)
        check("unpin clears custom title", unpinned.customTitle == nil && !unpinned.isPinned)

        // 5. 软删除 + 清空历史（generation）
        let b = try store.add(.init(kind: .text, title: "delete me", contentText: "delete me please", sourceAppName: "Notes", sourceBundleID: "com.apple.Notes"))
        try store.softDelete(id: b.id)
        check("soft delete hides item", try store.items(query: "delete").isEmpty)
        _ = try store.setPinned(id: a.id, pinned: true)
        try store.clearHistory()
        check("clear keeps pins", try store.items(query: "").contains(where: { $0.id == a.id }))
        check("clear removes old generation", try store.items(query: "example").isEmpty)
        let keep = try store.add(.init(kind: .text, title: "keepme", contentText: "regular item keepme for temporary history", sourceAppName: "Finder", sourceBundleID: "com.apple.finder"))

        // 6. Snippets / folders / library 导入导出
        let folder = try store.addFolder(name: "Work", color: "blue")
        let snippet = try store.addSnippet(folderID: folder.id, title: "Sig", body: "Best regards, {{name}}")
        check("snippet added", try store.snippets(folderID: folder.id).count == 1)
        try store.updateSnippet(id: snippet.id, title: "Signature", body: "Best regards, {{name}}!")
        check("snippet updated", try store.snippets(folderID: folder.id).first?.title == "Signature")

        let exportDir = tempDir.appendingPathComponent("export")
        try store.writeLibrary(to: exportDir)
        check("clippawpaw-library.json written", fm.fileExists(atPath: exportDir.appendingPathComponent("clippawpaw-library.json").path))

        // 新库导入
        let store2 = try Store(rootDirectory: tempDir.appendingPathComponent("other"))
        let imported = try store2.importLibrary(from: exportDir.appendingPathComponent("clippawpaw-library.json"))
        check("import folders/snippets", imported.folders == 1 && imported.snippets == 1)
        check("imported snippet body", try store2.snippets(folderID: folder.id).first?.body == "Best regards, {{name}}!")

        // 7. 统计
        try store.recordStat(bundleID: "com.apple.finder", appName: "Finder", pasted: true)
        check("stats recorded", try store.topApps().first?.count == 1)

        // 8. 临时历史
        let saved = try store.beginTemporaryHistory()
        _ = try store.add(.init(kind: .text, title: "temp", contentText: "qqqtempuniq", sourceAppName: "Finder", sourceBundleID: "com.apple.finder"))
        check("temp hides regular history", try store.items(query: "keepme").isEmpty)
        check("temp keeps pinned items", try store.items(query: "clippawpaw").count == 1)
        try store.endTemporaryHistory(restoreTo: saved)
        check("temp history cleared on end", try store.items(query: "qqqtempuniq").isEmpty)
        check("regular history restored", try store.items(query: "keepme").first?.id == keep.id)

        // 9. 颜色识别 / 原始资源加载
        check("color parse hex", ColorParsing.normalize("#ff00aa") == "#FF00AA")
        check("color parse rgb", ColorParsing.normalize("rgb(255, 0, 170)") == "#FF00AA")
        check("icon asset loads", Assets.icon("search") != nil)
        check("app icon loads", Assets.appIcon(dark: false) != nil)

        // 9.5 占位符、索引重建、统计、片段排序、图片渲染（1:1 功能补齐）
        check("placeholder fields", PlaceholderParser.fields(in: "Hi {{name}}, see {{link:https://example.com}}").map(\.name) == ["name", "link"])
        check("placeholder render", PlaceholderParser.render("Hi {{name}} / {{link:https://example.com}}", values: ["name": "Ada"]) == "Hi Ada / https://example.com")
        check("placeholder default kept", PlaceholderParser.render("Hi {{name:friend}}", values: [:]) == "Hi friend")
        if let rebuilt = try? store.rebuildSearchIndex() {
            check("rebuild search index", rebuilt >= 1)
            check("search works after rebuild", try store.items(query: "keepme").count == 1)
        } else {
            check("rebuild search index", false)
        }
        check("daily stats", try store.dailyStats(days: 7).count == 7)
        let f2 = try store.addFolder(name: "Ordering", color: "blue")
        let s1 = try store.addSnippet(folderID: f2.id, title: "A", body: "first")
        let s2 = try store.addSnippet(folderID: f2.id, title: "B", body: "second")
        try store.moveSnippet(id: s2.id, folderID: f2.id, up: true)
        check("snippet reorder", try store.snippets(folderID: f2.id).first?.id == s2.id)
        _ = s1
        if let ctx = CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
           let cg = ctx.makeImage() {
            let ops = [AnnotationOp(tool: .rectangle, start: CGPoint(x: 2, y: 2), end: CGPoint(x: 30, y: 30), color: .systemRed, lineWidth: 3)]
            let rendered = ImageRenderer.render(base: cg, ops: ops)
            check("image render", rendered.width == 40 && rendered.height == 40)
            check("image crop", ImageRenderer.crop(base: cg, topLeftStart: CGPoint(x: 5, y: 5), topLeftEnd: CGPoint(x: 25, y: 25))?.width == 20)
        } else {
            check("image render", false)
        }

        // 10. i18n（Localizable.strings：zh-Hans / zh-Hant / en）
        let savedLanguage = UserDefaults.standard.string(forKey: L10n.languageKey)
        UserDefaults.standard.set("zh-Hans", forKey: L10n.languageKey)
        check("i18n zh-Hans loads", L10n.t("settings.general") == "通用" && L10n.t("panel.clearHistory") == "清空历史" && ClipKind.text.label == "文本")
        check("i18n zh-Hans format", L10n.tf("panel.itemCount", 3) == "3 个项目")
        UserDefaults.standard.set("zh-Hant", forKey: L10n.languageKey)
        check("i18n zh-Hant loads", L10n.t("settings.general") == "一般" && L10n.t("panel.clearHistory") == "清空歷史" && ClipKind.text.label == "文字")
        check("i18n zh-Hant format", L10n.tf("panel.itemCount", 3) == "3 個項目")
        UserDefaults.standard.set("en", forKey: L10n.languageKey)
        check("i18n en loads", L10n.t("settings.general") == "General" && L10n.t("panel.clearHistory") == "Clear History")
        check("i18n unknown key falls back to key", L10n.t("no.such.key") == "no.such.key")
        if let savedLanguage { UserDefaults.standard.set(savedLanguage, forKey: L10n.languageKey) }
        else { UserDefaults.standard.removeObject(forKey: L10n.languageKey) }

        print(failures == 0 ? "ALL TESTS PASSED" : "\(failures) TEST(S) FAILED")
        return failures == 0 ? 0 : 1
    } catch {
        print("SELFTEST ERROR: \(error)")
        return 2
    }
}

if CommandLine.arguments.contains("--selftest") {
    exit(runSelfTest())
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
