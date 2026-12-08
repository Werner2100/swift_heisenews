import Foundation
import SwiftData

/// Persistent SwiftData model representing a Heise News article.
/// SwiftData requires `@Model` types to be reference types (`class`) so it can track changes and identity.
@Model
public final class Article {
  // Enforce uniqueness on `articleID` so re-importing the same article updates instead of duplicating.
  #Unique<Article>([\.articleID])
  // Create SQLite B-tree indexes for fast date sorting and topic/headline lookups.
  #Index<Article>([\.timestamp], [\.topic], [\.headline])

  /// Unique numeric Heise article identifier.
  public var articleID: Int
  /// Article headline.
  public var headline: String
  /// Author name(s); empty string when uncredited.
  public var author: String
  /// Publication timestamp.
  public var timestamp: Date
  /// Original ISO 8601 timestamp string from the JSON file.
  public var timestampRaw: String
  /// Lead/intro summary paragraph.
  public var lead: String
  /// Full article body text.
  public var text: String
  /// Topic/category label.
  public var topic: String
  /// Canonical article URL string.
  public var url: String
  /// Optional comment count from JSON (`no_comments`).
  public var commentCount: Int?
  /// Keyword tags from JSON (`keyword`).
  public var keywords: [String]
  /// Related topic tags from JSON (`related`).
  public var related: [String]

  /// Creates a new `Article` model instance.
  public init(
    articleID: Int,
    headline: String,
    author: String,
    timestamp: Date,
    timestampRaw: String,
    lead: String,
    text: String,
    topic: String,
    url: String,
    commentCount: Int?,
    keywords: [String],
    related: [String]
  ) {
    self.articleID = articleID
    self.headline = headline
    self.author = author
    self.timestamp = timestamp
    self.timestampRaw = timestampRaw
    self.lead = lead
    self.text = text
    self.topic = topic
    self.url = url
    self.commentCount = commentCount
    self.keywords = keywords
    self.related = related
  }

  /// Creates a new `Article` from a decoded `ArticleDTO`.
  public convenience init(dto: ArticleDTO) throws {
    let parsedDate = try dto.parsedTimestamp()
    self.init(
      articleID: dto.id,
      headline: dto.headline,
      author: dto.author,
      timestamp: parsedDate,
      timestampRaw: dto.timestamp,
      lead: dto.lead,
      text: dto.text,
      topic: dto.topic,
      url: dto.url,
      commentCount: dto.noComments,
      keywords: dto.keyword ?? [],
      related: dto.related
    )
  }

  /// Updates all mutable fields from a decoded `ArticleDTO`.
  public func update(from dto: ArticleDTO) throws {
    self.headline = dto.headline
    self.author = dto.author
    self.timestamp = try dto.parsedTimestamp()
    self.timestampRaw = dto.timestamp
    self.lead = dto.lead
    self.text = dto.text
    self.topic = dto.topic
    self.url = dto.url
    self.commentCount = dto.noComments
    self.keywords = dto.keyword ?? []
    self.related = dto.related
  }
}
