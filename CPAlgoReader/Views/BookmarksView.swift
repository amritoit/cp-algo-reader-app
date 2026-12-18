import SwiftUI

struct BookmarksView: View {
    enum Filter: String, CaseIterable, Identifiable {
        case all = "All"
        case articles = "Articles"
        case problems = "External"

        var id: String { rawValue }
    }

    @Bindable var appState: AppState
    var usesNavigationSearchBar: Bool = false
    var onSelectBookmark: ((BookmarkItem) -> Void)?

    @State private var filter: Filter = .all
    @State private var searchText: String = ""
    @State private var editingBookmark: BookmarkItem?

    private var trimmedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredBookmarks: [BookmarkItem] {
        let typeFiltered = appState.libraryService.bookmarks.filter { item in
            switch filter {
            case .all: true
            case .articles: !item.isExternal
            case .problems: item.isExternal
            }
        }
        return appState.libraryService.searchBookmarks(query: searchText, items: typeFiltered)
    }

    var body: some View {
        Group {
            if usesNavigationSearchBar {
                bookmarksContent
                    #if os(iOS)
                    .searchable(
                        text: $searchText,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search bookmarks & notes…"
                    )
                    #else
                    .searchable(text: $searchText, prompt: "Search bookmarks & notes…")
                    #endif
            } else {
                bookmarksContent
            }
        }
        .sheet(item: $editingBookmark) { item in
            StudyNoteEditorSheet(
                title: item.title,
                subtitle: item.categoryBreadcrumb,
                noteText: item.personalNote
            ) { newNote in
                appState.libraryService.updateBookmarkNote(id: item.id, note: newNote)
            }
            .preferredColorScheme(appState.preferredColorScheme)
        }
    }

    private var bookmarksContent: some View {
        VStack(spacing: 0) {
            if !appState.libraryService.bookmarks.isEmpty {
                if !usesNavigationSearchBar {
                    InlineSearchField(text: $searchText, prompt: "Search bookmarks & notes…")
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                }

                Picker("Filter", selection: $filter) {
                    ForEach(Filter.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }

            if appState.libraryService.bookmarks.isEmpty {
                ContentUnavailableView {
                    Label("No Bookmarks Yet", systemImage: "bookmark")
                } description: {
                    Text("Bookmark algorithms or Codeforces practice problems to return to them anytime.")
                }
            } else if filteredBookmarks.isEmpty {
                if !trimmedSearchText.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    ContentUnavailableView {
                        Label("No \(filter.rawValue) Bookmarks", systemImage: "bookmark")
                    } description: {
                        Text("Switch the filter above to view your other saved bookmarks.")
                    }
                }
            } else {
                List {
                    ForEach(filteredBookmarks) { item in
                        Button {
                            appState.openBookmark(item)
                            onSelectBookmark?(item)
                        } label: {
                            BookmarkRowView(item: item, appState: appState)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                appState.libraryService.removeBookmark(id: item.id)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        .contextMenu {
                            Button {
                                editingBookmark = item
                            } label: {
                                Label(
                                    item.personalNote.isEmpty ? "Add Note" : "Edit Note",
                                    systemImage: "square.and.pencil"
                                )
                            }

                            if let rel = item.relativePathIfInternal,
                               !appState.libraryService.isDownloaded(relativePath: rel) {
                                Button {
                                    Task {
                                        await appState.libraryService.downloadArticle(
                                            relativePath: rel,
                                            title: item.title,
                                            categoryBreadcrumb: item.categoryBreadcrumb
                                        )
                                    }
                                } label: {
                                    Label("Download Offline", systemImage: "arrow.down.circle")
                                }
                            }

                            Button(role: .destructive) {
                                appState.libraryService.removeBookmark(id: item.id)
                            } label: {
                                Label("Remove Bookmark", systemImage: "bookmark.slash")
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
    }
}

struct InlineSearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                #if !os(macOS)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct BookmarkRowView: View {
    let item: BookmarkItem
    let appState: AppState

    private var hasOfflineCopy: Bool {
        guard let rel = item.relativePathIfInternal else { return false }
        return appState.libraryService.isDownloaded(relativePath: rel)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: item.isExternal ? "link.circle.fill" : "bookmark.fill")
                    .font(.caption)
                    .foregroundStyle(item.isExternal ? .blue : .orange)

                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)

                Spacer(minLength: 4)

                if hasOfflineCopy {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }

            HStack(spacing: 6) {
                Text(item.categoryBreadcrumb)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("•")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Text(item.createdAt, style: .date)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            if !item.personalNote.isEmpty {
                Text(item.personalNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
