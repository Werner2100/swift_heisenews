import HeiseNewsCore
import SwiftUI

/// Modal sheet displaying live progress while importing Heise News JSON files.
struct ImportProgressView: View {
  let progress: ImportProgress?
  let onCancel: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Importing Heise News JSON…")
        .font(.headline)

      if let progress {
        ProgressView(value: progress.fileFraction)
          .progressViewStyle(.linear)

        HStack {
          Text(
            progress.currentFileName.isEmpty
              ? "Finalizing…"
              : "File: \(progress.currentFileName)"
          )
          .font(.callout)
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .truncationMode(.middle)

          Spacer()

          Text("\(progress.completedFiles) / \(progress.totalFiles) files")
            .font(.callout)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }

        Text("\(progress.articlesProcessed.formatted()) articles processed")
          .font(.caption)
          .monospacedDigit()
          .foregroundStyle(.tertiary)
      } else {
        ProgressView()
          .progressViewStyle(.linear)
      }

      HStack {
        Spacer()
        Button("Cancel", role: .cancel) {
          onCancel()
        }
      }
    }
    .padding(20)
    .frame(width: 440)
  }
}
