import Foundation
import SwiftData

/// Paginated page of lightweight `ArticleRow` items returned for the main table.
public struct ArticlePage: Sendable, Equatable {
  public let rows: [ArticleRow]
  public let totalCount: Int
  public let hasMore: Bool

  public init(rows: [ArticleRow], totalCount: Int, hasMore: Bool) {
    self.rows = rows
    self.totalCount = totalCount
    self.hasMore = hasMore
  }
}

/// Background SwiftData actor for paginated listing, full-text search lookups, and detail fetching.
@ModelActor
public actor ArticleQueryService {
  /// Fetches a page of articles ordered newest-first.
  /// When `searchQuery` is non-empty, uses `searchIndex` (SQLite FTS5) to find matching IDs first.
  public func fetchPage(
    searchQuery: String,
    offset: Int,
    limit: Int,
    searchIndex: SearchIndexService
  ) async throws -> ArticlePage {
    let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

    if trimmed.isEmpty {
      let totalCount = try modelContext.fetchCount(FetchDescriptor<Article>())
      guard totalCount > 0, offset < totalCount else {
        return ArticlePage(rows: [], totalCount: totalCount, hasMore: false)
      }

      var descriptor = FetchDescriptor<Article>(
        sortBy: [
          SortDescriptor(\Article.timestamp, order: .reverse),
          SortDescriptor(\Article.articleID, order: .reverse),
        ]
      )
      descriptor.fetchOffset = offset
      descriptor.fetchLimit = limit

      let articles = try modelContext.fetch(descriptor)
      let rows = articles.map(ArticleRow.init(article:))
      return ArticlePage(
        rows: rows,
        totalCount: totalCount,
        hasMore: offset + rows.count < totalCount
      )
    } else {
      let searchPage = try await searchIndex.search(
        query: trimmed,
        offset: offset,
        limit: limit
      )
      guard !searchPage.articleIDs.isEmpty else {
        return ArticlePage(
          rows: [],
          totalCount: searchPage.totalCount,
          hasMore: false
        )
      }

      let targetIDs = searchPage.articleIDs
      let descriptor = FetchDescriptor<Article>(
        predicate: #Predicate<Article> { article in
          targetIDs.contains(article.articleID)
        }
      )
      let fetched = try modelContext.fetch(descriptor)
      let byID = Dictionary(uniqueKeysWithValues: fetched.map { ($0.articleID, $0) })
      let orderedRows = targetIDs.compactMap { id in
        byID[id].map(ArticleRow.init(article:))
      }

      return ArticlePage(
        rows: orderedRows,
        totalCount: searchPage.totalCount,
        hasMore: offset + orderedRows.count < searchPage.totalCount
      )
    }
  }

  /// Fetches the complete read-only details for a single article by its `articleID`.
  public func fetchDetail(articleID: Int) throws -> ArticleDetail {
    var descriptor = FetchDescriptor<Article>(
      predicate: #Predicate<Article> { article in
        article.articleID == articleID
      }
    )
    descriptor.fetchLimit = 1

    guard let article = try modelContext.fetch(descriptor).first else {
      throw HeiseNewsError.articleNotFound(id: articleID)
    }
    return ArticleDetail(article: article)
  }

  /// Returns the total number of articles stored in SwiftData.
  public func totalArticleCount() throws -> Int {
    try modelContext.fetchCount(FetchDescriptor<Article>())
  }
}
