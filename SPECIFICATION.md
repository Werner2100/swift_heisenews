# Heise News Viewer — Specification

## 1. Purpose

A native macOS application written in SwiftUI and Swift 6 that imports the Heise News JSON archive (1996–2017 and any future JSON files with the same schema) into a local SwiftData database and provides fast browsing, pagination, full-text search, and read-only article inspection.

## 2. Input Data Format

Each `.json` file contains a top-level JSON array of article objects:

| Field | JSON Type | Required | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `Int` | Yes | Unique numeric article ID |
| `headline` | `String` | Yes | Article title |
| `author` | `String` | Yes | Author name(s); may be empty (`""`) |
| `timestamp` | `String` | Yes | ISO 8601 timestamp with timezone offset |
| `lead` | `String` | Yes | Summary/intro paragraph; empty in older articles |
| `text` | `String` | Yes | Full article body text |
| `topic` | `String` | Yes | Category/topic; empty in older articles |
| `url` | `String` | Yes | Canonical Heise short URL |
| `related` | `[String]` | Yes | Related topic tags (may be empty) |
| `no_comments` | `Int` | No | Comment count; omitted when unavailable |
| `keyword` | `[String]` | No | Keyword tags; omitted when unavailable |

## 3. Core Requirements

1. **JSON Import via Menu Item**
   - Accessible from the macOS menu bar: **File → Import Heise JSON… (`⌘I`)**.
   - Allows selecting one or more `.json` files or an entire folder containing `.json` files.
   - Imports articles in batches on a background actor without blocking the UI.
   - Deduplicates/upserts by `articleID` so re-importing or adding new yearly files is idempotent.
   - Displays live import progress (current file, imported article count) with cancellation support.

2. **Local Persistence & Indexing**
   - Primary database: **SwiftData** (SQLite-backed) stored in `~/Library/Application Support/HeiseNews/`.
   - SwiftData indexes (`#Unique` on `articleID`; `#Index` on `timestamp`, `topic`, `headline`).
   - Companion **SQLite FTS5** full-text search index (built-in macOS `SQLite3`, zero external dependencies) indexing `headline`, `lead`, `text`, and `topic`, kept synchronized during imports.

3. **Main View — Paginated News Table**
   - Native macOS `Table` with 4 columns: **Headline**, **Date**, **Lead**, **Topic**.
   - Sorted by `timestamp` descending (newest first).
   - Truncated initial load (100 rows per page); automatically loads the next page as the user scrolls near the bottom.
   - Displays a status footer with loaded count and total matching article count.

4. **Multi-Word Full-Text Search**
   - Search field in the main window toolbar.
   - Accepts one or multiple words; matches articles containing **all** entered words (case-insensitive prefix/token match) across `headline`, `lead`, `text`, and `topic` using the FTS5 index.
   - Paginated results consistent with the main list.

5. **Article Detail Form**
   - Opens when **double-clicking** a row (or pressing Return on a selected row).
   - Read-only form displaying all fields from the JSON: Headline, Date, Author, Topic, Comments count, clickable URL, Article ID, Lead, Full Text (selectable & scrollable), Keywords, and Related tags.
   - Dismissible via a **Done** button (and `Esc`).

## 4. Technical Architecture

- **Package layout (SwiftPM, macOS 15+, Swift 6):**
  - `HeiseNewsCore` (library): `Article` (`@Model`), `ArticleDTO` (`Codable`), `AppDatabase`, `SearchIndexService` (`actor` wrapping SQLite3 FTS5), `JSONImportService` (`@ModelActor`), `ArticleQueryService` (`@ModelActor`).
  - `HeiseNews` (executable): SwiftUI `App`, `AppDelegate` (ensuring regular macOS app activation), `ArticleListViewModel` (`@Observable`, `@MainActor`), `ArticleListView`, `ArticleDetailView`, `ImportProgressView`.
  - `HeiseNewsTests` (Swift Testing): Unit tests for decoding, SwiftData import/deduplication, pagination, and FTS5 multi-word search.
