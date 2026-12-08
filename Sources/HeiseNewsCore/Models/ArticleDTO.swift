import Foundation

/// Decodable representation of a single article entry from a Heise News JSON file.
public struct ArticleDTO: Codable, Sendable, Equatable {
  /// Unique numeric Heise article identifier.
  public let id: Int
  /// Article headline.
  public let headline: String
  /// Author name(s), or an empty string if uncredited.
  public let author: String
  /// ISO 8601 timestamp string (e.g., `"2017-06-07T18:39:00+02:00"`).
  public let timestamp: String
  /// Lead/intro paragraph (empty string in older articles).
  public let lead: String
  /// Full article body text.
  public let text: String
  /// Topic/category label (empty string in older articles).
  public let topic: String
  /// Canonical short URL (`https://heise.de/-<id>`).
  public let url: String
  /// Related topic tags.
  public let related: [String]
  /// Number of comments, if present in the JSON.
  public let noComments: Int?
  /// Keyword tags, if present in the JSON.
  public let keyword: [String]?

  /// Maps Swift's camelCase property names to the JSON file's snake_case keys (e.g., `no_comments`).
  private enum CodingKeys: String, CodingKey {
    case id
    case headline
    case author
    case timestamp
    case lead
    case text
    case topic
    case url
    case related
    case noComments = "no_comments"
    case keyword
  }

  /// Creates an `ArticleDTO` directly (useful in tests).
  public init(
    id: Int,
    headline: String,
    author: String = "",
    timestamp: String,
    lead: String = "",
    text: String,
    topic: String = "",
    url: String,
    related: [String] = [],
    noComments: Int? = nil,
    keyword: [String]? = nil
  ) {
    self.id = id
    self.headline = headline
    self.author = author
    self.timestamp = timestamp
    self.lead = lead
    self.text = text
    self.topic = topic
    self.url = url
    self.related = related
    self.noComments = noComments
    self.keyword = keyword
  }

  /// Parses the ISO 8601 `timestamp` string into a `Date`.
  public func parsedTimestamp() throws -> Date {
    if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: false).parse(timestamp) {
      return date
    }
    if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(timestamp) {
      return date
    }
    throw HeiseNewsError.invalidTimestamp(articleID: id, rawValue: timestamp)
  }
}
