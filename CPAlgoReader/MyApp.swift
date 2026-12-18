import SwiftUI

#if canImport(BackgroundTasks) && !os(macOS)
import BackgroundTasks
#endif

@main
struct CPAlgoReaderApp: App {
    @State private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView(appState: appState)
                .preferredColorScheme(appState.preferredColorScheme)
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .active:
                        Task {
                            await appState.refreshSearchIndexIfNeeded()
                        }
                    case .background:
                        appState.scheduleNextBackgroundRefresh()
                    default:
                        break
                    }
                }
        }
        .commands {
            CommandMenu("Algorithms") {
                Button("Bookmark Current Article") {
                    appState.toggleBookmarkCurrentArticle()
                }
                .keyboardShortcut("d", modifiers: .command)

                Button("Download Offline Copy") {
                    appState.downloadCurrentArticleOffline()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Button("Find in Article") {
                    appState.isShowingFindNavigator = true
                }
                .keyboardShortcut("f", modifiers: .command)

                Button(appState.isDarkModeActive ? "Switch to Light Mode" : "Switch to Dark Mode") {
                    appState.toggleDarkMode()
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Divider()

                Button("Refresh Search Index") {
                    Task {
                        await appState.refreshSearchIndex(force: true)
                    }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Button("Index & Offline Settings…") {
                    appState.isShowingIndexSettings = true
                }
                .keyboardShortcut(",", modifiers: [.command, .option])
            }
        }
        #if canImport(BackgroundTasks) && !os(macOS) && !os(visionOS)
        .backgroundTask(.appRefresh(CPAlgorithmsConstants.backgroundTaskIdentifier)) {
            await appState.refreshSearchIndex(force: false)
            await appState.scheduleNextBackgroundRefresh()
        }
        #endif
    }
}
