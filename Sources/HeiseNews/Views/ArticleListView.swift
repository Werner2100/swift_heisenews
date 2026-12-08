import HeiseNewsCore
import SwiftUI

/// Main window displaying a searchable, paginated table of Heise News articles.
struct ArticleListView: View {
  @Bindable var viewModel: ArticleListViewModel

  var body: some View {
    VStack(spacing: 0) {
      if let banner = viewModel.lastImportBanner {
        importBannerView(banner)
        Divider()
      }

      mainContent

      Divider()
      statusFooter
    }
    .searchable(
      text: $viewModel.searchText,
      placement: .toolbar,
      prompt: "Search headline, lead, text, topic…"
    )
    .onAppear {
      if viewModel.rows.isEmpty {
        viewModel.loadInitial()
      }
    }
    .sheet(item: $viewModel.presentedDetail) { detail in
      ArticleDetailView(article: detail)
    }
    .sheet(isPresented: $viewModel.isImporting) {
      ImportProgressView(
        progress: viewModel.importProgress,
        onCancel: { viewModel.cancelImport() }
      )
    }
    .alert(
      "Error",
      isPresented: Binding(
        get: { viewModel.errorMessage != nil },
        set: { if !$0 { viewModel.errorMessage = nil } }
      )
    ) {
      Button("OK", role: .cancel) {
        viewModel.errorMessage = nil
      }
    } message: {
      Text(viewModel.errorMessage ?? "")
    }
  }

  @ViewBuilder
  private var mainContent: some View {
    if viewModel.rows.isEmpty && !viewModel.isLoading {
      if viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        ContentUnavailableView {
          Label("No Heise News Imported", systemImage: "newspaper")
        } description: {
          Text(
            "Use File → Import Heise JSON… (⌘I) to load your Heise News JSON files into the local database."
          )
        } actions: {
          Button("Import Heise JSON…") {
            viewModel.presentImportPanel()
          }
          .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ContentUnavailableView.search(text: viewModel.searchText)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    } else {
      // Native macOS Table: `onAppear` on the first column triggers lazy pagination as you scroll.
      Table(viewModel.rows, selection: $viewModel.selectedArticleID) {
        TableColumn("Headline") { row in
          Text(row.headline)
            .lineLimit(1)
            .truncationMode(.tail)
            .onAppear {
              viewModel.loadMoreIfNeeded(currentRow: row)
            }
        }
        .width(min: 220, ideal: 340)

        TableColumn("Date") { row in
          Text(
            row.timestamp,
            format: .dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute()
          )
          .monospacedDigit()
          .foregroundStyle(.secondary)
        }
        .width(min: 130, ideal: 145, max: 170)

        TableColumn("Lead") { row in
          if row.lead.isEmpty {
            Text("—")
              .foregroundStyle(.tertiary)
          } else {
            Text(row.lead)
              .lineLimit(1)
              .truncationMode(.tail)
              .foregroundStyle(.secondary)
          }
        }
        .width(min: 180, ideal: 320)

        TableColumn("Topic") { row in
          if row.topic.isEmpty {
            Text("—")
              .foregroundStyle(.tertiary)
          } else {
            Text(row.topic)
              .lineLimit(1)
              .truncationMode(.tail)
          }
        }
        .width(min: 100, ideal: 150, max: 240)
      }
      // In SwiftUI on macOS, `contextMenu(forSelectionType:menu:primaryAction:)` is the native
      // hook for double-clicking a Table row (while also providing a right-click menu).
      .contextMenu(forSelectionType: ArticleRow.ID.self) { selectedIDs in
        if let id = selectedIDs.first {
          Button("Show Details") {
            viewModel.openDetail(for: id)
          }
        }
      } primaryAction: { selectedIDs in
        if let id = selectedIDs.first {
          viewModel.openDetail(for: id)
        }
      }
      .onKeyPress(.return) {
        if let id = viewModel.selectedArticleID {
          viewModel.openDetail(for: id)
          return .handled
        }
        return .ignored
      }
    }
  }

  private func importBannerView(_ message: String) -> some View {
    HStack {
      Image(systemName: "checkmark.circle.fill")
        .foregroundStyle(.green)
      Text(message)
        .font(.callout)
      Spacer()
      Button {
        viewModel.lastImportBanner = nil
      } label: {
        Image(systemName: "xmark")
          .font(.caption)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Dismiss")
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .background(.bar)
  }

  private var statusFooter: some View {
    HStack(spacing: 12) {
      if viewModel.isLoading {
        ProgressView()
          .controlSize(.small)
      }

      let isSearching = !viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        .isEmpty
      if isSearching {
        Text(
          "Showing \(viewModel.rows.count.formatted()) of \(viewModel.totalCount.formatted()) matching articles"
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      } else {
        Text(
          "Showing \(viewModel.rows.count.formatted()) of \(viewModel.totalCount.formatted()) articles"
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }

      Spacer()

      Text("Double-click a row to view full article details")
        .font(.caption)
        .foregroundStyle(.tertiary)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 6)
    .background(.bar)
  }
}
