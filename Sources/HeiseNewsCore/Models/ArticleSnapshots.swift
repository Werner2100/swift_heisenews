import Foundation

/// Lightweight, `Sendable` row snapshot displayed in the main news table.
public struct ArticleRow: Identifiable, Hashable, Sendable {
  /// Unique numeric Heise article identifier.
  public let id: Int
  /// Article headline.
  public let headline: String
  /// Publication date.
  public let timestamp: Date
  /// Lead/intro summary paragraph.
  public let lead: String
  /// Topic/category label.
  public let topic: String

  /// Creates an `ArticleRow` snapshot.
  public init(id: Int, headline: String, timestamp: Date, lead: String, topic: String) {
    self.id = id
    self.headline = headline
    self.timestamp = timestamp
    self.lead = lead
    self.topic = topic
  }

  /// Creates an `ArticleRow` from a SwiftData `Article`.
  public init(article: Article) {
    self.id = article.articleID
    self.headline = article.headline
    self.timestamp = article.timestamp
    self.lead = article.lead
    self.topic = article.topic
  }
}

/// Complete, read-only, `Sendable` article snapshot for the detail sheet.
public struct ArticleDetail: Identifiable, Hashable, Sendable {
  /// Unique numeric Heise article identifier.
  public let id: Int
  /// Article headline.
  public let headline: String
  /// Author name(s).
  public let author: String
  /// Publication date.
  public let timestamp: Date
  /// Original ISO 8601 timestamp string.
  public let timestampRaw: String
  /// Lead/intro summary paragraph.
  public let lead: String
  /// Full article body text.
  public let text: String
  /// Topic/category label.
  public let topic: String
  /// Canonical article URL string.
  public let url: String
  /// Optional comment count.
  public let commentCount: Int?
  /// Keyword tags.
  public let keywords: [String]
  /// Related topic tags.
  public let related: [String]

  /// Creates an `ArticleDetail` snapshot from a SwiftData `Article`.
  public init(article: Article) {
    self.id = article.articleID
    self.headline = article.headline
    self.author = article.author
    self.timestamp = article.timestamp
    self.timestampRaw = article.timestampRaw
    self.lead = article.lead
    self.text = article.text
    self.topic = article.topic
    self.url = article.url
    self.commentCount = article.commentCount
    self.keywords = article.keywords
    self.related = article.related
  }
}
