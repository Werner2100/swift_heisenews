# HeiseNews — Swift & macOS Code Walkthrough Tutorial

Welcome! This tutorial walks you through the entire **HeiseNews** macOS app from the high-level architecture down to individual Swift language features. You can read it top-to-bottom alongside the source files.

---

## 1. The Big Picture

HeiseNews is a native macOS app that imports up to ~186,000 Heise News JSON articles into a local database, shows them in a fast paginated table, lets you search across all text fields in milliseconds, and opens a read-only detail sheet on double-click.

### Architecture at a Glance

```
┌─────────────────────────────────────────────────────────────────────────┐
│  HeiseNews (macOS Executable Target — SwiftUI UI)                       │
│                                                                         │
│  HeiseNewsApp.swift          App entry point + File → Import menu (⌘I)  │
│         │                                                               │
│         ▼                                                               │
│  ArticleListView.swift       4-column Table + Search bar + Sheets       │
│  ArticleDetailView.swift     Read-only form for one article + Done      │
│  ImportProgressView.swift    Modal progress bar while importing JSON    │
│         │                                                               │
│         ▼ (observes & calls methods on @MainActor)                      │
│  ArticleListViewModel.swift  UI state (@Observable), pagination, tasks  │
└─────────────────────────────┬───────────────────────────────────────────┘
                              │ async / await (passes Sendable structs)
┌─────────────────────────────▼───────────────────────────────────────────┐
│  HeiseNewsCore (Library Target — Data, Persistence & Search)            │
│                                                                         │
│  ArticleQueryService         @ModelActor: paginated reads & detail load │
│  JSONImportService           @ModelActor: batched JSON decode & upsert  │
│  SearchIndexService          actor: SQLite3 FTS5 full-text search       │
│  AppDatabase                 Sets up SwiftData & FTS5 file paths        │
│                                                                         │
│  Models:                                                                │
│  Article (@Model)            SwiftData table (SQLite-backed)            │
│  ArticleDTO (Codable)        Matches the raw JSON structure             │
│  ArticleRow / ArticleDetail  Immutable Sendable snapshots for the UI    │
│  HeiseNewsError              Typed, user-friendly error enum            │
└─────────────────────────────────────────────────────────────────────────┘
```

### Why Two Targets in `Package.swift`?

Look at `Package.swift`:
- **`HeiseNewsCore`** is a **library target** containing all business logic, models, SwiftData persistence, and SQLite FTS5 search.
- **`HeiseNews`** is the **executable target** containing only SwiftUI views and app wiring.
- **`HeiseNewsTests`** imports `HeiseNewsCore` directly.

Splitting core logic into a library target is a standard Swift Package Manager (SPM) pattern because:
1. Unit tests (`swift test`) can test your database, importer, and search logic without launching a GUI window.
2. It enforces a clean boundary between UI code and data/business logic.

Also note in `Package.swift`:
- `platforms: [.macOS(.v15)]` enables macOS 15 SwiftData features like `#Unique` and `#Index`.
- `linkerSettings: [.linkedLibrary("sqlite3")]` links Apple's built-in macOS SQLite3 C library with zero external dependencies.

---

## 2. The Data Layer (`Sources/HeiseNewsCore/Models/`)

### 2.1 `ArticleDTO.swift` — Decoding JSON with `Codable`

When Swift reads JSON, you define a `struct` that conforms to `Codable`:

- **`struct` (value type):** Lightweight, copied by value, and automatically thread-safe (`Sendable`) when all its properties are `Sendable`.
- **Optionals (`Int?`, `[String]?`):** In the Heise dataset, `no_comments` and `keyword` are missing in some older articles. Marking them optional (`?`) tells `JSONDecoder` to set them to `nil` instead of failing when those keys are absent.
- **`CodingKeys`:** Swift uses `camelCase` (`noComments`), while the JSON uses `snake_case` (`"no_comments"`). The `CodingKeys` enum maps between the two.
- **`parsedTimestamp() throws -> Date`:** Functions marked `throws` can fail explicitly. Instead of crashing or returning a bogus date, it throws `HeiseNewsError.invalidTimestamp(...)` if a timestamp cannot be parsed as ISO 8601.

### 2.2 `Article.swift` — Storing Data with SwiftData (`@Model`)

`Article` is the database table definition:

- **`@Model`:** A Swift macro provided by SwiftData. At compile time, it generates the boilerplate needed to store this `class` in a local SQLite database. (SwiftData models must be `class`, not `struct`, because the database tracks object identity and mutations.)
- **`#Unique<Article>([\.articleID])`:** Tells SwiftData that `articleID` is unique, preventing duplicate rows for the same article.
- **`#Index<Article>([\.timestamp], [\.topic], [\.headline])`:** Creates SQLite B-tree indexes so sorting by `timestamp` descending stays fast even with 186,000+ rows.
- **`convenience init(dto:)`:** A secondary initializer that converts an `ArticleDTO` into a new `Article` by calling the designated `init(...)`.

### 2.3 `ArticleSnapshots.swift` — Why `ArticleRow` and `ArticleDetail`?

This is one of the most important Swift 6 concurrency patterns in the project:

- SwiftData `@Model` objects are **not** `Sendable`—you cannot safely pass them from a background thread (`@ModelActor`) directly to the UI thread (`@MainActor`).
- Furthermore, the main table only displays 4 columns (`headline`, `timestamp`, `lead`, `topic`). Holding the full `text` of thousands of scrolled rows in UI memory would waste RAM.
- Solution: Convert each `Article` into a tiny, immutable **`struct ArticleRow: Identifiable, Hashable, Sendable`** for the table, and only fetch the full **`struct ArticleDetail`** when the user double-clicks a row.

### 2.4 `HeiseNewsError.swift` — Typed Errors

Swift models errors as `enum`s with **associated values** (extra data attached to each case):

```swift
case invalidTimestamp(articleID: Int, rawValue: String)
```

Conforming to `LocalizedError` lets us provide a clean human-readable `errorDescription` that the UI can display directly in an alert.

---

## 3. The Services Layer (`Sources/HeiseNewsCore/Services/`)

### 3.1 `AppDatabase.swift` — Storage Locations

- Uses `FileManager` to locate `~/Library/Application Support/HeiseNews/` and create it if missing.
- Creates either a **persistent** `ModelContainer` (`HeiseNews.store`) for the real app, or an **in-memory** `ModelContainer` (`isStoredInMemoryOnly: true`) for fast, isolated unit tests.

### 3.2 `SearchIndexService.swift` — Full-Text Search with SQLite FTS5

Why do we have a companion SQLite FTS5 database alongside SwiftData?
- Standard SQL B-tree indexes (`#Index`) speed up exact matches and sorting (`ORDER BY timestamp DESC`), **not** searching for words inside large text blobs.
- SQLite's built-in **FTS5** (Full-Text Search 5) builds an inverted word index over `headline`, `lead`, `text`, and `topic`, making multi-word search across 186,000 articles take milliseconds.

Key Swift concepts in this file:
- **`actor SearchIndexService`:** An `actor` is like a `class` with built-in thread safety—Swift guarantees that only one task accesses its internal state (`db`) at a time, preventing data races.
- **`nonisolated(unsafe) private var db: OpaquePointer?`:** `OpaquePointer` is Swift's wrapper for a C pointer (`sqlite3 *`). Because `deinit` runs outside actor isolation, `nonisolated(unsafe)` tells Swift 6 that we guarantee safe cleanup in `deinit` (which only runs once nobody holds a reference to the actor anymore).
- **`defer { sqlite3_finalize(stmt) }`:** `defer` runs its block automatically when the current scope exits—whether normally or via a thrown error—guaranteeing we never leak C SQLite statements.
- **`buildFTSQuery(from:)`:** Splits user input on whitespace, strips quotes so special characters can't break SQLite syntax, and formats each word as `"word"*` (prefix match). Space between terms means **AND** (all words must match).

### 3.3 `JSONImportService.swift` — Background Batch Importing

- **`@ModelActor public actor JSONImportService`:** Another SwiftData macro! It creates an actor with its own background `modelContext`, so decoding and saving 450 MB of JSON never freezes the macOS UI.
- **Batching (`batchSize = 1000`):** Saving every single article individually would be very slow; saving all 186,000 at once would use huge memory. Saving in batches of 1,000 is the sweet spot.
- **Upsert (Insert or Update):** For each batch, we fetch any existing `Article`s matching those `articleID`s. If an article already exists, we update it; otherwise we insert it. That way, re-importing or adding a new year's JSON file never creates duplicates.
- **Cooperative Cancellation (`try Task.checkCancellation()`):** Checked before each file and batch. If the user clicks **Cancel**, Swift throws `CancellationError`, cleanly stopping the loop while keeping already-saved batches intact.

### 3.4 `ArticleQueryService.swift` — Pagination & Lookup

Also a `@ModelActor`, handling two paths in `fetchPage(searchQuery:offset:limit:searchIndex:)`:
1. **No search text:** Uses SwiftData's `FetchDescriptor<Article>` with `sortBy: timestamp descending`, `fetchOffset`, and `fetchLimit` to load only 100 rows at a time.
2. **With search text:** Asks `SearchIndexService` for the matching page of `articleID`s (already sorted newest-first by FTS5 + `article_meta`), then fetches just those 100 `Article` records from SwiftData using `#Predicate { targetIDs.contains($0.articleID) }`.

---

## 4. The State Layer (`Sources/HeiseNews/ViewModels/`)

### `ArticleListViewModel.swift` — Connecting Data to SwiftUI

- **`@Observable`:** Modern SwiftUI (macOS 14+) automatically tracks which properties a view reads (like `rows`, `totalCount`, `isLoading`) and re-renders only what changed—no `@Published` boilerplate needed.
- **`@MainActor`:** Guarantees all UI state mutations happen on the main thread.
- **Debounced Search (`scheduleSearch()`):** Every keystroke updates `searchText` (`didSet`), cancels the previous `searchTask`, and waits `250 ms` (`Task.sleep`) before querying. This avoids firing a database query on every individual character while typing fast.
- **Infinite Scroll (`loadMoreIfNeeded(currentRow:)`):** When a row near the bottom (within the last 20 loaded rows) appears on screen, it fetches the next 100 rows (`offset = rows.count`) and appends them.
- **`[weak self]`:** Used in long-running `Task` closures so the closure doesn't accidentally keep the view model alive if the window closes.
- **`NSOpenPanel`:** Drops down to AppKit briefly to open the native macOS file/folder picker (which supports selecting both individual `.json` files and entire folders).

---

## 5. The UI Layer (`Sources/HeiseNews/Views/` & `HeiseNewsApp.swift`)

### 5.1 `HeiseNewsApp.swift`

- **`@main struct HeiseNewsApp: App`:** The entry point of the program.
- **`AppDelegate` + `@NSApplicationDelegateAdaptor`:** Calls `NSApplication.shared.setActivationPolicy(.regular)` so that even if launched from Terminal, macOS treats it as a real foreground GUI app with a menu bar.
- **`.commands { CommandGroup(after: .newItem) { ... } }`:** Adds **File → Import Heise JSON…** with the native **`⌘I`** keyboard shortcut.

### 5.2 `ArticleListView.swift`

- **`@Bindable var viewModel`:** Allows creating two-way bindings (`$viewModel.searchText`, `$viewModel.selectedArticleID`, `$viewModel.presentedDetail`) to an `@Observable` object.
- **`.searchable(text: $viewModel.searchText, placement: .toolbar, ...)`:** Adds the native macOS toolbar search field.
- **`Table(viewModel.rows, selection: ...)`:** Native macOS multi-column table with 4 `TableColumn`s (**Headline**, **Date**, **Lead**, **Topic**).
  - Putting `.onAppear { viewModel.loadMoreIfNeeded(currentRow: row) }` on the first column triggers lazy pagination as you scroll.
  - `.contextMenu(forSelectionType: ArticleRow.ID.self) { ... } primaryAction: { ... }` is SwiftUI's native macOS API for **double-click** on a table row (plus a right-click "Show Details" menu item).
  - `.onKeyPress(.return)` lets keyboard users press Return on a selected row to open the same detail sheet.
- **`.sheet(item: $viewModel.presentedDetail)`:** Automatically presents `ArticleDetailView` whenever `presentedDetail` becomes non-`nil`, and clears it back to `nil` when dismissed.

### 5.3 `ArticleDetailView.swift` & `ImportProgressView.swift`

- **`@Environment(\.dismiss) private var dismiss`:** SwiftUI's built-in way to close a modal sheet when the user clicks **Done** (or presses `Esc` / `Return`).
- **`Grid` & `GridRow`:** Cleanly aligns metadata labels and values (`Date`, `Author`, `Topic`, `Comments`, `URL`).
- **`.textSelection(.enabled)`:** Makes read-only `Text` selectable and copyable (`⌘C`).
- **`Link`:** Renders the article's `url` as a clickable link that opens in your default browser.

---

## 6. Testing (`Tests/HeiseNewsTests/HeiseNewsCoreTests.swift`)

This project uses Apple's modern **Swift Testing** framework (`import Testing`):

- **`@Suite` & `@Test`:** Group and declare unit tests with human-readable descriptions.
- **`#expect(...)` & `#require(...)`:** Assertions (`#require` unwraps an optional or stops the test immediately if `nil`).
- **Parameterized tests (`@Test(arguments: [...])`):** Runs the same test function across multiple inputs (used for `ftsQueryBuilder`) without duplicating test code.
- **In-memory testing:** `AppDatabase.makeInMemoryContainer()` and `SearchIndexService(inMemory: true)` let us test the full JSON import → SwiftData → FTS5 search → pagination → detail pipeline in ~12 milliseconds without touching your real database on disk!

---

## 7. Quick Swift 6 Cheat Sheet

| Keyword / Concept | What it means in this project |
| :--- | :--- |
| `struct` | Value type (copied, lightweight). Used for `ArticleDTO`, `ArticleRow`, `ArticleDetail`, and all SwiftUI `View`s. |
| `class` | Reference type (shared identity). Used only where frameworks require it: `@Model` (`Article`) and `@Observable` (`ArticleListViewModel`). |
| `actor` | Reference type with built-in thread isolation. Used for `SearchIndexService`, `JSONImportService`, and `ArticleQueryService`. |
| `Sendable` | Compiler-checked promise that a value can safely cross threads/actors. |
| `async` / `await` | Lets slow work (disk I/O, JSON decoding, SQL queries) run off the main thread without blocking the UI. |
| `guard ... else { return }` | Early-exit check that keeps happy-path code flat and readable instead of deeply nested `if`s. |
| `Optional` (`T?`) | Value that might be absent (`nil`). Safely unwrapped with `if let`, `guard let`, or `??` (nil-coalescing), never force-unwrapped with `!`. |
| `defer` | Schedules cleanup code to run when the current function exits, no matter how it exits. |

---

## 8. Ideas to Practice & Extend the App

When you feel ready to experiment, here are a few fun small enhancements to try:
1. **Add a Topic filter dropdown** in the toolbar to filter articles by a specific `topic`.
2. **Add column sorting** using `Table`'s `sortOrder:` parameter (`[KeyPathComparator<ArticleRow>]`).
3. **Add a "Copy URL" button** to `ArticleDetailView` using `NSPasteboard.general`.
4. **Show a snippet highlight** in search results using SQLite FTS5's built-in `snippet(article_fts, ...)` function.
