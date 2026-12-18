import SwiftUI

struct OfflineNotesView: View {
    @Bindable var appState: AppState
    var usesNavigationSearchBar: Bool = false
    var onSelectOffline: ((OfflineArticle) -> Void)?

    @State private var searchText: String = ""
    @State private var editingArticle: OfflineArticle?

    private var formattedStorageSize: String {
        ByteCountFormatter.string(fromByteCount: appState.libraryService.totalOfflineBytes, countStyle: .file)
    }

    private var trimmedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool {
        !trimmedSearchText.isEmpty
    }

    var body: some View {
        Group {
            if usesNavigationSearchBar {
                offlineContent
                    #if os(iOS)
                    .searchable(
                        text: $searchText,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search offline documents & notes…"
                    )
                    #else
                    .searchable(text: $searchText, prompt: "Search offline documents & notes…")
                    #endif
            } else {
                offlineContent
            }
        }
        .task {
            await appState.libraryService.warmOfflineSearchCache()
        }
        .onChange(of: appState.libraryService.offlineArticles.count) { _, _ in
            Task {
                await appState.libraryService.warmOfflineSearchCache()
            }
        }
        .sheet(item: $editingArticle) { article in
            StudyNoteEditorSheet(
                title: article.title,
                subtitle: article.categoryBreadcrumb,
                noteText: article.personalNote
            ) { newNote in
                appState.libraryService.updateOfflineNote(id: article.id, note: newNote)
            }
            .preferredColorScheme(appState.preferredColorScheme)
        }
    }

    private var offlineContent: some View {
        VStack(spacing: 0) {
            if !usesNavigationSearchBar && !appState.libraryService.offlineArticles.isEmpty {
                InlineSearchField(text: $searchText, prompt: "Search offline documents & notes…")
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }

            List {
                if !isSearching {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label("Offline Library", systemImage: "internaldrive")
                                    .font(.headline)
                                Spacer()
                                Text(formattedStorageSize)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }

                            Text("\(appState.libraryService.offlineArticles.count) saved notes available without internet (including MathJax equations & code).")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            if let progress = appState.libraryService.batchDownloadProgress {
                                ProgressView(value: Double(progress.completed), total: Double(max(progress.total, 1))) {
                                    Text("Downloading \(progress.completed)/\(progress.total) articles…")
                                        .font(.caption2)
                                }
                            } else if let fundamentals = appState.categories.first(where: { $0.name.localizedCaseInsensitiveContains("Algebra") }) {
                                Button {
                                    Task {
                                        await appState.libraryService.downloadCategory(fundamentals)
                                    }
                                } label: {
                                    Label("Download Algebra Pack (\(fundamentals.allArticles.count))", systemImage: "arrow.down.circle")
                                        .font(.caption.weight(.medium))
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                if appState.libraryService.offlineArticles.isEmpty {
                    Section {
                        ContentUnavailableView {
                            Label("No Offline Notes", systemImage: "arrow.down.doc")
                        } description: {
                            Text("Download any algorithm from the reader toolbar or context menu to read and annotate offline.")
                        }
                    }
                } else if isSearching {
                    let hits = appState.libraryService.searchOfflineArticles(query: searchText)
                    if hits.isEmpty {
                        Section {
                            ContentUnavailableView.search(text: searchText)
                        }
                    } else {
                        Section("Matching Offline Documents (\(hits.count))") {
                            ForEach(hits) { hit in
                                offlineRowButton(
                                    offline: hit.article,
                                    snippet: hit.snippet,
                                    matchSource: hit.matchSource
                                )
                            }
                        }
                    }
                } else {
                    Section("Downloaded Notes") {
                        ForEach(appState.libraryService.offlineArticles) { offline in
                            offlineRowButton(offline: offline, snippet: nil, matchSource: nil)
                        }
                    }
                }
            }
            #if os(iOS)
            .listStyle(.insetGrouped)
            #else
            .listStyle(.sidebar)
            #endif
        }
    }

    private func offlineRowButton(offline: OfflineArticle, snippet: String?, matchSource: String?) -> some View {
        Button {
            appState.openOfflineArticle(offline)
            onSelectOffline?(offline)
        } label: {
            OfflineArticleRow(offline: offline, snippet: snippet, matchSource: matchSource)
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                appState.libraryService.deleteOfflineArticle(id: offline.id)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
        .contextMenu {
            Button {
                editingArticle = offline
            } label: {
                Label(
                    offline.personalNote.isEmpty ? "Add Study Note" : "Edit Study Note",
                    systemImage: "square.and.pencil"
                )
            }

            Button {
                Task {
                    await appState.libraryService.downloadArticle(
                        relativePath: offline.id,
                        title: offline.title,
                        categoryBreadcrumb: offline.categoryBreadcrumb
                    )
                }
            } label: {
                Label("Re-download Latest", systemImage: "arrow.clockwise")
            }

            Button(role: .destructive) {
                appState.libraryService.deleteOfflineArticle(id: offline.id)
            } label: {
                Label("Remove Offline Copy", systemImage: "trash")
            }
        }
    }
}

private struct OfflineArticleRow: View {
    let offline: OfflineArticle
    var snippet: String? = nil
    var matchSource: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)

                Text(offline.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)

                Spacer(minLength: 4)

                Text(ByteCountFormatter.string(fromByteCount: offline.byteSize, countStyle: .file))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }

            HStack(spacing: 6) {
                Text(offline.categoryBreadcrumb)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if !offline.problemLinks.isEmpty {
                    Text("• \(offline.problemLinks.count) problems")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if let matchSource {
                    Text(matchSource)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.tint.opacity(0.14), in: Capsule())
                        .foregroundStyle(.tint)
                }
            }

            if let snippet, !snippet.isEmpty {
                Text(snippet)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .padding(.top, 2)
            } else if !offline.personalNote.isEmpty {
                Text(offline.personalNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}
