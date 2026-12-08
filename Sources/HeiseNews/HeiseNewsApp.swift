import AppKit
import HeiseNewsCore
import OSLog
import SwiftData
import SwiftUI

/// Ensures the SwiftPM executable behaves as a standard macOS GUI application
/// with a menu bar and foreground window activation.
final class AppDelegate: NSObject, NSApplicationDelegate {
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApplication.shared.setActivationPolicy(.regular)
    NSApplication.shared.activate(ignoringOtherApps: true)
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    true
  }
}

@main
struct HeiseNewsApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

  private let viewModel: ArticleListViewModel?
  private let startupError: String?

  init() {
    let logger = Logger(subsystem: "de.heisenews.app", category: "App")
    do {
      let directory = try AppDatabase.defaultStorageDirectory()
      let container = try AppDatabase.makePersistentContainer(in: directory)
      let ftsURL = AppDatabase.ftsIndexURL(in: directory)
      let searchIndex = try SearchIndexService(databaseURL: ftsURL)

      self.viewModel = ArticleListViewModel(
        modelContainer: container,
        searchIndex: searchIndex
      )
      self.startupError = nil
    } catch {
      logger.error("Failed to initialize database: \(error.localizedDescription, privacy: .public)")
      self.viewModel = nil
      self.startupError = error.localizedDescription
    }
  }

  var body: some Scene {
    WindowGroup("Heise News") {
      if let viewModel {
        ArticleListView(viewModel: viewModel)
          .frame(minWidth: 900, minHeight: 560)
      } else {
        ContentUnavailableView(
          "Database Unavailable",
          systemImage: "exclamationmark.triangle",
          description: Text(
            startupError ?? "An unknown error occurred while opening the local database.")
        )
        .frame(minWidth: 500, minHeight: 300)
      }
    }
    .commands {
      CommandGroup(after: .newItem) {
        Button("Import Heise JSON…") {
          viewModel?.presentImportPanel()
        }
        .keyboardShortcut("i", modifiers: [.command])
        .disabled(viewModel == nil || (viewModel?.isImporting ?? true))
      }
    }
  }
}
