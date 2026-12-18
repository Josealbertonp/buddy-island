import Foundation
import SQLite3

public enum SQLValue: Sendable, Hashable {
    case null
    case int(Int64)
    case double(Double)
    case text(String)

    public var string: String? { if case .text(let s) = self { s } else { nil } }
    public var double: Double? {
        switch self { case .double(let d): d; case .int(let i): Double(i); default: nil }
    }
    public var int: Int64? {
        switch self { case .int(let i): i; case .double(let d): Int64(d); default: nil }
    }
}

public typealias SQLRow = [String: SQLValue]

public enum DatabaseError: Error, CustomStringConvertible {
    case open(String), prepare(String), step(String)
    public var description: String {
        switch self { case .open(let m): "open: \(m)"; case .prepare(let m): "prepare: \(m)"; case .step(let m): "step: \(m)" }
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Thin, actor-isolated SQLite wrapper. All access is serialized by the actor.
public actor Database {
    nonisolated(unsafe) private var handle: OpaquePointer?
    public let path: String

    public static let schemaVersion = 1

    public init(path: String) throws {
        self.path = path
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK else {
            let msg = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            sqlite3_close(db)
            throw DatabaseError.open(msg)
        }
        handle = db
        sqlite3_busy_timeout(db, 3000)
    }

    deinit { sqlite3_close(handle) }

    /// In-memory database for tests.
    public static func inMemory() throws -> Database { try Database(path: ":memory:") }

    public func migrate() throws {
        try execute("PRAGMA journal_mode=WAL;")
        try execute("PRAGMA foreign_keys=ON;")
        try execute("CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT)")
        let current = try query("SELECT value FROM meta WHERE key='schema_version'").first?["value"]?.string.flatMap(Int.init) ?? 0
        if current < 1 {
            try transaction {
                try execute("""
                CREATE TABLE IF NOT EXISTS accounts (
                    id TEXT PRIMARY KEY, json TEXT NOT NULL, sort_order INTEGER NOT NULL DEFAULT 0)
                """)
                try execute("""
                CREATE TABLE IF NOT EXISTS usage_samples (
                    id INTEGER PRIMARY KEY AUTOINCREMENT, account_id TEXT NOT NULL, window TEXT NOT NULL,
                    utilization REAL NOT NULL, resets_at REAL, fetched_at REAL NOT NULL)
                """)
                try execute("CREATE INDEX IF NOT EXISTS idx_usage_acct_time ON usage_samples(account_id, fetched_at)")
                try execute("""
                CREATE TABLE IF NOT EXISTS resets (
                    id INTEGER PRIMARY KEY AUTOINCREMENT, account_id TEXT NOT NULL, window TEXT NOT NULL,
                    reset_at REAL NOT NULL, peak_utilization REAL NOT NULL, recorded_at REAL NOT NULL,
                    UNIQUE(account_id, window, reset_at))
                """)
                try execute("""
                CREATE TABLE IF NOT EXISTS events (
                    id TEXT PRIMARY KEY, account_id TEXT NOT NULL, kind TEXT NOT NULL, dedup_key TEXT NOT NULL,
                    title TEXT NOT NULL, message TEXT NOT NULL, created_at REAL NOT NULL)
                """)
                try execute("CREATE INDEX IF NOT EXISTS idx_events_time ON events(created_at)")
                try execute("""
                CREATE TABLE IF NOT EXISTS api_usage (
                    account_id TEXT NOT NULL, day REAL NOT NULL, input_tokens INTEGER, output_tokens INTEGER,
                    cache_read_tokens INTEGER, cache_write_tokens INTEGER, cost_usd REAL,
                    PRIMARY KEY(account_id, day))
                """)
                try execute("CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, json TEXT NOT NULL)")
                try execute("INSERT OR REPLACE INTO meta(key, value) VALUES('schema_version', '1')")
            }
        }
    }

    public func transaction(_ body: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try body()
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    public func execute(_ sql: String, _ params: [SQLValue] = []) throws {
        let stmt = try prepare(sql, params)
        defer { sqlite3_finalize(stmt) }
        var rc = sqlite3_step(stmt)
        while rc == SQLITE_ROW { rc = sqlite3_step(stmt) }
        guard rc == SQLITE_DONE else { throw DatabaseError.step(errorMessage) }
    }

    public func query(_ sql: String, _ params: [SQLValue] = []) throws -> [SQLRow] {
        let stmt = try prepare(sql, params)
        defer { sqlite3_finalize(stmt) }
        var rows: [SQLRow] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else { throw DatabaseError.step(errorMessage) }
            var row: SQLRow = [:]
            for i in 0..<sqlite3_column_count(stmt) {
                let name = String(cString: sqlite3_column_name(stmt, i))
                switch sqlite3_column_type(stmt, i) {
                case SQLITE_INTEGER: row[name] = .int(sqlite3_column_int64(stmt, i))
                case SQLITE_FLOAT: row[name] = .double(sqlite3_column_double(stmt, i))
                case SQLITE_TEXT: row[name] = .text(String(cString: sqlite3_column_text(stmt, i)))
                default: row[name] = .null
                }
            }
            rows.append(row)
        }
        return rows
    }

    private var errorMessage: String { handle.map { String(cString: sqlite3_errmsg($0)) } ?? "closed" }

    private func prepare(_ sql: String, _ params: [SQLValue]) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw DatabaseError.prepare(errorMessage)
        }
        for (i, p) in params.enumerated() {
            let idx = Int32(i + 1)
            switch p {
            case .null: sqlite3_bind_null(stmt, idx)
            case .int(let v): sqlite3_bind_int64(stmt, idx, v)
            case .double(let v): sqlite3_bind_double(stmt, idx, v)
            case .text(let v): sqlite3_bind_text(stmt, idx, v, -1, SQLITE_TRANSIENT)
            }
        }
        return stmt
    }
}
