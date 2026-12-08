import Foundation
import OSLog
import SwiftData

/// Live progress snapshot emitted while importing Heise News JSON files.
public struct ImportProgress: Sendable, Equatable {
  public let currentFileName: String
  public let completedFiles: Int
  public let totalFiles: Int
  public let articlesProcessed: Int

  public init(
    currentFileName: String,
    completedFiles: Int,
    totalFiles: Int,
    articlesProcessed: Int
  ) {
    self.currentFileName = currentFileName
    self.completedFiles = completedFiles
    self.totalFiles = totalFiles
    self.articlesProcessed = articlesProcessed
  }

  /// Fraction of files completed (`0.0` to `1.0`).
  public var fileFraction: Double {
    guard totalFiles > 0 else { return 0 }
    return Double(completedFiles) / Double(totalFiles)
  }
}

/// Summary returned when an import operation finishes.
public struct ImportSummary: Sendable, Equatable {
  public let filesProcessed: Int
  public let insertedCount: Int
  public let updatedCount: Int
  public let durationSeconds: TimeInterval

  public init(
    filesProcessed: Int,
    insertedCount: Int,
    updatedCount: Int,
    durationSeconds: TimeInterval
  ) {
    self.filesProcessed = filesProcessed
    self.insertedCount = insertedCount
    self.updatedCount = updatedCount
    self.durationSeconds = durationSeconds
  }

  /// Total articles inserted or updated.
  public var totalArticles: Int {
    insertedCount + updatedCount
  }
}

/// Background SwiftData actor that imports Heise News `.json` files in batches
/// and keeps the companion SQLite FTS5 search index synchronized.
@ModelActor
public actor JSONImportService {
  private static let logger = Logger(subsystem: "de.heisenews.app", category: "JSONImport")

  /// Resolves any mix of `.json` file URLs and directories into a sorted list of `.json` file URLs.
  public static func resolveJSONFiles(from urls: [URL]) throws -> [URL] {
    let fm = FileManager.default
    var discovered: [URL] = []

    for url in urls {
      var isDir: ObjCBool = false
      guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
        continue
      }

      if isDir.boolValue {
        let contents = try fm.contentsOfDirectory(
          at: url,
          includingPropertiesForKeys: [.isRegularFileKey],
          options: [.skipsHiddenFiles]
        )
        let jsons =
          contents
          .filter { $0.pathExtension.lowercased() == "json" }
          .sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
          }
        discovered.append(contentsOf: jsons)
      } else if url.pathExtension.lowercased() == "json" {
        discovered.append(url)
      }
    }

    // Preserve order while removing duplicates.
    var seen = Set<URL>()
    let unique = discovered.filter { seen.insert($0.standardizedFileURL).inserted }
    if unique.isEmpty, let first = urls.first {
      throw HeiseNewsError.noJSONFilesFound(first)
    }
    return unique
  }

  /// Imports all `.json` files resolved from `urls` into SwiftData and updates `searchIndex`.
  public func importURLs(
    _ urls: [URL],
    searchIndex: SearchIndexService,
    batchSize: Int = 1000,
    onProgress: (@Sendable (ImportProgress) -> Void)? = nil
  ) async throws -> ImportSummary {
    let startTime = Date()
    let jsonFiles = try Self.resolveJSONFiles(from: urls)
    let totalFiles = jsonFiles.count

    Self.logger.info("Starting import of \(totalFiles) JSON file(s)")

    var totalInserted = 0
    var totalUpdated = 0
    let decoder = JSONDecoder()

    for (fileIndex, fileURL) in jsonFiles.enumerated() {
      // Cooperatively abort if the user clicked Cancel in the import sheet.
      try Task.checkCancellation()

      let fileName = fileURL.lastPathComponent
      onProgress?(
        ImportProgress(
          currentFileName: fileName,
          completedFiles: fileIndex,
          totalFiles: totalFiles,
          articlesProcessed: totalInserted + totalUpdated
        )
      )

      let rawData = try Data(contentsOf: fileURL)
      let dtos = try decoder.decode([ArticleDTO].self, from: rawData)

      var index = 0
      while index < dtos.count {
        try Task.checkCancellation()

        let upperBound = min(index + batchSize, dtos.count)
        let slice = Array(dtos[index..<upperBound])
        let (inserted, updated) = try await upsertBatch(slice, searchIndex: searchIndex)
        totalInserted += inserted
        totalUpdated += updated
        index = upperBound

        onProgress?(
          ImportProgress(
            currentFileName: fileName,
            completedFiles: fileIndex,
            totalFiles: totalFiles,
            articlesProcessed: totalInserted + totalUpdated
          )
        )
      }

      Self.logger.info("Finished \(fileName, privacy: .public) (\(dtos.count) articles)")
    }

    onProgress?(
      ImportProgress(
        currentFileName: "",
        completedFiles: totalFiles,
        totalFiles: totalFiles,
        articlesProcessed: totalInserted + totalUpdated
      )
    )

    let duration = Date().timeIntervalSince(startTime)
    Self.logger.info(
      "Import complete: \(totalInserted) inserted, \(totalUpdated) updated across \(totalFiles) file(s) in \(duration, format: .fixed(precision: 2))s"
    )

    return ImportSummary(
      filesProcessed: totalFiles,
      insertedCount: totalInserted,
      updatedCount: totalUpdated,
      durationSeconds: duration
    )
  }

  private func upsertBatch(
    _ dtos: [ArticleDTO],
    searchIndex: SearchIndexService
  ) async throws -> (inserted: Int, updated: Int) {
    // Deduplicate within the same batch by articleID (keeping the last occurrence).
    var deduped: [ArticleDTO] = []
    var seenInBatch: [Int: Int] = [:]
    deduped.reserveCapacity(dtos.count)
    for dto in dtos {
      if let existingIdx = seenInBatch[dto.id] {
        deduped[existingIdx] = dto
      } else {
        seenInBatch[dto.id] = deduped.count
        deduped.append(dto)
      }
    }

    let batchIDs = deduped.map(\.id)
    let fetchDescriptor = FetchDescriptor<Article>(
      predicate: #Predicate<Article> { article in
        batchIDs.contains(article.articleID)
      }
    )
    let existingArticles = try modelContext.fetch(fetchDescriptor)
    var existingByID: [Int: Article] = Dictionary(
      uniqueKeysWithValues: existingArticles.map { ($0.articleID, $0) }
    )

    var inserted = 0
    var updated = 0
    var searchEntries: [SearchIndexEntry] = []
    searchEntries.reserveCapacity(deduped.count)

    for dto in deduped {
      let parsedDate = try dto.parsedTimestamp()
      if let existing = existingByID[dto.id] {
        try existing.update(from: dto)
        updated += 1
      } else {
        let newArticle = try Article(dto: dto)
        modelContext.insert(newArticle)
        existingByID[dto.id] = newArticle
        inserted += 1
      }

      searchEntries.append(
        SearchIndexEntry(
          articleID: dto.id,
          timestamp: parsedDate,
          headline: dto.headline,
          lead: dto.lead,
          text: dto.text,
          topic: dto.topic
        )
      )
    }

    try modelContext.save()
    try await searchIndex.indexBatch(searchEntries)

    return (inserted, updated)
  }
}
