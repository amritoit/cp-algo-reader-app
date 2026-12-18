import SwiftUI

struct RecentHistoryView: View {
    @Bindable var appState: AppState
    var onSelectHistory: ((RecentHistoryItem) -> Void)?

    var body: some View {
        Group {
            if appState.libraryService.recentHistory.isEmpty {
                ContentUnavailableView {
                    Label("No Recent Articles", systemImage: "clock")
                } description: {
                    Text("Articles you read will appear here so you can jump right back in.")
                }
            } else {
                List {
                    Section {
                        ForEach(appState.libraryService.recentHistory) { item in
                            Button {
                                if let url = URL(string: item.urlString) {
                                    appState.openURL(url, titleHint: item.title)
                                }
                                onSelectHistory?(item)
                            } label: {
                                RecentHistoryRow(item: item, appState: appState)
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        HStack {
                            Text("Recently Viewed")
                            Spacer()
                            Button("Clear", role: .destructive) {
                                appState.libraryService.clearHistory()
                            }
                            .font(.caption)
                            .buttonStyle(.borderless)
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
    }
}

private struct RecentHistoryRow: View {
    let item: RecentHistoryItem
    let appState: AppState

    private var isBookmarked: Bool {
        guard let url = URL(string: item.urlString) else { return false }
        return appState.libraryService.isBookmarked(url: url)
    }

    private var isDownloaded: Bool {
        guard let rel = URLClassifier.relativePath(for: item.urlString) else { return false }
        return appState.libraryService.isDownloaded(relativePath: rel)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(item.title)
                    .font(.subheadline.weight(.medium))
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

            HStack(spacing: 6) {
                Text(item.categoryBreadcrumb)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("•")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Text(item.visitedAt, style: .relative)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}
