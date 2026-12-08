import AppKit
import Foundation
import HeiseNewsCore
import OSLog
import Observation
import SwiftData
import UniformTypeIdentifiers

/// Main-actor view model coordinating paginated loading, debounced FTS5 search,
/// detail inspection, and background JSON imports.
@Observable
@MainActor
final class ArticleListViewModel {
  private static let logger = Logger(
    subsystem: "de.heisenews.app", category: "ArticleListViewModel")
  private static let pageSize = 100
  private static let prefetchThreshold = 20

  private let modelContainer: ModelContainer
  private let searchIndex: SearchIndexService
  private let queryService: ArticleQueryService

  private var searchTask: Task<Void, Never>?
  private var loadTask: Task<Void, Never>?
  private var importTask: Task<Void, Never>?

  var rows: [ArticleRow] = []
  var totalCount: Int = 0
  var hasMore: Bool = false
  var isLoading: Bool = false

  var searchText: String = "" {
    didSet {
      if searchText != oldValue {
        scheduleSearch()
      }
    }
  }

  var selectedArticleID: ArticleRow.ID?
  var presentedDetail: ArticleDetail?

  var isImporting: Bool = false
  var importProgress: ImportProgress?
  var lastImportBanner: String?
  var errorMessage: String?

  init(modelContainer: ModelContainer, searchIndex: SearchIndexService) {
    self.modelContainer = modelContainer
    self.searchIndex = searchIndex
    self.queryService = ArticleQueryService(modelContainer: modelContainer)
  }

  /// Loads the first page of articles for the current search text.
  func loadInitial() {
    loadTask?.cancel()
    let query = searchText

    loadTask = Task {
      isLoading = true
      defer { isLoading = false }

      do {
        let page = try await queryService.fetchPage(
          searchQuery: query,
          offset: 0,
          limit: Self.pageSize,
          searchIndex: searchIndex
        )
        guard !Task.isCancelled else { return }
        rows = page.rows
        totalCount = page.totalCount
        hasMore = page.hasMore
      } catch is CancellationError {
        return
      } catch {
        Self.logger.error(
          "Failed to load articles: \(error.localizedDescription, privacy: .public)")
        errorMessage = error.localizedDescription
      }
    }
  }

  /// Triggers loading the next page when the user scrolls near the bottom of the currently loaded rows.
  func loadMoreIfNeeded(currentRow: ArticleRow) {
    guard hasMore, !isLoading else { return }
    guard let index = rows.firstIndex(where: { $0.id == currentRow.id }) else { return }
    let triggerIndex = max(0, rows.count - Self.prefetchThreshold)
    guard index >= triggerIndex else { return }

    let nextOffset = rows.count
    let query = searchText

    loadTask = Task {
      isLoading = true
      defer { isLoading = false }

      do {
        let page = try await queryService.fetchPage(
          searchQuery: query,
          offset: nextOffset,
          limit: Self.pageSize,
          searchIndex: searchIndex
        )
        guard !Task.isCancelled, query == searchText else { return }
        let existingIDs = Set(rows.map(\.id))
        let uniqueNewRows = page.rows.filter { !existingIDs.contains($0.id) }
        rows.append(contentsOf: uniqueNewRows)
        totalCount = page.totalCount
        hasMore = page.hasMore
      } catch is CancellationError {
        return
      } catch {
        Self.logger.error(
          "Failed to load next page: \(error.localizedDescription, privacy: .public)")
        errorMessage = error.localizedDescription
      }
    }
  }

  /// Fetches full details for `articleID` and presents the read-only detail sheet.
  func openDetail(for articleID: Int) {
    Task {
      do {
        presentedDetail = try await queryService.fetchDetail(articleID: articleID)
      } catch {
        Self.logger.error(
          "Failed to load detail for article \(articleID): \(error.localizedDescription, privacy: .public)"
        )
        errorMessage = error.localizedDescription
      }
    }
  }

  /// Opens a native macOS file/folder picker for importing Heise News JSON files.
  func presentImportPanel() {
    guard !isImporting else { return }

    let panel = NSOpenPanel()
    panel.title = "Import Heise News JSON Files"
    panel.message = "Select one or more Heise News .json files, or choose a folder containing them."
    panel.prompt = "Import"
    panel.canChooseFiles = true
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = true
    panel.allowedContentTypes = [.json]

    if panel.runModal() == .OK, !panel.urls.isEmpty {
      startImport(urls: panel.urls)
    }
  }

  /// Starts a background import of the selected JSON files or directories.
  func startImport(urls: [URL]) {
    importTask?.cancel()
    isImporting = true
    lastImportBanner = nil
    importProgress = ImportProgress(
      currentFileName: "Preparing…",
      completedFiles: 0,
      totalFiles: urls.count,
      articlesProcessed: 0
    )

    let container = modelContainer
    let index = searchIndex

    // Capture `[weak self]` so a long-running import does not keep the view model alive unnecessarily.
    importTask = Task { [weak self] in
      let importer = JSONImportService(modelContainer: container)
      do {
        let summary = try await importer.importURLs(
          urls,
          searchIndex: index,
          batchSize: 1000
        ) { [weak self] progress in
          Task { @MainActor [weak self] in
            self?.importProgress = progress
          }
        }
        guard let self else { return }
        self.isImporting = false
        self.importProgress = nil
        self.lastImportBanner =
          "Imported \(summary.insertedCount.formatted()) new and updated \(summary.updatedCount.formatted()) articles from \(summary.filesProcessed) file(s)."
        self.loadInitial()
      } catch is CancellationError {
        guard let self else { return }
        self.isImporting = false
        self.importProgress = nil
        self.lastImportBanner = "Import cancelled. Already saved batches remain in the database."
        self.loadInitial()
      } catch {
        guard let self else { return }
        self.isImporting = false
        self.importProgress = nil
        Self.logger.error("Import failed: \(error.localizedDescription, privacy: .public)")
        self.errorMessage = error.localizedDescription
      }
    }
  }

  /// Cancels any currently running JSON import.
  func cancelImport() {
    importTask?.cancel()
  }

  /// Debounces rapid typing by waiting 250 ms before running the FTS5 search query.
  private func scheduleSearch() {
    searchTask?.cancel()
    searchTask = Task {
      try? await Task.sleep(for: .milliseconds(250))
      guard !Task.isCancelled else { return }
      loadInitial()
    }
  }
}
