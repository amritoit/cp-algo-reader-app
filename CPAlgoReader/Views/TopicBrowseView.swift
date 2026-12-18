import SwiftUI

struct TopicBrowseView: View {
    @Bindable var appState: AppState
    var onSelectArticle: ((AlgorithmArticle) -> Void)?

    @State private var expandedCategories: Set<String> = ["Algebra", "Data Structures", "Graph"]

    var body: some View {
        List {
            if appState.categories.isEmpty {
                emptyStateSection
            } else {
                Section {
                    Button {
                        appState.openURL(CPAlgorithmsConstants.baseURL, titleHint: "Main Page")
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("CP-Algorithms Home")
                                    .font(.headline)
                                Text("Browse introduction & overview")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "house.fill")
                                .foregroundStyle(.tint)
                        }
                    }
                    .buttonStyle(.plain)
                }

                ForEach(appState.categories) { category in
                    Section {
                        DisclosureGroup(
                            isExpanded: Binding(
                                get: { expandedCategories.contains(category.id) },
                                set: { isExpanded in
                                    if isExpanded {
                                        expandedCategories.insert(category.id)
                                    } else {
                                        expandedCategories.remove(category.id)
                                    }
                                }
                            )
                        ) {
                            ForEach(category.directArticles) { article in
                                ArticleRowView(
                                    article: article,
                                    appState: appState,
                                    onSelect: { select(article) }
                                )
                            }

                            ForEach(category.subcategories) { subcategory in
                                Text(subcategory.name)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .textCase(.uppercase)
                                    .padding(.top, 6)

                                ForEach(subcategory.articles) { article in
                                    ArticleRowView(
                                        article: article,
                                        appState: appState,
                                        onSelect: { select(article) }
                                    )
                                }
                            }
                        } label: {
                            CategoryHeaderLabel(category: category, appState: appState)
                        }
                        .contextMenu {
                            Button {
                                Task {
                                    await appState.libraryService.downloadCategory(category)
                                }
                            } label: {
                                Label("Download Category Offline", systemImage: "arrow.down.circle")
                            }
                        }
                    }
                }
            }

            indexFooterSection
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #else
        .listStyle(.sidebar)
        #endif
    }

    private var emptyStateSection: some View {
        Section {
            VStack(spacing: 12) {
                if appState.isRefreshingIndex {
                    ProgressView()
                    Text("Indexing cp-algorithms.com locally…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "books.vertical")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("Local Index Not Loaded")
                        .font(.headline)
                    if let error = appState.indexRefreshError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }
                    Button("Download Search Index") {
                        Task {
                            await appState.refreshSearchIndex(force: true)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        }
    }

    private var indexFooterSection: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(appState.totalIndexedArticles) articles • \(appState.totalIndexedSections) sections")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let updatedAt = appState.indexUpdatedAt {
                        Text("Indexed \(updatedAt, style: .relative) ago")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                Spacer()
                Button {
                    Task {
                        await appState.refreshSearchIndex(force: true)
                    }
                } label: {
                    if appState.isRefreshingIndex {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .buttonStyle(.borderless)
                .help("Refresh local search index")
            }
        }
    }

    private func select(_ article: AlgorithmArticle) {
        appState.openArticle(article)
        onSelectArticle?(article)
    }
}

private struct CategoryHeaderLabel: View {
    let category: TopicCategory
    let appState: AppState

    private var downloadedCount: Int {
        let offline = appState.libraryService.offlineRelativePaths
        return category.allArticles.filter { offline.contains($0.relativePath) }.count
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: category.symbolName)
                .foregroundStyle(.tint)
                .frame(width: 20)
            Text(category.name)
                .font(.headline)
            Spacer()
            if downloadedCount > 0 {
                Label("\(downloadedCount)", systemImage: "arrow.down.circle.fill")
                    .font(.caption2)
                    .foregroundStyle(.green)
                    .labelStyle(.titleAndIcon)
            }
            Text("\(category.allArticles.count)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.quaternary, in: Capsule())
        }
    }
}

struct ArticleRowView: View {
    let article: AlgorithmArticle
    let appState: AppState
    let onSelect: () -> Void

    private var isSelected: Bool {
        appState.currentRelativePath == article.relativePath
    }

    private var isBookmarked: Bool {
        appState.libraryService.isBookmarked(url: article.url)
    }

    private var isDownloaded: Bool {
        appState.libraryService.isDownloaded(relativePath: article.relativePath)
    }

    private var isDownloading: Bool {
        appState.libraryService.downloadingPaths.contains(article.relativePath)
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                Text(article.title)
                    .font(.subheadline)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 4)

                if isBookmarked {
                    Image(systemName: "bookmark.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                if isDownloading {
                    ProgressView()
                        .controlSize(.mini)
                } else if isDownloaded {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
        .contextMenu {
            Button {
                appState.libraryService.toggleBookmark(
                    url: article.url,
                    title: article.title,
                    categoryBreadcrumb: article.breadcrumb
                )
            } label: {
                Label(
                    isBookmarked ? "Remove Bookmark" : "Bookmark Article",
                    systemImage: isBookmarked ? "bookmark.slash" : "bookmark"
                )
            }

            if isDownloaded {
                Button {
                    if let offline = appState.libraryService.offlineArticle(for: article.relativePath) {
                        appState.openOfflineArticle(offline)
                    }
                } label: {
                    Label("Open Offline Copy", systemImage: "doc.text.fill")
                }

                Button(role: .destructive) {
                    appState.libraryService.deleteOfflineArticle(id: article.relativePath)
                } label: {
                    Label("Remove Offline Download", systemImage: "trash")
                }
            } else {
                Button {
                    Task {
                        await appState.libraryService.downloadArticle(
                            relativePath: article.relativePath,
                            title: article.title,
                            categoryBreadcrumb: article.breadcrumb
                        )
                    }
                } label: {
                    Label("Download for Offline", systemImage: "arrow.down.circle")
                }
            }
        }
    }
}
