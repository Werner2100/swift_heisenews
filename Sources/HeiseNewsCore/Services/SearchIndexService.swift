import Foundation
import OSLog
import SQLite3

/// Lightweight input record for indexing an article in the SQLite FTS5 search index.
public struct SearchIndexEntry: Sendable {
  public let articleID: Int
  public let timestamp: Date
  public let headline: String
  public let lead: String
  public let text: String
  public let topic: String

  public init(
    articleID: Int,
    timestamp: Date,
    headline: String,
    lead: String,
    text: String,
    topic: String
  ) {
    self.articleID = articleID
    self.timestamp = timestamp
    self.headline = headline
    self.lead = lead
    self.text = text
    self.topic = topic
  }
}

/// Paginated search result returned by `SearchIndexService`.
public struct SearchResultPage: Sendable, Equatable {
  public let articleIDs: [Int]
  public let totalCount: Int

  public init(articleIDs: [Int], totalCount: Int) {
    self.articleIDs = articleIDs
    self.totalCount = totalCount
  }
}

/// Thread-safe actor managing a companion SQLite FTS5 full-text search index
/// over `headline`, `lead`, `text`, and `topic`.
public actor SearchIndexService {
  private static let logger = Logger(subsystem: "de.heisenews.app", category: "SearchIndex")
  private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

  // `nonisolated(unsafe)` is needed because `deinit` runs outside actor isolation,
  // which is safe here since `deinit` only executes after all references to this actor are gone.
  nonisolated(unsafe) private var db: OpaquePointer?

  /// Opens or creates a file-backed SQLite FTS5 database at `databaseURL`.
  public init(databaseURL: URL) throws {
    try FileManager.default.createDirectory(
      at: databaseURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    var handle: OpaquePointer?
    let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
    let rc = sqlite3_open_v2(databaseURL.path, &handle, flags, nil)
    guard rc == SQLITE_OK, let openedDB = handle else {
      let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unable to open database"
      if let handle { sqlite3_close(handle) }
      throw HeiseNewsError.sqliteError(code: rc, message: msg)
    }
    self.db = openedDB
    try Self.initializeSchema(db: openedDB)
    Self.logger.info("Opened FTS5 search index at \(databaseURL.path, privacy: .public)")
  }

  /// Creates an in-memory SQLite FTS5 database for unit testing.
  public init(inMemory: Bool = true) throws {
    let path = inMemory ? ":memory:" : ""
    var handle: OpaquePointer?
    let rc = sqlite3_open_v2(
      path,
      &handle,
      SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX,
      nil
    )
    guard rc == SQLITE_OK, let openedDB = handle else {
      let msg =
        handle.flatMap { String(cString: sqlite3_errmsg($0)) }
        ?? "Unable to open in-memory database"
      if let handle { sqlite3_close(handle) }
      throw HeiseNewsError.sqliteError(code: rc, message: msg)
    }
    self.db = openedDB
    try Self.initializeSchema(db: openedDB)
  }

  deinit {
    if let db {
      sqlite3_close(db)
    }
  }

  /// Inserts or updates a batch of articles in the FTS5 index inside a single transaction.
  public func indexBatch(_ entries: [SearchIndexEntry]) throws {
    guard !entries.isEmpty else { return }
    let db = try requireDB()

    // Wrap the entire batch in a single SQLite transaction for dramatically faster bulk writes.
    try execute(db: db, sql: "BEGIN IMMEDIATE;")
    do {
      var deleteFTS: OpaquePointer?
      var insertFTS: OpaquePointer?
      var upsertMeta: OpaquePointer?

      // `defer` guarantees C SQLite statements are always freed, even if an error is thrown.
      defer {
        sqlite3_finalize(deleteFTS)
        sqlite3_finalize(insertFTS)
        sqlite3_finalize(upsertMeta)
      }

      try prepare(db: db, sql: "DELETE FROM article_fts WHERE rowid = ?;", statement: &deleteFTS)
      try prepare(
        db: db,
        sql: "INSERT INTO article_fts(rowid, headline, lead, text, topic) VALUES (?, ?, ?, ?, ?);",
        statement: &insertFTS
      )
      try prepare(
        db: db,
        sql: "INSERT OR REPLACE INTO article_meta(article_id, timestamp) VALUES (?, ?);",
        statement: &upsertMeta
      )

      for entry in entries {
        let rowID = Int64(entry.articleID)

        // Remove any prior FTS entry for this articleID before inserting the updated text.
        sqlite3_reset(deleteFTS)
        sqlite3_bind_int64(deleteFTS, 1, rowID)
        try stepDone(db: db, statement: deleteFTS)

        sqlite3_reset(insertFTS)
        sqlite3_bind_int64(insertFTS, 1, rowID)
        bindText(insertFTS, index: 2, value: entry.headline)
        bindText(insertFTS, index: 3, value: entry.lead)
        bindText(insertFTS, index: 4, value: entry.text)
        bindText(insertFTS, index: 5, value: entry.topic)
        try stepDone(db: db, statement: insertFTS)

        sqlite3_reset(upsertMeta)
        sqlite3_bind_int64(upsertMeta, 1, rowID)
        sqlite3_bind_double(upsertMeta, 2, entry.timestamp.timeIntervalSince1970)
        try stepDone(db: db, statement: upsertMeta)
      }

      try execute(db: db, sql: "COMMIT;")
    } catch {
      _ = sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
      throw error
    }
  }

  /// Searches indexed articles matching all words in `rawQuery` across `headline`, `lead`, `text`, and `topic`,
  /// ordered by publication timestamp descending.
  public func search(query rawQuery: String, offset: Int, limit: Int) throws -> SearchResultPage {
    guard let ftsQuery = Self.buildFTSQuery(from: rawQuery) else {
      return SearchResultPage(articleIDs: [], totalCount: 0)
    }

    let db = try requireDB()

    // 1. Total matching count
    var countStmt: OpaquePointer?
    defer { sqlite3_finalize(countStmt) }
    try prepare(
      db: db,
      sql: "SELECT COUNT(*) FROM article_fts WHERE article_fts MATCH ?;",
      statement: &countStmt
    )
    bindText(countStmt, index: 1, value: ftsQuery)
    var totalCount = 0
    let countStep = sqlite3_step(countStmt)
    if countStep == SQLITE_ROW {
      totalCount = Int(sqlite3_column_int64(countStmt, 0))
    } else if countStep != SQLITE_DONE {
      throw Self.lastError(db: db, code: countStep)
    }

    guard totalCount > 0, offset < totalCount else {
      return SearchResultPage(articleIDs: [], totalCount: totalCount)
    }

    // 2. Paginated article IDs sorted newest-first
    var pageStmt: OpaquePointer?
    defer { sqlite3_finalize(pageStmt) }
    try prepare(
      db: db,
      sql: """
        SELECT m.article_id
        FROM article_fts f
        JOIN article_meta m ON m.article_id = f.rowid
        WHERE article_fts MATCH ?
        ORDER BY m.timestamp DESC, m.article_id DESC
        LIMIT ? OFFSET ?;
        """,
      statement: &pageStmt
    )
    bindText(pageStmt, index: 1, value: ftsQuery)
    sqlite3_bind_int64(pageStmt, 2, Int64(limit))
    sqlite3_bind_int64(pageStmt, 3, Int64(offset))

    var ids: [Int] = []
    ids.reserveCapacity(min(limit, totalCount - offset))
    while true {
      let rc = sqlite3_step(pageStmt)
      if rc == SQLITE_ROW {
        ids.append(Int(sqlite3_column_int64(pageStmt, 0)))
      } else if rc == SQLITE_DONE {
        break
      } else {
        throw Self.lastError(db: db, code: rc)
      }
    }

    return SearchResultPage(articleIDs: ids, totalCount: totalCount)
  }

  /// Returns the total number of articles currently stored in the search index.
  public func indexedCount() throws -> Int {
    let db = try requireDB()
    var stmt: OpaquePointer?
    defer { sqlite3_finalize(stmt) }
    try prepare(db: db, sql: "SELECT COUNT(*) FROM article_meta;", statement: &stmt)
    let rc = sqlite3_step(stmt)
    if rc == SQLITE_ROW {
      return Int(sqlite3_column_int64(stmt, 0))
    }
    throw Self.lastError(db: db, code: rc)
  }

  /// Converts user-entered search terms into a safe FTS5 `MATCH` expression where all terms must match.
  public static func buildFTSQuery(from rawQuery: String) -> String? {
    let terms =
      rawQuery
      .split(whereSeparator: \.isWhitespace)
      .map { token -> String in
        // Strip double quotes and standalone FTS operators to avoid syntax errors.
        let cleaned = token.replacingOccurrences(of: "\"", with: "")
        return cleaned
      }
      .filter { !$0.isEmpty }

    guard !terms.isEmpty else { return nil }
    return terms.map { "\"\($0)\"*" }.joined(separator: " ")
  }

  // MARK: - Private SQLite helpers

  private static func initializeSchema(db: OpaquePointer) throws {
    let schemaSQL = """
      PRAGMA journal_mode = WAL;
      PRAGMA synchronous = NORMAL;

      CREATE TABLE IF NOT EXISTS article_meta (
          article_id INTEGER PRIMARY KEY,
          timestamp REAL NOT NULL
      );

      CREATE INDEX IF NOT EXISTS idx_article_meta_timestamp
          ON article_meta(timestamp DESC, article_id DESC);

      CREATE VIRTUAL TABLE IF NOT EXISTS article_fts USING fts5(
          headline,
          lead,
          text,
          topic,
          tokenize='unicode61 remove_diacritics 2'
      );
      """
    var errMsg: UnsafeMutablePointer<CChar>?
    let rc = sqlite3_exec(db, schemaSQL, nil, nil, &errMsg)
    if rc != SQLITE_OK {
      let message = errMsg.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(db))
      sqlite3_free(errMsg)
      throw HeiseNewsError.sqliteError(code: rc, message: message)
    }
  }

  private func requireDB() throws -> OpaquePointer {
    guard let db else {
      throw HeiseNewsError.sqliteError(
        code: SQLITE_MISUSE, message: "Database connection is closed.")
    }
    return db
  }

  private func execute(db: OpaquePointer, sql: String) throws {
    var errMsg: UnsafeMutablePointer<CChar>?
    let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
    if rc != SQLITE_OK {
      let message = errMsg.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(db))
      sqlite3_free(errMsg)
      throw HeiseNewsError.sqliteError(code: rc, message: message)
    }
  }

  private func prepare(db: OpaquePointer, sql: String, statement: inout OpaquePointer?) throws {
    let rc = sqlite3_prepare_v2(db, sql, -1, &statement, nil)
    if rc != SQLITE_OK {
      throw Self.lastError(db: db, code: rc)
    }
  }

  private func stepDone(db: OpaquePointer, statement: OpaquePointer?) throws {
    let rc = sqlite3_step(statement)
    if rc != SQLITE_DONE {
      throw Self.lastError(db: db, code: rc)
    }
  }

  private func bindText(_ statement: OpaquePointer?, index: Int32, value: String) {
    sqlite3_bind_text(statement, index, value, -1, Self.sqliteTransient)
  }

  private static func lastError(db: OpaquePointer, code: Int32) -> HeiseNewsError {
    let message = String(cString: sqlite3_errmsg(db))
    return HeiseNewsError.sqliteError(code: code, message: message)
  }
}
