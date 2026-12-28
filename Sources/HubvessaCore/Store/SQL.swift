// A thin layer over the SQLite that comes with macOS.
import Foundation
import SQLite3

public struct HubError: Error, LocalizedError, Equatable, Sendable {
    public let text: String
    public init(_ text: String) { self.text = text }
    public var errorDescription: String? { text }
}

enum Value { case text(String), int(Int), real(Double), null
    static func opt(_ s: String?) -> Value { s.map { .text($0) } ?? .null }
}

struct Line {
    fileprivate let s: OpaquePointer
    func text(_ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }
    func textOrNil(_ i: Int32) -> String? { sqlite3_column_type(s, i) == SQLITE_NULL ? nil : text(i) }
    func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(s, i)) }
    func real(_ i: Int32) -> Double { sqlite3_column_double(s, i) }
    func realOrNil(_ i: Int32) -> Double? { sqlite3_column_type(s, i) == SQLITE_NULL ? nil : real(i) }
}

final class SQL {
    private var db: OpaquePointer?
    /// Asked once a write has the database to itself, so a move never misses a message that was on its way.
    var mayWrite: () throws -> Void = {}
    init(_ path: String, readOnly: Bool = false) throws {
        guard sqlite3_open_v2(path, &db, (readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE) | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else { throw HubError("The message store can't be opened at \(path).") }
        sqlite3_busy_timeout(db, 5000); if readOnly { return }
        try run("PRAGMA journal_mode=WAL"); try run("PRAGMA synchronous=FULL"); try run("PRAGMA foreign_keys=ON")
    }
    deinit { sqlite3_close_v2(db) }
    var changes: Int { Int(sqlite3_changes(db)) }

    @discardableResult func query<T>(_ q: String, _ v: [Value] = [], _ row: (Line) throws -> T) throws -> [T] {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, q, -1, &s, nil) == SQLITE_OK, let s else { throw broken() }
        defer { sqlite3_finalize(s) }
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, x) in v.enumerated() {
            let n = Int32(i + 1)
            switch x { case .text(let t): sqlite3_bind_text(s, n, t, -1, copy); case .int(let k): sqlite3_bind_int64(s, n, Int64(k)); case .real(let d): sqlite3_bind_double(s, n, d); case .null: sqlite3_bind_null(s, n) }
        }
        var out: [T] = []
        while true {
            switch sqlite3_step(s) { case SQLITE_ROW: out.append(try row(Line(s: s))); case SQLITE_DONE: return out; default: throw broken() }
        }
    }
    func run(_ q: String, _ v: [Value] = []) throws { try query(q, v) { _ in } }
    /// Everything inside happens, or none of it.
    func together<T>(_ work: () throws -> T) throws -> T {
        try run("BEGIN IMMEDIATE")
        do { try mayWrite(); let r = try work(); try run("COMMIT"); return r } catch { try? run("ROLLBACK"); throw error }
    }
    private func broken() -> HubError { HubError("The message store reported a problem: \(String(cString: sqlite3_errmsg(db))).") }
}
