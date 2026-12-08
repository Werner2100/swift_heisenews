import Foundation
import OSLog
import SwiftData

/// Configures and provides the SwiftData `ModelContainer` and storage URLs for HeiseNews.
public enum AppDatabase {
  private static let logger = Logger(subsystem: "de.heisenews.app", category: "Database")

  /// Default directory under `~/Library/Application Support/HeiseNews`.
  public static func defaultStorageDirectory() throws -> URL {
    guard
      let appSupport = FileManager.default.urls(
        for: .applicationSupportDirectory,
        in: .userDomainMask
      ).first
    else {
      throw HeiseNewsError.databaseDirectoryUnavailable
    }
    let dir = appSupport.appendingPathComponent("HeiseNews", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  /// Creates a persistent SwiftData `ModelContainer` stored in `directory`.
  public static func makePersistentContainer(in directory: URL) throws -> ModelContainer {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let storeURL = directory.appendingPathComponent("HeiseNews.store")
    let schema = Schema([Article.self])
    let configuration = ModelConfiguration(
      "HeiseNews",
      schema: schema,
      url: storeURL,
      allowsSave: true
    )
    logger.info("Opening SwiftData store at \(storeURL.path, privacy: .public)")
    return try ModelContainer(for: schema, configurations: [configuration])
  }

  /// Creates an in-memory SwiftData `ModelContainer` for unit tests and previews.
  public static func makeInMemoryContainer() throws -> ModelContainer {
    let schema = Schema([Article.self])
    let configuration = ModelConfiguration(
      "HeiseNewsInMemory",
      schema: schema,
      isStoredInMemoryOnly: true
    )
    return try ModelContainer(for: schema, configurations: [configuration])
  }

  /// Returns the companion SQLite FTS5 index file URL inside `directory`.
  public static func ftsIndexURL(in directory: URL) -> URL {
    directory.appendingPathComponent("HeiseNewsSearch.sqlite")
  }
}
