import SwiftUI

struct LocalSearchView: View {
    @Bindable var appState: AppState
    var onSelectHit: ((SearchHit) -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            Picker("Scope", selection: $appState.searchScope) {
                ForEach(SearchScope.allCases) { scope in
                    Text(scope.rawValue).tag(scope)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            let hits = appState.searchResults
            if appState.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView {
                    Label("Search Algorithms", systemImage: "magnifyingglass")
                } description: {
                    Text("Search across \(appState.totalIndexedArticles) articles and \(appState.totalIndexedSections) sections locally, even offline.")
                }
            } else if hits.isEmpty {
                ContentUnavailableView.search(text: appState.searchQuery)
            } else {
                List(hits) { hit in
                    Button {
                        appState.openSearchHit(hit)
                        onSelectHit?(hit)
                    } label: {
                        SearchHitRow(hit: hit, appState: appState)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        let url = hit.document.url
                        let isBookmarked = appState.libraryService.isBookmarked(url: url)
                        Button {
                            appState.libraryService.toggleBookmark(
                                url: url,
                                title: hit.document.articleTitle,
                                categoryBreadcrumb: hit.document.breadcrumb
                            )
                        } label: {
                            Label(
                                isBookmarked ? "Remove Bookmark" : "Bookmark",
                                systemImage: isBookmarked ? "bookmark.slash" : "bookmark"
                            )
                        }

                        if !appState.libraryService.isDownloaded(relativePath: hit.document.articleRelativePath) {
                            Button {
                                Task {
                                    await appState.libraryService.downloadArticle(
                                        relativePath: hit.document.articleRelativePath,
                                        title: hit.document.articleTitle,
                                        categoryBreadcrumb: hit.document.breadcrumb
                                    )
                                }
                            } label: {
                                Label("Download Offline", systemImage: "arrow.down.circle")
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .task(id: appState.searchScope == .offlineOnly ? appState.libraryService.offlineArticles.count : -1) {
            if appState.searchScope == .offlineOnly {
                await appState.libraryService.warmOfflineSearchCache()
            }
        }
    }
}

private struct SearchHitRow: View {
    let hit: SearchHit
    let appState: AppState

    private var isDownloaded: Bool {
        appState.libraryService.isDownloaded(relativePath: hit.document.articleRelativePath)
    }

    private var isBookmarked: Bool {
        appState.libraryService.isBookmarked(url: hit.document.url)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: hit.document.isArticleRoot ? "doc.text.fill" : "number")
                    .font(.caption)
                    .foregroundStyle(hit.document.isArticleRoot ? Color.accentColor : Color.secondary)

                Text(hit.document.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)

                Spacer(minLength: 4)

                if isBookmarked {
                    Image(systemName: "bookmark.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                if isDownloaded {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(.green)
                }
            }

            Text(hit.document.breadcrumb)
                .font(.caption2)
                .foregroundStyle(.secondary)

            if !hit.snippet.isEmpty {
                Text(hit.snippet)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            if !hit.document.tags.isEmpty {
                HStack(spacing: 4) {
                    ForEach(hit.document.tags, id: \.self) { tag in
                        Text(tag)
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
