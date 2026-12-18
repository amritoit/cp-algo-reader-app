import SwiftUI

private struct ExternalURLTarget: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

struct ContentView: View {
    @Bindable var appState: AppState

    #if !os(macOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedCompactTab: CompactTab = .explore
    @State private var compactReaderTab: CompactTab?

    enum CompactTab: Hashable {
        case explore
        case search
        case bookmarks
        case offline
        case recent
    }

    private var externalURLBinding: Binding<ExternalURLTarget?> {
        Binding(
            get: { appState.activeExternalURL.map { ExternalURLTarget(url: $0) } },
            set: { appState.activeExternalURL = $0?.url }
        )
    }

    private var isSearching: Bool {
        !appState.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Group {
            #if os(macOS)
            splitNavigationLayout
            #else
            if horizontalSizeClass == .compact {
                compactTabLayout
            } else {
                splitNavigationLayout
            }
            #endif
        }
        .task {
            appState.updateSystemColorScheme(colorScheme)
            appState.loadInitialContentIfNeeded()
        }
        .onChange(of: colorScheme) { _, newScheme in
            appState.updateSystemColorScheme(newScheme)
        }
        .sheet(item: externalURLBinding) { target in
            ExternalBrowserSheet(initialURL: target.url, appState: appState)
                .preferredColorScheme(appState.preferredColorScheme)
        }
        .sheet(isPresented: $appState.isShowingIndexSettings) {
            IndexSettingsSheet(appState: appState)
                .preferredColorScheme(appState.preferredColorScheme)
        }
    }

    // MARK: - Split View (macOS & Regular iPadOS)

    private var splitNavigationLayout: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                if !isSearching {
                    Picker("Section", selection: $appState.selectedSection) {
                        ForEach(AppState.SidebarSection.allCases) { section in
                            Label(section.rawValue, systemImage: section.symbolName)
                                .labelStyle(.iconOnly)
                                .tag(section)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }

                Group {
                    if isSearching {
                        LocalSearchView(appState: appState)
                    } else {
                        switch appState.selectedSection {
                        case .explore:
                            TopicBrowseView(appState: appState)
                        case .bookmarks:
                            BookmarksView(appState: appState)
                        case .offline:
                            OfflineNotesView(appState: appState)
                        case .recent:
                            RecentHistoryView(appState: appState)
                        }
                    }
                }
            }
            .navigationTitle(isSearching ? "Search" : appState.selectedSection.rawValue)
            .searchable(
                text: $appState.searchQuery,
                placement: .sidebar,
                prompt: "Search algorithms, tags, sections…"
            )
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        appState.isShowingIndexSettings = true
                    } label: {
                        if appState.isRefreshingIndex {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label("Index & Offline Settings", systemImage: "gearshape")
                        }
                    }
                    .help("Search index & offline library settings")
                }
            }
            #if os(macOS)
            .navigationSplitViewColumnWidth(min: 280, ideal: 330, max: 440)
            #endif
        } detail: {
            AlgorithmReaderView(appState: appState)
        }
    }

    // MARK: - Compact Tab Layout (iPhone)

    private var compactTabLayout: some View {
        TabView(selection: $selectedCompactTab) {
            NavigationStack {
                TopicBrowseView(appState: appState) { _ in
                    compactReaderTab = .explore
                }
                .navigationTitle("CP-Algorithms")
                .toolbar {
                    compactToolbarContent(for: .explore)
                }
                .navigationDestination(isPresented: compactReaderBinding(for: .explore)) {
                    AlgorithmReaderView(appState: appState)
                }
            }
            .tabItem {
                Label("Explore", systemImage: "books.vertical")
            }
            .tag(CompactTab.explore)

            NavigationStack {
                LocalSearchView(appState: appState) { _ in
                    compactReaderTab = .search
                }
                .navigationTitle("Search Index")
                .searchable(
                    text: $appState.searchQuery,
                    prompt: "Search algorithms, tags, sections…"
                )
                .toolbar {
                    compactToolbarContent(for: .search)
                }
                .navigationDestination(isPresented: compactReaderBinding(for: .search)) {
                    AlgorithmReaderView(appState: appState)
                }
            }
            .tabItem {
                Label("Search", systemImage: "magnifyingglass")
            }
            .tag(CompactTab.search)

            NavigationStack {
                BookmarksView(appState: appState, usesNavigationSearchBar: true) { bookmark in
                    if !bookmark.isExternal {
                        compactReaderTab = .bookmarks
                    }
                }
                .navigationTitle("Bookmarks")
                .toolbar {
                    compactToolbarContent(for: .bookmarks)
                }
                .navigationDestination(isPresented: compactReaderBinding(for: .bookmarks)) {
                    AlgorithmReaderView(appState: appState)
                }
            }
            .tabItem {
                Label("Bookmarks", systemImage: "bookmark.fill")
            }
            .tag(CompactTab.bookmarks)

            NavigationStack {
                OfflineNotesView(appState: appState, usesNavigationSearchBar: true) { _ in
                    compactReaderTab = .offline
                }
                .navigationTitle("Offline Notes")
                .toolbar {
                    compactToolbarContent(for: .offline)
                }
                .navigationDestination(isPresented: compactReaderBinding(for: .offline)) {
                    AlgorithmReaderView(appState: appState)
                }
            }
            .tabItem {
                Label("Offline", systemImage: "arrow.down.circle.fill")
            }
            .tag(CompactTab.offline)

            NavigationStack {
                RecentHistoryView(appState: appState) { _ in
                    compactReaderTab = .recent
                }
                .navigationTitle("Recent")
                .toolbar {
                    compactToolbarContent(for: .recent)
                }
                .navigationDestination(isPresented: compactReaderBinding(for: .recent)) {
                    AlgorithmReaderView(appState: appState)
                }
            }
            .tabItem {
                Label("Recent", systemImage: "clock")
            }
            .tag(CompactTab.recent)
        }
    }

    private func compactReaderBinding(for tab: CompactTab) -> Binding<Bool> {
        Binding(
            get: { compactReaderTab == tab },
            set: { isPresented in
                if !isPresented && compactReaderTab == tab {
                    compactReaderTab = nil
                }
            }
        )
    }

    @ToolbarContentBuilder
    private func compactToolbarContent(for tab: CompactTab) -> some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            HStack(spacing: 12) {
                Button {
                    compactReaderTab = tab
                } label: {
                    Label("Reader", systemImage: "doc.text")
                }

                Button {
                    appState.isShowingIndexSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
            }
        }
    }
}

#Preview {
    ContentView(appState: AppState())
}
