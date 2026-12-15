import Foundation
import CryptoKit

enum StoreError: Error, LocalizedError {
    case pinLimitReached(Int)
    case notFound
    case notPinned

    var errorDescription: String? {
        switch self {
        case .pinLimitReached(let n): return L10n.tf("error.pinLimit", n)
        case .notFound: return L10n.t("error.notFound")
        case .notPinned: return L10n.t("error.notPinned")
        }
    }
}

final class Store {
    let database: Database
    let rootDirectory: URL
    let imagesDirectory: URL
    let thumbnailsDirectory: URL
    let faviconsDirectory: URL
    let snippetAssetsDirectory: URL

    private let lock = NSRecursiveLock()

    static let itemColumns = """
        rowid, id, kind, content_hash, title, custom_title, url, url_description, favicon_path,
        image_path, thumbnail_path, image_width, image_height, image_byte_count,
        source_app_name, source_bundle_id, char_count, created_at, last_used_at, updated_at,
        pin_order, generation, deleted_at, content_preview, ocr_text, file_paths,
        content_text, original_text, is_concealed
        """

    init(rootDirectory: URL? = nil) throws {
        let fm = FileManager.default
        let base: URL
        if let rootDirectory {
            base = rootDirectory
        } else {
            let support = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            base = support.appendingPathComponent("ClipPawPaw", isDirectory: true)
        }
        self.rootDirectory = base
        self.imagesDirectory = base.appendingPathComponent("images", isDirectory: true)
        self.thumbnailsDirectory = base.appendingPathComponent("thumbnails", isDirectory: true)
        self.faviconsDirectory = base.appendingPathComponent("favicons", isDirectory: true)
        self.snippetAssetsDirectory = base.appendingPathComponent("snippet-assets", isDirectory: true)
        for dir in [base, imagesDirectory, thumbnailsDirectory, faviconsDirectory, snippetAssetsDirectory] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        self.database = try Database(path: base.appendingPathComponent("clippawpaw.sqlite").path)
    }

    // MARK: - 基础读取

    private func currentGeneration() throws -> Int {
        let s = try database.statement("SELECT generation FROM history_state WHERE id = 1")
        return try s.step() ? (s.int(0) ?? 0) : 0
    }

    private func parseFilePaths(_ raw: String?) -> [String]? {
        guard let raw, let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode([String].self, from: data)
    }

    private func encodeFilePaths(_ paths: [String]?) -> String? {
        guard let paths, let data = try? JSONEncoder().encode(paths) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func readItem(_ s: Statement) -> ClipItem {
        let kindRaw = s.string(2) ?? "text"
        let created = Date(timeIntervalSince1970: s.double(17) ?? 0)
        let lastUsed = Date(timeIntervalSince1970: s.double(18) ?? 0)
        let updated = Date(timeIntervalSince1970: s.double(19) ?? 0)
        let deleted: Date? = s.double(22).map { Date(timeIntervalSince1970: $0) }
        return ClipItem(
            id: s.string(1) ?? "",
            rowid: Int64(s.int(0) ?? 0),
            kind: ClipKind(rawValue: kindRaw) ?? .text,
            contentHash: s.string(3) ?? "",
            title: s.string(4) ?? "",
            customTitle: s.string(5),
            url: s.string(6),
            urlDescription: s.string(7),
            faviconPath: s.string(8),
            imagePath: s.string(9),
            thumbnailPath: s.string(10),
            imageWidth: s.int(11),
            imageHeight: s.int(12),
            imageByteCount: s.int(13),
            sourceAppName: s.string(14) ?? "",
            sourceBundleID: s.string(15) ?? "",
            charCount: s.int(16) ?? 0,
            createdAt: created,
            lastUsedAt: lastUsed,
            updatedAt: updated,
            pinOrder: s.int(20),
            generation: s.int(21) ?? 0,
            deletedAt: deleted,
            contentPreview: s.string(23),
            ocrText: s.string(24),
            filePaths: parseFilePaths(s.string(25)),
            contentText: s.string(26) ?? "",
            originalText: s.string(27),
            isConcealed: (s.int(28) ?? 0) != 0
        )
    }

    // MARK: - Clipboard 增删改查

    static func hash(kind: ClipKind, text: String, filePaths: [String] = []) -> String {
        let payload = kind.rawValue + "\u{1F}" + text + "\u{1F}" + filePaths.joined(separator: "\u{1E}")
        let digest = SHA256.hash(data: Data(payload.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    struct NewItem {
        var kind: ClipKind
        var title: String
        var contentText: String
        var originalText: String? = nil
        var url: String? = nil
        var urlDescription: String? = nil
        var faviconPath: String? = nil
        var imagePath: String? = nil
        var thumbnailPath: String? = nil
        var imageWidth: Int? = nil
        var imageHeight: Int? = nil
        var imageByteCount: Int? = nil
        var filePaths: [String]? = nil
        var ocrText: String? = nil
        var sourceAppName: String = "Unknown"
        var sourceBundleID: String = "unknown"
        var isConcealed: Bool = false
    }

    @discardableResult
    func add(_ new: NewItem) throws -> ClipItem {
        lock.lock(); defer { lock.unlock() }
        let now = Date().timeIntervalSince1970
        let hash = Store.hash(kind: new.kind, text: new.contentText, filePaths: new.filePaths ?? [])
        let gen = try currentGeneration()

        // 已存在未删除的同内容条目：像原生一样把它移回顶部（更新 last_used_at / generation）
        let find = try database.statement("SELECT rowid FROM clipboard_items_raw WHERE content_hash = ? AND deleted_at IS NULL AND kind = ? LIMIT 1")
        find.bind(1, hash); find.bind(2, new.kind.rawValue)
        if try find.step() {
            let rowid = find.int(0) ?? 0
            let upd = try database.statement("UPDATE clipboard_items_raw SET last_used_at = ?, updated_at = ?, generation = ? WHERE rowid = ?")
            upd.bind(1, now); upd.bind(2, now); upd.bind(3, gen); upd.bind(4, rowid)
            _ = try upd.step()
            return try item(byRowid: Int64(rowid))!
        }

        let id = UUID().uuidString.lowercased()
        let previewLimit = 300
        let preview = String(new.contentText.prefix(previewLimit))
        let originalPreview: String? = new.originalText.map { String($0.prefix(previewLimit)) }
        let truncated = (new.originalText?.count ?? 0) > previewLimit

        let s = try database.statement("""
        INSERT INTO clipboard_items_raw (
            id, kind, content_hash, title, custom_title, url, url_description, favicon_path,
            image_path, thumbnail_path, has_image_bundle, image_width, image_height, image_byte_count,
            source_app_name, source_bundle_id, char_count, original_is_truncated, created_at, last_used_at,
            updated_at, pin_order, generation, deleted_at, content_preview, original_preview, ocr_text,
            file_paths, content_text, original_text, is_concealed
        ) VALUES (?,?,?,?,NULL,?,?,?,?,?,0,?,?,?,?,?,?,?,?,?,?,NULL,?,NULL,?,?,?,?,?,?,?)
        """)
        s.bind(1, id)
        s.bind(2, new.kind.rawValue)
        s.bind(3, hash)
        s.bind(4, new.title)
        s.bind(5, new.url)
        s.bind(6, new.urlDescription)
        s.bind(7, new.faviconPath)
        s.bind(8, new.imagePath)
        s.bind(9, new.thumbnailPath)
        s.bind(10, new.imageWidth)
        s.bind(11, new.imageHeight)
        s.bind(12, new.imageByteCount)
        s.bind(13, new.sourceAppName)
        s.bind(14, new.sourceBundleID)
        s.bind(15, new.contentText.count)
        s.bind(16, truncated ? 1 : 0)
        s.bind(17, now)
        s.bind(18, now)
        s.bind(19, now)
        s.bind(20, gen)
        s.bind(21, preview)
        s.bind(22, originalPreview)
        s.bind(23, new.ocrText)
        s.bind(24, encodeFilePaths(new.filePaths))
        s.bind(25, new.contentText)
        s.bind(26, new.originalText)
        s.bind(27, new.isConcealed ? 1 : 0)
        _ = try s.step()
        let rowid = database.lastInsertRowID()
        try indexFTS(rowid: rowid, title: new.title, url: new.url, ocrText: new.ocrText, customTitle: nil, contentText: new.contentText)
        return try item(byRowid: rowid)!
    }

    private func indexFTS(rowid: Int64, title: String, url: String?, ocrText: String?, customTitle: String?, contentText: String) throws {
        let del = try database.statement("DELETE FROM item_fts WHERE rowid = ?")
        del.bind(1, rowid); _ = try del.step()
        let ins = try database.statement("INSERT INTO item_fts (rowid, title, url, ocr_text, custom_title, content_text) VALUES (?,?,?,?,?,?)")
        ins.bind(1, rowid)
        ins.bind(2, title)
        ins.bind(3, url ?? "")
        ins.bind(4, ocrText ?? "")
        ins.bind(5, customTitle ?? "")
        ins.bind(6, contentText)
        _ = try ins.step()
    }

    func item(byRowid rowid: Int64) throws -> ClipItem? {
        let s = try database.statement("SELECT \(Store.itemColumns) FROM clipboard_items_raw WHERE rowid = ?")
        s.bind(1, rowid)
        return try s.step() ? readItem(s) : nil
    }

    func item(id: String) throws -> ClipItem? {
        let s = try database.statement("SELECT \(Store.itemColumns) FROM clipboard_items_raw WHERE id = ?")
        s.bind(1, id)
        return try s.step() ? readItem(s) : nil
    }

    func items(kind: ClipKind? = nil, query: String = "", limit: Int = 300) throws -> [ClipItem] {
        lock.lock(); defer { lock.unlock() }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var sql = "SELECT \(Store.itemColumns.replacingOccurrences(of: "rowid,", with: "clipboard_items.rowid,")) FROM clipboard_items"
        var clauses: [String] = []
        var binds: [Any?] = []

        if let kind {
            clauses.append("kind = ?")
            binds.append(kind.rawValue)
        }

        if !q.isEmpty {
            if q.count >= 3 {
                clauses.append("rowid IN (SELECT rowid FROM item_fts WHERE item_fts MATCH ?)")
                binds.append("\"" + q.replacingOccurrences(of: "\"", with: "\"\"") + "\"")
            } else {
                clauses.append("(content_text LIKE ? OR title LIKE ? OR ocr_text LIKE ? OR url LIKE ?)")
                let like = "%\(q)%"
                binds.append(like); binds.append(like); binds.append(like); binds.append(like)
            }
        }

        if !clauses.isEmpty { sql += " WHERE " + clauses.joined(separator: " AND ") }
        sql += " ORDER BY (pin_order IS NULL), pin_order ASC, last_used_at DESC, rowid DESC LIMIT ?"
        binds.append(limit)

        let s = try database.statement(sql)
        var idx: Int32 = 1
        for b in binds {
            if let v = b as? String { s.bind(idx, v) }
            else if let v = b as? Int { s.bind(idx, v) }
            else { s.bind(idx, Optional<String>.none) }
            idx += 1
        }
        var out: [ClipItem] = []
        while try s.step() {
            var item = readItem(s)
            // 列表只携带预览文本；完整正文按需通过 fullText(id:) 读取，避免一次性载入大字段
            item.contentText = item.contentPreview ?? ""
            item.originalText = nil
            out.append(item)
        }
        return out
    }

    func fullText(id: String) throws -> String {
        let s = try database.statement("SELECT content_text FROM clipboard_items_raw WHERE id = ?")
        s.bind(1, id)
        if try s.step() { return s.string(0) ?? "" }
        return ""
    }

    func pinnedCount() throws -> Int {
        let s = try database.statement("SELECT COUNT(*) FROM clipboard_items_raw WHERE pin_order IS NOT NULL AND deleted_at IS NULL")
        return try s.step() ? (s.int(0) ?? 0) : 0
    }

    func setPinned(id: String, pinned: Bool, limit: Int = 20) throws -> ClipItem {
        lock.lock(); defer { lock.unlock() }
        let now = Date().timeIntervalSince1970
        if pinned {
            let count = try pinnedCount()
            if count >= limit { throw StoreError.pinLimitReached(limit) }
            let s = try database.statement("UPDATE clipboard_items_raw SET pin_order = (SELECT COALESCE(MAX(pin_order), 0) + 1 FROM clipboard_items_raw WHERE pin_order IS NOT NULL), updated_at = ?, deleted_at = NULL WHERE id = ?")
            s.bind(1, now); s.bind(2, id)
            _ = try s.step()
        } else {
            let s = try database.statement("UPDATE clipboard_items_raw SET pin_order = NULL, custom_title = NULL, updated_at = ? WHERE id = ?")
            s.bind(1, now); s.bind(2, id)
            _ = try s.step()
        }
        guard let item = try item(id: id) else { throw StoreError.notFound }
        return item
    }

    func setCustomTitle(id: String, title: String?) throws -> ClipItem {
        lock.lock(); defer { lock.unlock() }
        guard let existing = try item(id: id) else { throw StoreError.notFound }
        if existing.pinOrder == nil { throw StoreError.notPinned }
        let now = Date().timeIntervalSince1970
        let clean = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let value: String? = (clean?.isEmpty ?? true) ? nil : clean
        let s = try database.statement("UPDATE clipboard_items_raw SET custom_title = ?, updated_at = ? WHERE id = ?")
        s.bind(1, value); s.bind(2, now); s.bind(3, id)
        _ = try s.step()
        try indexFTS(rowid: existing.rowid, title: existing.title, url: existing.url, ocrText: existing.ocrText, customTitle: value, contentText: existing.contentText)
        return try item(id: id)!
    }

    func touch(id: String) throws {
        let now = Date().timeIntervalSince1970
        let gen = try currentGeneration()
        let s = try database.statement("UPDATE clipboard_items_raw SET last_used_at = ?, updated_at = ?, generation = ? WHERE id = ?")
        s.bind(1, now); s.bind(2, now); s.bind(3, gen); s.bind(4, id)
        _ = try s.step()
    }

    func softDelete(id: String) throws {
        let now = Date().timeIntervalSince1970
        let s = try database.statement("UPDATE clipboard_items_raw SET deleted_at = ?, updated_at = ? WHERE id = ?")
        s.bind(1, now); s.bind(2, now); s.bind(3, id)
        _ = try s.step()
    }

    func updateURLMetadata(id: String, title: String?, description: String?, faviconPath: String?) throws {
        guard let existing = try item(id: id) else { return }
        let now = Date().timeIntervalSince1970
        let newTitle = (title?.isEmpty == false) ? title! : existing.title
        let s = try database.statement("""
        UPDATE clipboard_items_raw
        SET title = COALESCE(NULLIF(?, ''), title),
            url_description = COALESCE(?, url_description),
            favicon_path = COALESCE(?, favicon_path),
            updated_at = ?
        WHERE id = ?
        """)
        s.bind(1, title); s.bind(2, description); s.bind(3, faviconPath); s.bind(4, now); s.bind(5, id)
        _ = try s.step()
        try indexFTS(rowid: existing.rowid, title: newTitle, url: existing.url, ocrText: existing.ocrText, customTitle: existing.customTitle, contentText: existing.contentText)
    }

    func updateOCR(id: String, text: String) throws {
        guard let existing = try item(id: id) else { return }
        let now = Date().timeIntervalSince1970
        let s = try database.statement("UPDATE clipboard_items_raw SET ocr_text = ?, updated_at = ? WHERE id = ?")
        s.bind(1, text); s.bind(2, now); s.bind(3, id)
        _ = try s.step()
        try indexFTS(rowid: existing.rowid, title: existing.title, url: existing.url, ocrText: text, customTitle: existing.customTitle, contentText: existing.contentText)
    }

    // MARK: - 清空历史（generation 方案）

    func clearHistory() throws {
        lock.lock(); defer { lock.unlock() }
        try database.exec("UPDATE history_state SET generation = generation + 1 WHERE id = 1")
        // 未ピンの古い世代与已软删除的行做物理清理
        let old = try database.statement("SELECT rowid FROM clipboard_items_raw WHERE pin_order IS NULL AND (deleted_at IS NOT NULL OR generation < (SELECT generation FROM history_state WHERE id = 1))")
        var rowids: [Int] = []
        while try old.step() { rowids.append(old.int(0) ?? 0) }
        for r in rowids {
            let f = try database.statement("DELETE FROM item_fts WHERE rowid = ?"); f.bind(1, r); _ = try f.step()
            let d = try database.statement("DELETE FROM clipboard_items_raw WHERE rowid = ?"); d.bind(1, r); _ = try d.step()
        }
    }

    /// 保留期清理：settings 里的天数（0 = 永久），以及最大未置顶条数。
    func purgeExpired(itemRetentionDays: Int, imageRetentionDays: Int, maxItems: Int) throws {
        lock.lock(); defer { lock.unlock() }
        let now = Date().timeIntervalSince1970
        func cutoff(_ days: Int) -> Double? { days > 0 ? now - Double(days) * 86400 : nil }
        if let c = cutoff(itemRetentionDays) {
            let s = try database.statement("SELECT rowid FROM clipboard_items_raw WHERE pin_order IS NULL AND deleted_at IS NULL AND last_used_at < ? AND kind != 'image'")
            s.bind(1, c)
            var rowids: [Int] = []
            while try s.step() { rowids.append(s.int(0) ?? 0) }
            try purge(rowids: rowids)
        }
        if let c = cutoff(imageRetentionDays) {
            let s = try database.statement("SELECT rowid FROM clipboard_items_raw WHERE pin_order IS NULL AND deleted_at IS NULL AND last_used_at < ? AND kind = 'image'")
            s.bind(1, c)
            var rowids: [Int] = []
            while try s.step() { rowids.append(s.int(0) ?? 0) }
            try purge(rowids: rowids)
        }
        if maxItems > 0 {
            let s = try database.statement("""
            SELECT rowid FROM clipboard_items_raw
            WHERE pin_order IS NULL AND deleted_at IS NULL
            ORDER BY last_used_at DESC, rowid DESC
            LIMIT -1 OFFSET ?
            """)
            s.bind(1, maxItems)
            var rowids: [Int] = []
            while try s.step() { rowids.append(s.int(0) ?? 0) }
            try purge(rowids: rowids)
        }
    }

    private func purge(rowids: [Int]) throws {
        for r in rowids {
            let f = try database.statement("DELETE FROM item_fts WHERE rowid = ?"); f.bind(1, r); _ = try f.step()
            let d = try database.statement("DELETE FROM clipboard_items_raw WHERE rowid = ?"); d.bind(1, r); _ = try d.step()
        }
    }

    // MARK: - 临时历史（Temporary History）

    func beginTemporaryHistory() throws -> Int {
        lock.lock(); defer { lock.unlock() }
        let saved = try currentGeneration()
        try database.exec("UPDATE history_state SET generation = generation + 1 WHERE id = 1")
        return saved
    }

    func endTemporaryHistory(restoreTo savedGeneration: Int) throws {
        lock.lock(); defer { lock.unlock() }
        let tempGen = try currentGeneration()
        // 删除临时世代里新建的未置顶条目
        let q = try database.statement("SELECT rowid FROM clipboard_items_raw WHERE generation = ? AND pin_order IS NULL")
        q.bind(1, tempGen)
        var rowids: [Int] = []
        while try q.step() { rowids.append(q.int(0) ?? 0) }
        try purge(rowids: rowids)
        let upd = try database.statement("UPDATE history_state SET generation = ? WHERE id = 1")
        upd.bind(1, savedGeneration)
        _ = try upd.step()
    }

    // MARK: - 统计

    func recordStat(bundleID: String, appName: String, panelOpen: Bool = false, pasted: Bool = false) throws {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let day = formatter.string(from: Date())
        let ins = try database.statement("INSERT OR IGNORE INTO stat_apps (bundle_id, name) VALUES (?, ?)")
        ins.bind(1, bundleID); ins.bind(2, appName); _ = try ins.step()
        let s = try database.statement("""
        INSERT INTO daily_stats (local_day, bundle_id, panel_opens, pastes) VALUES (?, ?, ?, ?)
        ON CONFLICT(local_day, bundle_id) DO UPDATE SET
            panel_opens = panel_opens + excluded.panel_opens,
            pastes = pastes + excluded.pastes
        """)
        s.bind(1, day); s.bind(2, bundleID); s.bind(3, panelOpen ? 1 : 0); s.bind(4, pasted ? 1 : 0)
        _ = try s.step()
    }

    struct AppStat: Identifiable {
        var bundleID: String
        var name: String
        var count: Int
        var id: String { bundleID }
    }

    func topApps(limit: Int = 8) throws -> [AppStat] {
        let s = try database.statement("""
        SELECT d.bundle_id, COALESCE(a.name, d.bundle_id), SUM(d.pastes + d.panel_opens) AS value
        FROM daily_stats d LEFT JOIN stat_apps a ON a.bundle_id = d.bundle_id
        GROUP BY d.bundle_id ORDER BY value DESC, d.bundle_id LIMIT ?
        """)
        s.bind(1, limit)
        var out: [AppStat] = []
        while try s.step() {
            out.append(AppStat(bundleID: s.string(0) ?? "", name: s.string(1) ?? "", count: s.int(2) ?? 0))
        }
        return out
    }

    func resetStats() throws {
        try database.exec("DELETE FROM daily_stats; DELETE FROM stat_apps;")
    }

    // MARK: - Snippets

    private func readFolder(_ s: Statement) -> SnippetFolder {
        SnippetFolder(
            id: s.string(0) ?? "",
            name: s.string(1) ?? "",
            color: s.string(2) ?? "",
            sortOrder: s.double(3) ?? 0,
            createdAt: Date(timeIntervalSince1970: s.double(4) ?? 0),
            rev: s.string(5) ?? "",
            unknownFields: s.string(6)
        )
    }

    private func readSnippet(_ s: Statement) -> Snippet {
        Snippet(
            id: s.string(0) ?? "",
            kind: s.string(1) ?? "text",
            title: s.string(2) ?? "",
            body: s.string(3) ?? "",
            imageAssetName: s.string(4),
            iconAssetName: s.string(5),
            folderID: s.string(6) ?? "",
            sortOrder: s.double(7) ?? 0,
            createdAt: Date(timeIntervalSince1970: s.double(8) ?? 0),
            rev: s.string(9) ?? "",
            unknownFields: s.string(10)
        )
    }

    func folders() throws -> [SnippetFolder] {
        let s = try database.statement("SELECT id, name, color, sort_order, created_at, rev, unknown_fields FROM folders ORDER BY sort_order, created_at")
        var out: [SnippetFolder] = []
        while try s.step() { out.append(readFolder(s)) }
        return out
    }

    @discardableResult
    func addFolder(name: String, color: String = "blue") throws -> SnippetFolder {
        let id = UUID().uuidString.lowercased()
        let now = Date().timeIntervalSince1970
        let s = try database.statement("INSERT INTO folders (id, name, color, sort_order, created_at, rev, unknown_fields) VALUES (?,?,?,?,?,?,NULL)")
        s.bind(1, id); s.bind(2, name); s.bind(3, color); s.bind(4, Double(try folders().count)); s.bind(5, now); s.bind(6, UUID().uuidString.lowercased())
        _ = try s.step()
        return SnippetFolder(id: id, name: name, color: color, sortOrder: Double(try folders().count - 1), createdAt: Date(), rev: "", unknownFields: nil)
    }

    func renameFolder(id: String, name: String, color: String) throws {
        let s = try database.statement("UPDATE folders SET name = ?, color = ?, rev = ? WHERE id = ?")
        s.bind(1, name); s.bind(2, color); s.bind(3, UUID().uuidString.lowercased()); s.bind(4, id)
        _ = try s.step()
    }

    func deleteFolder(id: String) throws {
        let s = try database.statement("DELETE FROM folders WHERE id = ?")
        s.bind(1, id); _ = try s.step()
        let d = try database.statement("INSERT OR REPLACE INTO library_deletions (kind, id, rev) VALUES ('folder', ?, ?)")
        d.bind(1, id); d.bind(2, UUID().uuidString.lowercased()); _ = try d.step()
    }

    func snippets(folderID: String? = nil) throws -> [Snippet] {
        var sql = "SELECT id, kind, title, body, image_asset_name, icon_asset_name, folder_id, sort_order, created_at, rev, unknown_fields FROM snippets_raw WHERE deleted_at IS NULL"
        if folderID != nil { sql += " AND folder_id = ?" }
        sql += " ORDER BY sort_order, created_at"
        let s = try database.statement(sql)
        if let folderID { s.bind(1, folderID) }
        var out: [Snippet] = []
        while try s.step() { out.append(readSnippet(s)) }
        return out
    }

    @discardableResult
    func addSnippet(folderID: String, title: String, body: String, kind: String = "text", imageAssetName: String? = nil) throws -> Snippet {
        let id = UUID().uuidString.lowercased()
        let now = Date().timeIntervalSince1970
        let rev = UUID().uuidString.lowercased()
        let s = try database.statement("INSERT INTO snippets_raw (id, kind, title, body, image_asset_name, icon_asset_name, folder_id, sort_order, created_at, rev, deleted_at, unknown_fields) VALUES (?,?,?,?,?,NULL,?,?,?,?,NULL,NULL)")
        s.bind(1, id); s.bind(2, kind); s.bind(3, title); s.bind(4, body); s.bind(5, imageAssetName); s.bind(6, folderID); s.bind(7, Double(try snippets(folderID: folderID).count)); s.bind(8, now); s.bind(9, rev)
        _ = try s.step()
        return Snippet(id: id, kind: kind, title: title, body: body, imageAssetName: imageAssetName, iconAssetName: nil, folderID: folderID, sortOrder: Double(try snippets(folderID: folderID).count - 1), createdAt: Date(), rev: rev, unknownFields: nil)
    }

    func updateSnippet(id: String, title: String, body: String) throws {
        let s = try database.statement("UPDATE snippets_raw SET title = ?, body = ?, rev = ? WHERE id = ?")
        s.bind(1, title); s.bind(2, body); s.bind(3, UUID().uuidString.lowercased()); s.bind(4, id)
        _ = try s.step()
    }

    func deleteSnippet(id: String) throws {
        let now = Date().timeIntervalSince1970
        let s = try database.statement("UPDATE snippets_raw SET deleted_at = ?, rev = ? WHERE id = ?")
        s.bind(1, now); s.bind(2, UUID().uuidString.lowercased()); s.bind(3, id)
        _ = try s.step()
        let d = try database.statement("INSERT OR REPLACE INTO library_deletions (kind, id, rev) VALUES ('snippet', ?, ?)")
        d.bind(1, id); d.bind(2, UUID().uuidString.lowercased()); _ = try d.step()
    }

    // MARK: - Snippet 库文件（clippawpaw-library.json，iCloud Drive 兼容格式）

    struct LibraryFile: Codable {
        var format: String
        var version: Int
        var writer: String
        var exportedAt: Double
        var folders: [FolderDTO]
        var snippets: [SnippetDTO]
        var deletions: [DeletionDTO]
    }

    struct FolderDTO: Codable {
        var id: String; var name: String; var color: String
        var sortOrder: Double; var createdAt: Double; var rev: String
    }

    struct SnippetDTO: Codable {
        var id: String; var kind: String; var title: String; var body: String
        var imageAssetName: String?; var iconAssetName: String?
        var folderID: String; var sortOrder: Double; var createdAt: Double
        var rev: String; var deletedAt: Double?
    }

    struct DeletionDTO: Codable { var kind: String; var id: String; var rev: String }

    func exportLibrary() throws -> LibraryFile {
        let fs = try folders()
            .map { FolderDTO(id: $0.id, name: $0.name, color: $0.color, sortOrder: $0.sortOrder, createdAt: $0.createdAt.timeIntervalSince1970, rev: $0.rev) }
        let ss = try snippets()
            .map { SnippetDTO(id: $0.id, kind: $0.kind, title: $0.title, body: $0.body, imageAssetName: $0.imageAssetName, iconAssetName: $0.iconAssetName, folderID: $0.folderID, sortOrder: $0.sortOrder, createdAt: $0.createdAt.timeIntervalSince1970, rev: $0.rev, deletedAt: nil) }
        let ds = try database.statement("SELECT kind, id, rev FROM library_deletions")
        var dels: [DeletionDTO] = []
        while try ds.step() { dels.append(DeletionDTO(kind: ds.string(0) ?? "", id: ds.string(1) ?? "", rev: ds.string(2) ?? "")) }
        return LibraryFile(format: "clippawpaw-snippet-library", version: 1, writer: "ClipPawPaw", exportedAt: Date().timeIntervalSince1970, folders: fs, snippets: ss, deletions: dels)
    }

    func writeLibrary(to directory: URL) throws {
        let data = try JSONEncoder().encode(exportLibrary())
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent("clippawpaw-library.json"), options: .atomic)
    }

    func importLibrary(from url: URL) throws -> (folders: Int, snippets: Int) {
        let data = try Data(contentsOf: url)
        guard let file = try? JSONDecoder().decode(LibraryFile.self, from: data) else {
            throw SnippetLibraryIOError.badFormat
        }
        guard file.format == "clippawpaw-snippet-library" else { throw SnippetLibraryIOError.badFormat }
        guard file.version <= 1 else { throw SnippetLibraryIOError.unsupportedVersion }
        var folderCount = 0
        var snippetCount = 0
        for f in file.folders {
            let exists = try database.statement("SELECT 1 FROM folders WHERE id = ?")
            exists.bind(1, f.id)
            if try exists.step() {
                let u = try database.statement("UPDATE folders SET name = ?, color = ?, sort_order = ?, rev = ? WHERE id = ?")
                u.bind(1, f.name); u.bind(2, f.color); u.bind(3, f.sortOrder); u.bind(4, f.rev); u.bind(5, f.id); _ = try u.step()
            } else {
                let i = try database.statement("INSERT INTO folders (id, name, color, sort_order, created_at, rev, unknown_fields) VALUES (?,?,?,?,?,?,NULL)")
                i.bind(1, f.id); i.bind(2, f.name); i.bind(3, f.color); i.bind(4, f.sortOrder); i.bind(5, f.createdAt); i.bind(6, f.rev); _ = try i.step()
                folderCount += 1
            }
        }
        for s in file.snippets {
            let exists = try database.statement("SELECT 1 FROM snippets_raw WHERE id = ?")
            exists.bind(1, s.id)
            if try exists.step() {
                let u = try database.statement("UPDATE snippets_raw SET kind = ?, title = ?, body = ?, image_asset_name = ?, icon_asset_name = ?, folder_id = ?, sort_order = ?, rev = ?, deleted_at = ? WHERE id = ?")
                u.bind(1, s.kind); u.bind(2, s.title); u.bind(3, s.body); u.bind(4, s.imageAssetName); u.bind(5, s.iconAssetName); u.bind(6, s.folderID); u.bind(7, s.sortOrder); u.bind(8, s.rev); u.bind(9, s.deletedAt); u.bind(10, s.id); _ = try u.step()
            } else {
                let i = try database.statement("INSERT INTO snippets_raw (id, kind, title, body, image_asset_name, icon_asset_name, folder_id, sort_order, created_at, rev, deleted_at, unknown_fields) VALUES (?,?,?,?,?,?,?,?,?,?,?,NULL)")
                i.bind(1, s.id); i.bind(2, s.kind); i.bind(3, s.title); i.bind(4, s.body); i.bind(5, s.imageAssetName); i.bind(6, s.iconAssetName); i.bind(7, s.folderID); i.bind(8, s.sortOrder); i.bind(9, s.createdAt); i.bind(10, s.rev); i.bind(11, s.deletedAt); _ = try i.step()
                snippetCount += 1
            }
        }
        for d in file.deletions {
            let i = try database.statement("INSERT OR REPLACE INTO library_deletions (kind, id, rev) VALUES (?,?,?)")
            i.bind(1, d.kind); i.bind(2, d.id); i.bind(3, d.rev); _ = try i.step()
        }
        return (folderCount, snippetCount)
    }

    // MARK: - 统计图表 / 搜索索引重建 / 片段排序

    struct DailyStat: Identifiable {
        var day: String
        var count: Int
        var id: String { day }
    }

    func dailyStats(days: Int = 7) throws -> [DailyStat] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let calendar = Calendar.current
        var keys: [String] = []
        for offset in stride(from: days - 1, through: 0, by: -1) {
            let date = calendar.date(byAdding: .day, value: -offset, to: Date()) ?? Date()
            keys.append(formatter.string(from: date))
        }
        let s = try database.statement("SELECT local_day, SUM(pastes + panel_opens) FROM daily_stats GROUP BY local_day")
        var map: [String: Int] = [:]
        while try s.step() {
            if let day = s.string(0) { map[day] = s.int(1) ?? 0 }
        }
        return keys.map { DailyStat(day: $0, count: map[$0] ?? 0) }
    }

    /// 批量重建 FTS 索引（清空后按 rowid 分批重新索引入库）。
    @discardableResult
    func rebuildSearchIndex() throws -> Int {
        lock.lock(); defer { lock.unlock() }
        try database.exec("BEGIN IMMEDIATE")
        do {
            try database.exec("DELETE FROM item_fts")
            let select = try database.statement("SELECT rowid, title, url, ocr_text, custom_title, content_text FROM clipboard_items_raw WHERE deleted_at IS NULL ORDER BY rowid")
            var pending: [(Int, String, String, String, String, String)] = []
            var count = 0
            while try select.step() {
                pending.append((select.int(0) ?? 0, select.string(1) ?? "", select.string(2) ?? "", select.string(3) ?? "", select.string(4) ?? "", select.string(5) ?? ""))
                if pending.count >= 400 {
                    try insertFTSEntries(pending)
                    count += pending.count
                    pending.removeAll(keepingCapacity: true)
                }
            }
            if !pending.isEmpty {
                try insertFTSEntries(pending)
                count += pending.count
            }
            try database.exec("COMMIT")
            return count
        } catch {
            try? database.exec("ROLLBACK")
            throw error
        }
    }

    private func insertFTSEntries(_ entries: [(Int, String, String, String, String, String)]) throws {
        let ins = try database.statement("INSERT INTO item_fts (rowid, title, url, ocr_text, custom_title, content_text) VALUES (?,?,?,?,?,?)")
        for e in entries {
            ins.reset()
            ins.bind(1, Int64(e.0))
            ins.bind(2, e.1)
            ins.bind(3, e.2)
            ins.bind(4, e.3)
            ins.bind(5, e.4)
            ins.bind(6, e.5)
            _ = try ins.step()
        }
    }

    func reorderSnippets(folderID: String, ids: [String]) throws {
        for (index, id) in ids.enumerated() {
            let st = try database.statement("UPDATE snippets_raw SET sort_order = ? WHERE id = ?")
            st.bind(1, Double(index)); st.bind(2, id)
            _ = try st.step()
        }
    }

    /// 在文件夹内上移/下移片段（交换 sort_order）。
    func moveSnippet(id: String, folderID: String, up: Bool) throws {
        var list = try snippets(folderID: folderID)
        guard let idx = list.firstIndex(where: { $0.id == id }) else { return }
        let target = up ? idx - 1 : idx + 1
        guard target >= 0, target < list.count else { return }
        list.swapAt(idx, target)
        for (i, item) in list.enumerated() {
            let s = try database.statement("UPDATE snippets_raw SET sort_order = ? WHERE id = ?")
            s.bind(1, Double(i)); s.bind(2, item.id)
            _ = try s.step()
        }
    }
}
