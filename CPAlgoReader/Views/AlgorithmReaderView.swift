import SwiftUI
import WebKit

struct AlgorithmReaderView: View {
    @Bindable var appState: AppState

    @State private var isShowingProblemsSheet = false
    @State private var isShowingNoteEditor = false

    private var readerBackgroundColor: Color {
        appState.isDarkModeActive
            ? Color(red: 0x12 / 255.0, green: 0x13 / 255.0, blue: 0x18 / 255.0)
            : .white
    }

    private var existingPersonalNote: String {
        if let offline = appState.libraryService.offlineArticle(for: appState.currentRelativePath),
           !offline.personalNote.isEmpty {
            return offline.personalNote
        }
        if let bookmark = appState.libraryService.bookmark(for: appState.currentArticleURL),
           !bookmark.personalNote.isEmpty {
            return bookmark.personalNote
        }
        return ""
    }

    var body: some View {
        VStack(spacing: 0) {
            if appState.page.isLoading {
                ProgressView(value: max(0.05, appState.page.estimatedProgress))
                    .progressViewStyle(.linear)
                    .tint(.accentColor)
            }

            if let errorBanner = appState.readerErrorBanner {
                readerBanner(
                    text: errorBanner,
                    systemImage: "wifi.exclamationmark",
                    tint: .orange,
                    dismissAction: { appState.readerErrorBanner = nil }
                )
            } else if appState.isViewingOfflineCopy {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(.green)
                    Text("Viewing Offline Note")
                        .font(.caption.weight(.medium))
                    Spacer()
                    Button("Switch to Live") {
                        appState.toggleOfflineVsLiveMode()
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderless)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.green.opacity(0.12))
            }

            if !existingPersonalNote.isEmpty {
                Button {
                    isShowingNoteEditor = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "note.text")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Text(existingPersonalNote)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer()
                        Text("Edit Note")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.orange.opacity(0.10))
                }
                .buttonStyle(.plain)
            }

            WebView(appState.page)
                .webViewContentBackground(.hidden)
                .background(readerBackgroundColor)
                .webViewBackForwardNavigationGestures(.enabled)
                .webViewTextSelection(.enabled)
                .webViewMagnificationGestures(.enabled)
                .webViewLinkPreviews(.enabled)
                .findNavigator(isPresented: $appState.isShowingFindNavigator)
        }
        .navigationTitle(appState.currentArticleTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                BackForwardMenuButton(
                    items: appState.page.backForwardList.backList.reversed(),
                    title: "Back",
                    systemImage: "chevron.backward"
                ) { item in
                    appState.page.load(item)
                }

                BackForwardMenuButton(
                    items: appState.page.backForwardList.forwardList,
                    title: "Forward",
                    systemImage: "chevron.forward"
                ) { item in
                    appState.page.load(item)
                }
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    if appState.page.isLoading {
                        appState.page.stopLoading()
                    } else {
                        appState.page.reload()
                    }
                } label: {
                    Label(
                        appState.page.isLoading ? "Stop" : "Reload",
                        systemImage: appState.page.isLoading ? "xmark" : "arrow.clockwise"
                    )
                }
                .help(appState.page.isLoading ? "Stop loading" : "Reload page")

                Button {
                    appState.toggleBookmarkCurrentArticle()
                } label: {
                    Label(
                        appState.isCurrentArticleBookmarked ? "Bookmarked" : "Bookmark",
                        systemImage: appState.isCurrentArticleBookmarked ? "bookmark.fill" : "bookmark"
                    )
                    .foregroundStyle(appState.isCurrentArticleBookmarked ? .orange : .primary)
                }
                .help(appState.isCurrentArticleBookmarked ? "Remove bookmark" : "Bookmark this article")

                offlineActionControl

                Button {
                    isShowingProblemsSheet = true
                } label: {
                    Label {
                        Text(appState.activePageProblems.isEmpty ? "Links" : "Links (\(appState.activePageProblems.count))")
                    } icon: {
                        Image(systemName: "link.badge.plus")
                    }
                }
                .disabled(appState.activePageProblems.isEmpty)
                .help("Open practice problems & external links on this page")

                Menu {
                    Toggle(isOn: Binding(
                        get: { appState.isCleanReaderMode },
                        set: { _ in appState.toggleCleanReaderMode() }
                    )) {
                        Label("Clean Reader Mode", systemImage: "doc.plaintext")
                    }

                    Menu {
                        Picker("Appearance", selection: $appState.appearance) {
                            ForEach(AppAppearance.allCases) { mode in
                                Label(mode.rawValue, systemImage: mode.symbolName)
                                    .tag(mode)
                            }
                        }
                    } label: {
                        Label("Appearance (\(appState.appearance.rawValue))", systemImage: appState.appearance.symbolName)
                    }

                    Button {
                        isShowingNoteEditor = true
                    } label: {
                        Label(
                            existingPersonalNote.isEmpty ? "Add Study Note" : "Edit Study Note",
                            systemImage: "square.and.pencil"
                        )
                    }

                    Button {
                        appState.isShowingFindNavigator = true
                    } label: {
                        Label("Find in Article", systemImage: "text.magnifyingglass")
                    }

                    ShareLink(item: appState.currentArticleURL) {
                        Label("Share Article Link", systemImage: "square.and.arrow.up")
                    }

                    Divider()

                    Button {
                        appState.isShowingIndexSettings = true
                    } label: {
                        Label("Search Index & Offline Settings", systemImage: "gearshape")
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $isShowingProblemsSheet) {
            PracticeProblemsSheet(
                articleTitle: appState.currentArticleTitle,
                problems: appState.activePageProblems,
                appState: appState
            )
            .preferredColorScheme(appState.preferredColorScheme)
        }
        .sheet(isPresented: $isShowingNoteEditor) {
            StudyNoteEditorSheet(
                title: appState.currentArticleTitle,
                subtitle: appState.currentBreadcrumb,
                noteText: existingPersonalNote
            ) { newNote in
                saveStudyNote(newNote)
            }
            .preferredColorScheme(appState.preferredColorScheme)
        }
    }

    @ViewBuilder
    private var offlineActionControl: some View {
        if appState.isCurrentArticleDownloading {
            ProgressView()
                .controlSize(.small)
                .help("Downloading article for offline reading…")
        } else if appState.isCurrentArticleDownloaded {
            Menu {
                Button {
                    appState.toggleOfflineVsLiveMode()
                } label: {
                    Label(
                        appState.isViewingOfflineCopy ? "Switch to Live Website" : "Open Offline Copy",
                        systemImage: appState.isViewingOfflineCopy ? "globe" : "doc.text.fill"
                    )
                }

                Button {
                    isShowingNoteEditor = true
                } label: {
                    Label("Edit Study Note", systemImage: "square.and.pencil")
                }

                Button {
                    appState.downloadCurrentArticleOffline()
                } label: {
                    Label("Re-download Latest", systemImage: "arrow.clockwise")
                }

                Divider()

                Button(role: .destructive) {
                    appState.libraryService.deleteOfflineArticle(id: appState.currentRelativePath)
                    if appState.isViewingOfflineCopy {
                        appState.toggleOfflineVsLiveMode()
                    }
                } label: {
                    Label("Remove Offline Copy", systemImage: "trash")
                }
            } label: {
                Label("Offline Ready", systemImage: "arrow.down.circle.fill")
                    .foregroundStyle(.green)
            }
            .help("Offline copy options")
        } else {
            Button {
                appState.downloadCurrentArticleOffline()
            } label: {
                Label("Download Offline", systemImage: "arrow.down.circle")
            }
            .help("Download article & math for offline reading")
        }
    }

    private func readerBanner(
        text: String,
        systemImage: String,
        tint: Color,
        dismissAction: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
            Text(text)
                .font(.caption)
                .lineLimit(2)
            Spacer()
            Button {
                dismissAction()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(tint.opacity(0.12))
    }

    private func saveStudyNote(_ note: String) {
        let rel = appState.currentRelativePath
        if appState.libraryService.isDownloaded(relativePath: rel) {
            appState.libraryService.updateOfflineNote(id: rel, note: note)
        }

        if let bookmark = appState.libraryService.bookmark(for: appState.currentArticleURL) {
            appState.libraryService.updateBookmarkNote(id: bookmark.id, note: note)
        } else if !note.isEmpty && !appState.libraryService.isDownloaded(relativePath: rel) {
            // Automatically bookmark the article if adding a study note without an offline download
            appState.libraryService.toggleBookmark(
                url: appState.currentArticleURL,
                title: appState.currentArticleTitle,
                categoryBreadcrumb: appState.currentBreadcrumb
            )
            if let created = appState.libraryService.bookmark(for: appState.currentArticleURL) {
                appState.libraryService.updateBookmarkNote(id: created.id, note: note)
            }
        }
    }
}

private struct BackForwardMenuButton: View {
    let items: [WebPage.BackForwardList.Item]
    let title: String
    let systemImage: String
    let onSelect: (WebPage.BackForwardList.Item) -> Void

    var body: some View {
        Menu {
            ForEach(items) { item in
                Button(item.title ?? item.url.absoluteString) {
                    onSelect(item)
                }
            }
        } label: {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
        } primaryAction: {
            if let first = items.first {
                onSelect(first)
            }
        }
        .disabled(items.isEmpty)
        .help(title)
    }
}

private struct PracticeProblemsSheet: View {
    let articleTitle: String
    let problems: [ExternalProblemLink]
    @Bindable var appState: AppState

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(problems) { problem in
                HStack(spacing: 12) {
                    Image(systemName: URLClassifier.platformSymbol(for: problem.platformName))
                        .font(.title3)
                        .foregroundStyle(.tint)
                        .frame(width: 28)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(problem.title)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(2)

                        HStack(spacing: 6) {
                            Text(problem.platformName)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.quaternary, in: Capsule())

                            Text(problem.urlString)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }

                    Spacer()

                    if let url = problem.url {
                        Button {
                            appState.libraryService.toggleBookmark(
                                url: url,
                                title: problem.title,
                                categoryBreadcrumb: "\(problem.platformName) • \(articleTitle)"
                            )
                        } label: {
                            Image(
                                systemName: appState.libraryService.isBookmarked(url: url)
                                    ? "bookmark.fill"
                                    : "bookmark"
                            )
                            .foregroundStyle(appState.libraryService.isBookmarked(url: url) ? .orange : .secondary)
                        }
                        .buttonStyle(.borderless)
                        .help("Bookmark external link")
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    guard let url = problem.url else { return }
                    dismiss()
                    appState.activeExternalURL = url
                }
            }
            .navigationTitle("Practice Problems & Links")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 420)
        #endif
    }
}
