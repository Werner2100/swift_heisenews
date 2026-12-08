import Foundation

/// Domain errors thrown by `HeiseNewsCore` services.
public enum HeiseNewsError: LocalizedError, Sendable {
  case invalidTimestamp(articleID: Int, rawValue: String)
  case noJSONFilesFound(URL)
  case databaseDirectoryUnavailable
  case sqliteError(code: Int32, message: String)
  case articleNotFound(id: Int)

  public var errorDescription: String? {
    switch self {
    case .invalidTimestamp(let articleID, let rawValue):
      return "Article \(articleID) has an invalid ISO 8601 timestamp: \"\(rawValue)\"."
    case .noJSONFilesFound(let url):
      return "No .json files were found at \(url.path)."
    case .databaseDirectoryUnavailable:
      return "Could not locate or create the Application Support directory for HeiseNews."
    case .sqliteError(let code, let message):
      return "Full-text search index error (SQLite \(code)): \(message)"
    case .articleNotFound(let id):
      return "Article #\(id) could not be found in the database."
    }
  }
}
