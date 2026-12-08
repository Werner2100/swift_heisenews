import HeiseNewsCore
import SwiftUI

/// Read-only sheet presenting every field from a Heise News JSON article.
struct ArticleDetailView: View {
  let article: ArticleDetail
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          Text(article.headline)
            .font(.title2.weight(.semibold))
            .textSelection(.enabled)

          metadataSection

          if !article.lead.isEmpty {
            Divider()
            VStack(alignment: .leading, spacing: 6) {
              Text("Lead")
                .font(.headline)
              Text(article.lead)
                .font(.body.weight(.medium))
                .textSelection(.enabled)
            }
          }

          Divider()

          VStack(alignment: .leading, spacing: 6) {
            Text("Article Text")
              .font(.headline)
            Text(article.text)
              .font(.body)
              .lineSpacing(4)
              .textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
          }

          if !article.keywords.isEmpty {
            Divider()
            tagListSection(title: "Keywords", tags: article.keywords)
          }

          if !article.related.isEmpty {
            Divider()
            tagListSection(title: "Related", tags: article.related)
          }
        }
        .padding(20)
      }

      Divider()

      HStack {
        Text("Article ID: \(article.id)")
          .font(.caption)
          .foregroundStyle(.secondary)
          .textSelection(.enabled)
        Spacer()
        Button("Done") {
          dismiss()
        }
        .keyboardShortcut(.cancelAction)
        .keyboardShortcut(.defaultAction)
        .buttonStyle(.borderedProminent)
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 12)
      .background(.bar)
    }
    .frame(minWidth: 680, idealWidth: 760, minHeight: 520, idealHeight: 640)
  }

  private var metadataSection: some View {
    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 8) {
      metadataRow(
        label: "Date",
        value: article.timestamp.formatted(date: .long, time: .shortened)
          + " (\(article.timestampRaw))"
      )
      metadataRow(label: "Author", value: article.author.isEmpty ? "—" : article.author)
      metadataRow(label: "Topic", value: article.topic.isEmpty ? "—" : article.topic)
      metadataRow(
        label: "Comments",
        value: article.commentCount.map { $0.formatted() } ?? "—"
      )

      GridRow {
        Text("URL")
          .font(.callout.weight(.medium))
          .foregroundStyle(.secondary)
          .gridColumnAlignment(.trailing)
        if let parsedURL = URL(string: article.url) {
          Link(article.url, destination: parsedURL)
            .font(.callout)
        } else {
          Text(article.url)
            .font(.callout)
            .textSelection(.enabled)
        }
      }
    }
    .padding(12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
  }

  private func metadataRow(label: String, value: String) -> some View {
    GridRow {
      Text(label)
        .font(.callout.weight(.medium))
        .foregroundStyle(.secondary)
        .gridColumnAlignment(.trailing)
      Text(value)
        .font(.callout)
        .textSelection(.enabled)
    }
  }

  private func tagListSection(title: String, tags: [String]) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title)
        .font(.headline)
      Text(tags.joined(separator: "  •  "))
        .font(.callout)
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
    }
  }
}
