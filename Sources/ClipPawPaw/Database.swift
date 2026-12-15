import Foundation
import SQLite3

enum DBError: Error, LocalizedError {
    case open(String)
    case exec(String)
    case prepare(String)
    case bind(String)

    var errorDescription: String? {
        switch self {
        case .open(let m): return "打开数据库失败: \(m)"
        case .exec(let m): return "执行 SQL 失败: \(m)"
        case .prepare(let m): return "准备语句失败: \(m)"
        case .bind(let m): return "绑定参数失败: \(m)"
        }
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

final class Statement {
    private let stmt: OpaquePointer
    private let db: OpaquePointer

    init(db: OpaquePointer, sql: String) throws {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else {
            throw DBError.prepare(String(cString: sqlite3_errmsg(db)))
        }
        self.stmt = s
        self.db = db
    }

    deinit { sqlite3_finalize(stmt) }

    func bind(_ index: Int32, _ value: String?) {
        if let value {
            sqlite3_bind_text(stmt, index, value, -1, SQLITE_TRANSIENT)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    func bind(_ index: Int32, _ value: Int?) {
        if let value { sqlite3_bind_int64(stmt, index, Int64(value)) }
        else { sqlite3_bind_null(stmt, index) }
    }

    func bind(_ index: Int32, _ value: Int64?) {
        if let value { sqlite3_bind_int64(stmt, index, value) }
        else { sqlite3_bind_null(stmt, index) }
    }

    func bind(_ index: Int32, _ value: Double?) {
        if let value { sqlite3_bind_double(stmt, index, value) }
        else { sqlite3_bind_null(stmt, index) }
    }

    func bind(_ index: Int32, _ value: Data?) {
        if let value {
            _ = value.withUnsafeBytes { raw in
                sqlite3_bind_blob(stmt, index, raw.baseAddress, Int32(raw.count), SQLITE_TRANSIENT)
            }
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    func step() throws -> Bool {
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_ROW { return true }
        if rc == SQLITE_DONE { return false }
        throw DBError.exec(String(cString: sqlite3_errmsg(db)))
    }

    func reset() { sqlite3_reset(stmt) }

    func string(_ col: Int32) -> String? {
        guard let c = sqlite3_column_text(stmt, col) else { return nil }
        return String(cString: c)
    }

    func int(_ col: Int32) -> Int? {
        if sqlite3_column_type(stmt, col) == SQLITE_NULL { return nil }
        return Int(sqlite3_column_int64(stmt, col))
    }

    func double(_ col: Int32) -> Double? {
        if sqlite3_column_type(stmt, col) == SQLITE_NULL { return nil }
        return sqlite3_column_double(stmt, col)
    }

    func data(_ col: Int32) -> Data? {
        guard let p = sqlite3_column_blob(stmt, col) else { return nil }
        let n = Int(sqlite3_column_bytes(stmt, col))
        return Data(bytes: p, count: n)
    }
}

final class Database {
    private let db: OpaquePointer
    let path: String
    private let lock = NSRecursiveLock()

    init(path: String) throws {
        self.path = path
        try FileManager.default.createDirectory(
            at: URL(fileURLWithPath: path).deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(path, &handle, flags, nil) != SQLITE_OK {
            let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            throw DBError.open(msg)
        }
        guard let handle else { throw DBError.open("nil handle") }
        self.db = handle
        try exec("PRAGMA journal_mode = WAL;")
        try exec("PRAGMA synchronous = NORMAL;")
        try exec("PRAGMA foreign_keys = ON;")
        try exec("PRAGMA auto_vacuum = INCREMENTAL;")
        try exec("PRAGMA cache_size = -8000;")
        try exec("PRAGMA temp_store = MEMORY;")
        try exec("PRAGMA mmap_size = 134217728;")
        try migrate()
    }

    deinit { sqlite3_close(db) }

    func exec(_ sql: String) throws {
        lock.lock(); defer { lock.unlock() }
        var err: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &err) != SQLITE_OK {
            let msg = err.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(err)
            throw DBError.exec(msg)
        }
    }

    func statement(_ sql: String) throws -> Statement {
        lock.lock(); defer { lock.unlock() }
        return try Statement(db: db, sql: sql)
    }

    func lastInsertRowID() -> Int64 { sqlite3_last_insert_rowid(db) }

    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() }
        return try body()
    }

    // MARK: - Schema

    private func migrate() throws {
        try exec("""
        CREATE TABLE IF NOT EXISTS grdb_migrations (identifier TEXT NOT NULL PRIMARY KEY);

        CREATE TABLE IF NOT EXISTS clipboard_items_raw (
            rowid INTEGER PRIMARY KEY,
            id TEXT NOT NULL UNIQUE,
            kind TEXT NOT NULL CHECK (kind IN ('text', 'url', 'image', 'color', 'file')),
            content_hash TEXT NOT NULL,
            title TEXT NOT NULL,
            custom_title TEXT CHECK (custom_title IS NULL OR pin_order IS NOT NULL),
            url TEXT,
            url_description TEXT,
            favicon_path TEXT,
            image_path TEXT,
            thumbnail_path TEXT,
            has_image_bundle INTEGER NOT NULL DEFAULT 0,
            image_width INTEGER,
            image_height INTEGER,
            image_byte_count INTEGER,
            source_app_name TEXT NOT NULL,
            source_bundle_id TEXT NOT NULL,
            char_count INTEGER NOT NULL,
            original_is_truncated INTEGER NOT NULL,
            created_at REAL NOT NULL,
            last_used_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            pin_order INTEGER,
            generation INTEGER NOT NULL,
            deleted_at REAL,
            content_preview TEXT,
            original_preview TEXT CHECK ((original_preview IS NULL) = (original_text IS NULL)),
            ocr_text TEXT,
            file_paths TEXT CHECK ((kind = 'file') = (file_paths IS NOT NULL)),
            content_text TEXT NOT NULL,
            original_text TEXT,
            is_concealed INTEGER NOT NULL DEFAULT 0
        );

        CREATE INDEX IF NOT EXISTS idx_items_history ON clipboard_items_raw(generation, last_used_at)
            WHERE deleted_at IS NULL AND pin_order IS NULL;
        CREATE INDEX IF NOT EXISTS idx_items_kind ON clipboard_items_raw(kind, generation, last_used_at)
            WHERE deleted_at IS NULL AND pin_order IS NULL;
        CREATE INDEX IF NOT EXISTS idx_items_pinned ON clipboard_items_raw(pin_order) WHERE pin_order IS NOT NULL;
        CREATE INDEX IF NOT EXISTS idx_items_content_hash ON clipboard_items_raw(content_hash);
        CREATE INDEX IF NOT EXISTS idx_items_deleted_at ON clipboard_items_raw(deleted_at) WHERE deleted_at IS NOT NULL;

        CREATE TABLE IF NOT EXISTS item_rich_text (
            item_id TEXT PRIMARY KEY REFERENCES clipboard_items_raw(id) ON DELETE CASCADE,
            rtf_data BLOB,
            html_data BLOB
        );

        CREATE TABLE IF NOT EXISTS folders (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            color TEXT NOT NULL,
            sort_order REAL NOT NULL DEFAULT 0,
            created_at REAL NOT NULL,
            rev TEXT NOT NULL,
            unknown_fields TEXT
        );

        CREATE TABLE IF NOT EXISTS snippets_raw (
            id TEXT PRIMARY KEY,
            kind TEXT NOT NULL CHECK (kind IN ('text', 'image')),
            title TEXT NOT NULL,
            body TEXT NOT NULL,
            image_asset_name TEXT,
            icon_asset_name TEXT,
            folder_id TEXT NOT NULL,
            sort_order REAL NOT NULL DEFAULT 0,
            created_at REAL NOT NULL,
            rev TEXT NOT NULL,
            deleted_at REAL,
            unknown_fields TEXT,
            FOREIGN KEY(folder_id) REFERENCES folders(id) ON DELETE CASCADE,
            CHECK (
                (kind = 'text' AND image_asset_name IS NULL)
                OR
                (kind = 'image' AND body = '' AND image_asset_name IS NOT NULL)
            )
        );
        CREATE INDEX IF NOT EXISTS idx_snippets_folder ON snippets_raw(folder_id);
        CREATE INDEX IF NOT EXISTS idx_snippets_deleted_at ON snippets_raw(deleted_at) WHERE deleted_at IS NOT NULL;

        CREATE TABLE IF NOT EXISTS library_deletions (
            kind TEXT NOT NULL CHECK (kind IN ('folder', 'snippet')),
            id TEXT NOT NULL,
            rev TEXT NOT NULL,
            PRIMARY KEY (kind, id)
        );

        CREATE TABLE IF NOT EXISTS history_state (
            id INTEGER PRIMARY KEY CHECK (id = 1),
            generation INTEGER NOT NULL
        );
        INSERT OR IGNORE INTO history_state (id, generation) VALUES (1, 0);

        CREATE VIEW IF NOT EXISTS clipboard_items AS
            SELECT * FROM clipboard_items_raw
            WHERE deleted_at IS NULL
                AND (pin_order IS NOT NULL OR generation = (SELECT generation FROM history_state WHERE id = 1));
        CREATE VIEW IF NOT EXISTS clipboard_items_with_pending AS
            SELECT * FROM clipboard_items_raw
            WHERE pin_order IS NOT NULL OR generation = (SELECT generation FROM history_state WHERE id = 1);
        CREATE VIEW IF NOT EXISTS snippets AS
            SELECT * FROM snippets_raw WHERE deleted_at IS NULL;

        CREATE TABLE IF NOT EXISTS search_index_meta (
            id INTEGER PRIMARY KEY CHECK (id = 1),
            normalization_version INTEGER NOT NULL,
            rebuild_cursor INTEGER
        );
        INSERT OR IGNORE INTO search_index_meta (id, normalization_version, rebuild_cursor) VALUES (1, 1, NULL);

        CREATE TABLE IF NOT EXISTS daily_stats (
            local_day TEXT NOT NULL,
            bundle_id TEXT NOT NULL,
            panel_opens INTEGER NOT NULL DEFAULT 0 CHECK (panel_opens >= 0),
            pastes INTEGER NOT NULL DEFAULT 0 CHECK (pastes >= 0),
            PRIMARY KEY (local_day, bundle_id)
        ) WITHOUT ROWID;

        CREATE TABLE IF NOT EXISTS stat_apps (
            bundle_id TEXT PRIMARY KEY,
            name TEXT NOT NULL
        ) WITHOUT ROWID;

        CREATE VIRTUAL TABLE IF NOT EXISTS item_fts USING fts5(
            title, url, ocr_text, custom_title, content_text,
            tokenize = 'trigram'
        );

        CREATE TABLE IF NOT EXISTS settings_kv (
            key TEXT PRIMARY KEY,
            value TEXT
        ) WITHOUT ROWID;

        INSERT OR IGNORE INTO grdb_migrations (identifier) VALUES ('v1_initial');
        """)
    }
}
