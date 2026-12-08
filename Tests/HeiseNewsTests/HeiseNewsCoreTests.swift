import Foundation
import HeiseNewsCore
import SwiftData
import Testing

@Suite("HeiseNewsCore Tests")
struct HeiseNewsCoreTests {
  @Test("Decodes both minimal 1996-style and complete 2017-style JSON records")
  func decodeJSONVariants() throws {
    let json = """
      [
        {
          "id": 8574,
          "headline": "23,4-GigaByte-Festplatten von Seagate",
          "author": "Ralph Hülsenbusch",
          "timestamp": "1996-09-03T00:00:00+02:00",
          "lead": "",
          "text": "Quasi das Plattenrack im 5,25-Zoll-Format.",
          "topic": "",
          "url": "https://heise.de/-8574",
          "related": []
        },
        {
          "id": 3737390,
          "headline": "0,2 Prozent der Autos weltweit fahren elektrisch",
          "author": "Andreas Wilkens",
          "timestamp": "2017-06-07T18:39:00+02:00",
          "lead": "2 Millionen rein elektrisch betriebene Autos.",
          "text": "2 Millionen rein elektrisch betriebene Autos weltweit.",
          "no_comments": 555,
          "topic": "Elektro-Mobilität",
          "url": "https://heise.de/-3737390",
          "keyword": ["Elektroautos", "Elektromobilität"],
          "related": ["Elektroantrieb", "Elektroauto"]
        }
      ]
      """
    let data = try #require(json.data(using: .utf8))
    let decoded = try JSONDecoder().decode([ArticleDTO].self, from: data)

    #expect(decoded.count == 2)

    let older = decoded[0]
    #expect(older.id == 8574)
    #expect(older.noComments == nil)
    #expect(older.keyword == nil)
    #expect(older.lead.isEmpty)
    #expect(older.topic.isEmpty)
    _ = try older.parsedTimestamp()

    let newer = decoded[1]
    #expect(newer.id == 3_737_390)
    #expect(newer.noComments == 555)
    #expect(newer.keyword == ["Elektroautos", "Elektromobilität"])
    #expect(newer.related == ["Elektroantrieb", "Elektroauto"])
    _ = try newer.parsedTimestamp()
  }

  @Test("Invalid timestamp throws HeiseNewsError.invalidTimestamp")
  func invalidTimestampThrows() {
    let dto = ArticleDTO(
      id: 42,
      headline: "Broken date",
      timestamp: "not-a-date",
      text: "Body",
      url: "https://heise.de/-42"
    )
    #expect(throws: HeiseNewsError.self) {
      _ = try dto.parsedTimestamp()
    }
  }

  @Test(
    "FTS5 query builder sanitizes and formats multi-word queries",
    arguments: [
      ("", nil),
      ("   \t\n ", nil),
      ("apple", "\"apple\"*"),
      ("  elektro   auto ", "\"elektro\"* \"auto\"*"),
      ("heise \"news\" 2017", "\"heise\"* \"news\"* \"2017\"*"),
    ]
  )
  func ftsQueryBuilder(input: String, expected: String?) {
    #expect(SearchIndexService.buildFTSQuery(from: input) == expected)
  }

  @Test("Imports JSON, deduplicates on re-import, paginates newest-first, and searches with FTS5")
  func importPaginateAndSearch() async throws {
    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("heisenews-test-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let fileURL = tempDir.appendingPathComponent("sample.json")
    let sampleJSON = """
      [
        {
          "id": 100,
          "headline": "Seagate Festplatte vorgestellt",
          "author": "Alice",
          "timestamp": "2015-01-10T10:00:00+01:00",
          "lead": "Neue Speicherlösung für Server.",
          "text": "Die neue Festplatte bietet hohe Kapazität für Rechenzentren.",
          "no_comments": 12,
          "topic": "Hardware",
          "url": "https://heise.de/-100",
          "keyword": ["Storage", "Seagate"],
          "related": ["Festplatten"]
        },
        {
          "id": 200,
          "headline": "Elektroautos auf dem Vormarsch",
          "author": "Bob",
          "timestamp": "2017-06-07T18:39:00+02:00",
          "lead": "Weltweit fahren zwei Millionen Elektroautos.",
          "text": "Batterietechnik und Ladeinfrastruktur wachsen stark.",
          "no_comments": 555,
          "topic": "Elektro-Mobilität",
          "url": "https://heise.de/-200",
          "keyword": ["Elektroautos"],
          "related": ["Mobilität"]
        },
        {
          "id": 300,
          "headline": "Swift 6 für macOS",
          "author": "",
          "timestamp": "2016-05-01T12:00:00+02:00",
          "lead": "Bessere Nebenläufigkeit und Speicher-Sicherheit.",
          "text": "Entwickler nutzen SwiftData und SQLite für lokale Apps.",
          "topic": "Entwicklung",
          "url": "https://heise.de/-300",
          "related": ["Swift", "macOS"]
        }
      ]
      """
    try sampleJSON.write(to: fileURL, atomically: true, encoding: .utf8)

    let container = try AppDatabase.makeInMemoryContainer()
    let searchIndex = try SearchIndexService(inMemory: true)
    let importer = JSONImportService(modelContainer: container)
    let queryService = ArticleQueryService(modelContainer: container)

    // 1. Initial import
    let firstSummary = try await importer.importURLs(
      [tempDir], searchIndex: searchIndex, batchSize: 2)
    #expect(firstSummary.filesProcessed == 1)
    #expect(firstSummary.insertedCount == 3)
    #expect(firstSummary.updatedCount == 0)

    // 2. Re-import same file -> updates instead of duplicating
    let secondSummary = try await importer.importURLs(
      [fileURL], searchIndex: searchIndex, batchSize: 2)
    #expect(secondSummary.insertedCount == 0)
    #expect(secondSummary.updatedCount == 3)
    #expect(try await queryService.totalArticleCount() == 3)
    #expect(try await searchIndex.indexedCount() == 3)

    // 3. Pagination (newest-first: 200 -> 300 -> 100)
    let page1 = try await queryService.fetchPage(
      searchQuery: "", offset: 0, limit: 2, searchIndex: searchIndex)
    #expect(page1.totalCount == 3)
    #expect(page1.hasMore == true)
    #expect(page1.rows.map(\.id) == [200, 300])

    let page2 = try await queryService.fetchPage(
      searchQuery: "", offset: 2, limit: 2, searchIndex: searchIndex)
    #expect(page2.totalCount == 3)
    #expect(page2.hasMore == false)
    #expect(page2.rows.map(\.id) == [100])

    // 4. Multi-word FTS5 search across headline, lead, text, and topic
    // "Elektro" (headline/topic) + "Ladeinfrastruktur" (text)
    let searchElectric = try await queryService.fetchPage(
      searchQuery: "elektro ladeinfrastruktur",
      offset: 0,
      limit: 10,
      searchIndex: searchIndex
    )
    #expect(searchElectric.totalCount == 1)
    #expect(searchElectric.rows.map(\.id) == [200])

    // Search matching topic + text ("Hardware" + "Rechenzentren")
    let searchHardware = try await queryService.fetchPage(
      searchQuery: "hardware rechenzentren",
      offset: 0,
      limit: 10,
      searchIndex: searchIndex
    )
    #expect(searchHardware.totalCount == 1)
    #expect(searchHardware.rows.map(\.id) == [100])

    // 5. Detail lookup
    let detail = try await queryService.fetchDetail(articleID: 200)
    #expect(detail.headline == "Elektroautos auf dem Vormarsch")
    #expect(detail.commentCount == 555)
    #expect(detail.keywords == ["Elektroautos"])
    #expect(detail.related == ["Mobilität"])

    await #expect(throws: HeiseNewsError.self) {
      _ = try await queryService.fetchDetail(articleID: 999999)
    }
  }
}
