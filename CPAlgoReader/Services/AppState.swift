import Foundation
import Observation
import SwiftUI
import WebKit

#if canImport(BackgroundTasks) && !os(macOS)
import BackgroundTasks
#endif

@Observable
@MainActor
final class ReaderNavigationDecider: WebPage.NavigationDeciding {
    var onExternalLink: ((URL) -> Void)?
    var onInternalOfflineRedirect: ((URL) -> Void)?
    var shouldPreferOffline: (() -> Bool)?

    func decidePolicy(
        for action: WebPage.NavigationAction,
        preferences: inout WebPage.NavigationPreferences
    ) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else {
            return .allow
        }

        // Allow about:blank / data / cpalgo-offline schemes directly
        if url.scheme == "about" || url.scheme == "data" || URLClassifier.isOfflineScheme(url) {
            return .allow
        }

        // Only intercept main-frame / new-window navigations
        let isMainOrNewWindow = action.target?.isMainFrame ?? true
        guard isMainOrNewWindow else {
            return .allow
        }

        if URLClassifier.isInternalCPAlgorithms(url) {
            if let shouldPreferOffline, shouldPreferOffline(),
               action.navigationType == .linkActivated {
                onInternalOfflineRedirect?(url)
                return .cancel
            }
            return .allow
        }

        // Route external competitive programming links (Codeforces, LeetCode, SPOJ, etc.)
        // to the smooth in-app external browser sheet instead of leaving the article.
        if url.scheme == "http" || url.scheme == "https" {
            onExternalLink?(url)
            return .cancel
        }

        return .allow
    }
}

@Observable
@MainActor
final class ExternalBrowserNavigationDecider: WebPage.NavigationDeciding {
    func decidePolicy(
        for action: WebPage.NavigationAction,
        preferences: inout WebPage.NavigationPreferences
    ) async -> WKNavigationActionPolicy {
        // Keep target="_blank" links inside the same in-app external browser
        if action.target == nil {
            return .allow
        }
        return .allow
    }
}

@Observable
@MainActor
final class AppState {
    enum SidebarSection: String, CaseIterable, Identifiable {
        case explore = "Explore"
        case bookmarks = "Bookmarks"
        case offline = "Offline"
        case recent = "Recent"

        var id: String { rawValue }

        var symbolName: String {
            switch self {
            case .explore: "books.vertical"
            case .bookmarks: "bookmark.fill"
            case .offline: "arrow.down.circle.fill"
            case .recent: "clock"
            }
        }
    }

    let libraryService: OfflineLibraryService
    let page: WebPage
    let navigationDecider: ReaderNavigationDecider
    private let userContentController: WKUserContentController

    private(set) var searchEngine = LocalSearchEngine()
    private(set) var indexUpdatedAt: Date?
    private(set) var isRefreshingIndex = false
    private(set) var indexRefreshError: String?

    var selectedSection: SidebarSection = .explore
    var searchQuery: String = ""
    var searchScope: SearchScope = .all

    var currentArticleURL: URL = CPAlgorithmsConstants.baseURL
    var currentArticleTitle: String = "Main Page"
    var isViewingOfflineCopy: Bool = false
    var isCleanReaderMode: Bool = true
    var appearance: AppAppearance {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: "appAppearance")
            rebuildReaderUserScripts()
            Task {
                await applyReaderModeCSS()
            }
        }
    }
    var systemColorScheme: ColorScheme = .light
    var activePageProblems: [ExternalProblemLink] = []
    var activeExternalURL: URL?
    var isShowingIndexSettings: Bool = false
    var isShowingFindNavigator: Bool = false
    var readerErrorBanner: String?

    var refreshSchedule: IndexRefreshSchedule {
        didSet {
            UserDefaults.standard.set(refreshSchedule.rawValue, forKey: "indexRefreshSchedule")
            scheduleNextBackgroundRefresh()
        }
    }

    #if os(macOS)
    private var macBackgroundScheduler: NSBackgroundActivityScheduler?
    #endif
    private var navigationObserverTask: Task<Void, Never>?

    init(libraryService: OfflineLibraryService? = nil) {
        let resolvedLibrary = libraryService ?? OfflineLibraryService()
        self.libraryService = resolvedLibrary

        let savedScheduleRaw = UserDefaults.standard.string(forKey: "indexRefreshSchedule")
        self.refreshSchedule = savedScheduleRaw.flatMap(IndexRefreshSchedule.init(rawValue:)) ?? .daily

        let savedAppearanceRaw = UserDefaults.standard.string(forKey: "appAppearance")
        self.appearance = savedAppearanceRaw.flatMap(AppAppearance.init(rawValue:)) ?? .system

        var configuration = WebPage.Configuration()
        if let scheme = URLScheme(CPAlgorithmsConstants.offlineScheme) {
            configuration.urlSchemeHandlers[scheme] = resolvedLibrary.makeSchemeHandler()
        }
        configuration.defaultNavigationPreferences.allowsContentJavaScript = true

        let decider = ReaderNavigationDecider()
        self.navigationDecider = decider
        self.userContentController = configuration.userContentController
        self.page = WebPage(configuration: configuration, navigationDecider: decider)
        rebuildReaderUserScripts()

        decider.onExternalLink = { [weak self] url in
            self?.activeExternalURL = url
        }
        decider.shouldPreferOffline = { [weak self] in
            self?.isViewingOfflineCopy ?? false
        }
        decider.onInternalOfflineRedirect = { [weak self] url in
            self?.openURL(url, preferOffline: true)
        }

        if let snapshot = resolvedLibrary.loadSearchIndexSnapshot() {
            self.indexUpdatedAt = snapshot.updatedAt
            self.searchEngine = LocalSearchEngine(documents: snapshot.documents, categories: snapshot.categories)
        }

        startObservingPageNavigations()
        configureMacBackgroundRefreshIfNeeded()
    }

    // MARK: - Search & Navigation Data

    var categories: [TopicCategory] {
        searchEngine.categories
    }

    var searchResults: [SearchHit] {
        let indexHits = searchEngine.search(
            query: searchQuery,
            scope: searchScope,
            offlinePaths: libraryService.offlineRelativePaths
        )
        guard searchScope == .offlineOnly else {
            return indexHits
        }

        let offlineHits = libraryService.searchOfflineArticles(query: searchQuery)
        let existingPaths = Set(indexHits.map(\.document.articleRelativePath))
        let supplementalHits: [SearchHit] = offlineHits.compactMap { offlineHit in
            guard !existingPaths.contains(offlineHit.article.id) else { return nil }
            let pathComponents = offlineHit.article.categoryBreadcrumb
                .components(separatedBy: " › ")
                .filter { !$0.isEmpty } + [offlineHit.article.title]
            let doc = SearchDocument(
                id: offlineHit.article.id,
                location: offlineHit.article.id,
                level: 1,
                title: offlineHit.article.title,
                plainText: offlineHit.snippet,
                path: pathComponents,
                tags: offlineHit.matchSource.map { [$0] } ?? []
            )
            return SearchHit(
                id: "offline-\(offlineHit.id)",
                document: doc,
                score: offlineHit.score,
                snippet: offlineHit.snippet
            )
        }
        return indexHits + supplementalHits
    }

    var totalIndexedArticles: Int {
        searchEngine.articlesByPath.count
    }

    var totalIndexedSections: Int {
        searchEngine.documents.count
    }

    var currentRelativePath: String {
        URLClassifier.relativePath(for: currentArticleURL) ?? "index.html"
    }

    var currentBreadcrumb: String {
        if let article = searchEngine.articlesByPath[currentRelativePath] {
            return article.breadcrumb
        }
        return "cp-algorithms"
    }

    var isCurrentArticleBookmarked: Bool {
        libraryService.isBookmarked(url: currentArticleURL)
    }

    var isCurrentArticleDownloaded: Bool {
        libraryService.isDownloaded(relativePath: currentRelativePath)
    }

    var isCurrentArticleDownloading: Bool {
        libraryService.downloadingPaths.contains(currentRelativePath)
    }

    // MARK: - Opening Content

    func openArticle(_ article: AlgorithmArticle) {
        openURL(article.url, titleHint: article.title, preferOffline: false)
    }

    func openSearchHit(_ hit: SearchHit) {
        openURL(
            hit.document.url,
            titleHint: hit.document.articleTitle,
            preferOffline: searchScope == .offlineOnly
        )
    }

    func openBookmark(_ bookmark: BookmarkItem) {
        guard let url = bookmark.url else { return }
        if bookmark.isExternal {
            activeExternalURL = url
        } else {
            openURL(url, titleHint: bookmark.title, preferOffline: false)
        }
    }

    func openOfflineArticle(_ offline: OfflineArticle) {
        let url = offline.offlineURL
        currentArticleURL = offline.url ?? CPAlgorithmsConstants.baseURL
        currentArticleTitle = offline.title
        isViewingOfflineCopy = true
        activePageProblems = offline.problemLinks
        readerErrorBanner = nil
        Task {
            await loadIntoPage(url)
        }
    }

    func openURL(_ url: URL, titleHint: String? = nil, preferOffline: Bool = false) {
        if !URLClassifier.isInternalCPAlgorithms(url) {
            activeExternalURL = url
            return
        }

        readerErrorBanner = nil

        if URLClassifier.isOfflineScheme(url) {
            isViewingOfflineCopy = true
            if let rel = URLClassifier.relativePath(for: url) {
                currentArticleURL = CPAlgorithmsConstants.articleURL(for: rel)
                if let offline = libraryService.offlineArticle(for: rel) {
                    currentArticleTitle = offline.title
                    activePageProblems = offline.problemLinks
                }
            }
            Task {
                await loadIntoPage(url)
            }
            return
        }

        let canonical = URL(string: URLClassifier.canonicalKey(for: url)) ?? url
        currentArticleURL = canonical
        if let titleHint, !titleHint.isEmpty {
            currentArticleTitle = titleHint
        } else if let rel = URLClassifier.relativePath(for: url),
                  let known = searchEngine.articlesByPath[rel] {
            currentArticleTitle = known.title
        }

        if preferOffline, let rel = URLClassifier.relativePath(for: url),
           libraryService.isDownloaded(relativePath: rel) {
            isViewingOfflineCopy = true
            let offlineURL = CPAlgorithmsConstants.offlineURL(for: url.fragment.map { "\(rel)#\($0)" } ?? rel)
            Task {
                await loadIntoPage(offlineURL)
            }
            return
        }

        isViewingOfflineCopy = false
        Task {
            await loadIntoPage(url)
        }
    }

    func toggleOfflineVsLiveMode() {
        let rel = currentRelativePath
        if isViewingOfflineCopy {
            openURL(CPAlgorithmsConstants.articleURL(for: rel), preferOffline: false)
        } else if libraryService.isDownloaded(relativePath: rel) {
            openURL(CPAlgorithmsConstants.offlineURL(for: rel), preferOffline: true)
        }
    }

    func toggleBookmarkCurrentArticle() {
        libraryService.toggleBookmark(
            url: currentArticleURL,
            title: currentArticleTitle,
            categoryBreadcrumb: currentBreadcrumb
        )
    }

    func downloadCurrentArticleOffline() {
        let rel = currentRelativePath
        let title = currentArticleTitle
        let breadcrumb = currentBreadcrumb
        Task {
            await libraryService.downloadArticle(
                relativePath: rel,
                title: title,
                categoryBreadcrumb: breadcrumb
            )
        }
    }

    func toggleCleanReaderMode() {
        isCleanReaderMode.toggle()
        rebuildReaderUserScripts()
        Task {
            await applyReaderModeCSS()
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch appearance {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var isDarkModeActive: Bool {
        switch appearance {
        case .dark: true
        case .light: false
        case .system: systemColorScheme == .dark
        }
    }

    func updateSystemColorScheme(_ newScheme: ColorScheme) {
        guard systemColorScheme != newScheme else { return }
        systemColorScheme = newScheme
        if appearance == .system {
            rebuildReaderUserScripts()
            Task {
                await applyReaderModeCSS()
            }
        }
    }

    func toggleDarkMode() {
        appearance = isDarkModeActive ? .light : .dark
    }

    func loadInitialContentIfNeeded() {
        if page.url == nil {
            openURL(CPAlgorithmsConstants.baseURL, titleHint: "Main Page")
        }
        Task {
            await refreshSearchIndexIfNeeded()
        }
    }

    // MARK: - Page Navigation & DOM Integration

    private func loadIntoPage(_ url: URL) async {
        do {
            for try await _ in page.load(url) { }
        } catch is CancellationError {
            return
        } catch {
            // Automatic seamless fallback to offline copy when network fails!
            if !URLClassifier.isOfflineScheme(url),
               let rel = URLClassifier.relativePath(for: url),
               let offline = libraryService.offlineArticle(for: rel) {
                readerErrorBanner = "Network unavailable — showing your saved offline copy."
                openOfflineArticle(offline)
            } else {
                readerErrorBanner = error.localizedDescription
            }
        }
    }

    private func startObservingPageNavigations() {
        navigationObserverTask?.cancel()
        navigationObserverTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                do {
                    for try await event in page.navigations {
                        switch event {
                        case .committed:
                            await applyReaderModeCSS()
                        case .finished:
                            await handlePageFinishedLoading()
                        default:
                            break
                        }
                    }
                } catch is CancellationError {
                    break
                } catch {
                    // Restart observing after a transient navigation failure/cancellation
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
        }
    }

    private func handlePageFinishedLoading() async {
        if let loadedURL = page.url {
            if URLClassifier.isOfflineScheme(loadedURL) {
                isViewingOfflineCopy = true
                if let rel = URLClassifier.relativePath(for: loadedURL) {
                    currentArticleURL = CPAlgorithmsConstants.articleURL(for: rel)
                }
            } else if URLClassifier.isInternalCPAlgorithms(loadedURL) {
                isViewingOfflineCopy = false
                currentArticleURL = URL(string: URLClassifier.canonicalKey(for: loadedURL)) ?? loadedURL
            }
        }

        let rawTitle = page.title
            .replacingOccurrences(of: " - Algorithms for Competitive Programming", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !rawTitle.isEmpty {
            currentArticleTitle = rawTitle
        }

        libraryService.recordVisit(
            url: currentArticleURL,
            title: currentArticleTitle,
            categoryBreadcrumb: currentBreadcrumb
        )

        await applyReaderModeCSS()
        await extractPracticeProblemsFromDOM()
    }

    private func rebuildReaderUserScripts() {
        userContentController.removeAllUserScripts()
        let scriptSource = readerThemeJavaScript()
        let startScript = WKUserScript(
            source: scriptSource,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        let endScript = WKUserScript(
            source: scriptSource,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        userContentController.addUserScript(startScript)
        userContentController.addUserScript(endScript)
    }

    func applyReaderModeCSS() async {
        _ = try? await page.callJavaScript(readerThemeJavaScript())
    }

    private func readerThemeJavaScript() -> String {
        let css = """
        .md-header, .md-tabs, .md-sidebar--primary, .md-sidebar--secondary, .md-footer, #donation-banner, .donation-banner {
            display: none !important;
        }
        .md-main__inner {
            margin-top: 0 !important;
            padding-top: 0.75rem !important;
            max-width: 900px !important;
        }
        .md-content {
            margin-left: auto !important;
            margin-right: auto !important;
            max-width: 900px !important;
        }
        .md-content__inner {
            padding-top: 0.5rem !important;
        }
        """

        let darkThemeCSS = """
        :root, [data-md-color-scheme="slate"], [data-md-color-scheme="default"] {
            color-scheme: dark !important;
            --md-default-bg-color: #121318 !important;
            --md-default-fg-color: #E8EAF0 !important;
            --md-default-fg-color--light: #B8C0D0 !important;
            --md-default-fg-color--lighter: #8E97AB !important;
            --md-default-fg-color--lightest: #262A36 !important;
            --md-code-bg-color: #1B1E26 !important;
            --md-code-fg-color: #E2E6F0 !important;
            --md-typeset-color: #E8EAF0 !important;
            --md-typeset-a-color: #70A8FF !important;
            --md-accent-fg-color: #8AB8FF !important;
            --md-admonition-bg-color: #191D26 !important;
        }
        html, body, .md-container, .md-main, .md-main__inner, .md-content, .md-content__inner, article {
            background-color: #121318 !important;
            color: #E8EAF0 !important;
        }
        .md-typeset h1, .md-typeset h2, .md-typeset h3, .md-typeset h4, .md-typeset h5, .md-typeset h6,
        h1, h2, h3, h4, h5, h6 {
            color: #F4F6FB !important;
        }
        .md-typeset a, article a {
            color: #70A8FF !important;
        }
        .md-typeset a:visited, article a:visited {
            color: #B39DFF !important;
        }
        .md-typeset code, .md-typeset pre, .md-typeset pre > code,
        pre, code, .highlight, .highlight pre, .highlighttable, .highlighttable td {
            background-color: #1B1E26 !important;
            color: #E2E6F0 !important;
            border-color: #2D3240 !important;
        }
        .md-typeset blockquote, blockquote {
            color: #B8C0D0 !important;
            border-left-color: #4E6794 !important;
            background-color: rgba(255, 255, 255, 0.03) !important;
        }
        .md-typeset table:not([class]), table {
            background-color: #171A21 !important;
            border-color: #2D3240 !important;
        }
        .md-typeset table:not([class]) th, th {
            background-color: #1F2430 !important;
            color: #F0F3FA !important;
            border-color: #2D3240 !important;
        }
        .md-typeset table:not([class]) td, td {
            background-color: #151820 !important;
            color: #E2E6F0 !important;
            border-color: #2D3240 !important;
        }
        .md-typeset .admonition, .md-typeset details, .admonition, details {
            background-color: #191D26 !important;
            color: #E8EAF0 !important;
            border-color: #34435E !important;
        }
        .md-typeset hr, hr {
            border-color: #2D3240 !important;
        }
        mjx-container, mjx-math, mjx-container svg {
            color: #E8EAF0 !important;
        }
        article img {
            background-color: rgba(255, 255, 255, 0.90);
            border-radius: 8px;
            padding: 4px;
        }
        """

        let cleanEnabled = isCleanReaderMode ? "true" : "false"
        let darkEnabled = isDarkModeActive ? "true" : "false"

        return """
        (function() {
            window.__cpalgoState = {
                clean: \(cleanEnabled),
                dark: \(darkEnabled),
                cleanCSS: \(jsonQuoted(css)),
                darkCSS: \(jsonQuoted(darkThemeCSS))
            };

            function applyAll() {
                const state = window.__cpalgoState;
                if (!state) return;
                const container = document.head || document.documentElement;
                if (!container) return;

                let readerStyle = document.getElementById('cpalgo-reader-style');
                if (state.clean) {
                    if (!readerStyle) {
                        readerStyle = document.createElement('style');
                        readerStyle.id = 'cpalgo-reader-style';
                        container.appendChild(readerStyle);
                    }
                    if (readerStyle.textContent !== state.cleanCSS) {
                        readerStyle.textContent = state.cleanCSS;
                    }
                } else if (readerStyle) {
                    readerStyle.remove();
                }

                const schemeAttr = state.dark ? 'slate' : 'default';
                if (document.documentElement) {
                    document.documentElement.style.colorScheme = state.dark ? 'dark' : 'light';
                    if (document.documentElement.getAttribute('data-md-color-scheme') !== schemeAttr) {
                        document.documentElement.setAttribute('data-md-color-scheme', schemeAttr);
                    }
                }
                if (document.body && document.body.getAttribute('data-md-color-scheme') !== schemeAttr) {
                    document.body.setAttribute('data-md-color-scheme', schemeAttr);
                }

                let themeStyle = document.getElementById('cpalgo-theme-style');
                if (state.dark) {
                    if (!themeStyle) {
                        themeStyle = document.createElement('style');
                        themeStyle.id = 'cpalgo-theme-style';
                        container.appendChild(themeStyle);
                    }
                    if (themeStyle.textContent !== state.darkCSS) {
                        themeStyle.textContent = state.darkCSS;
                    }
                } else if (themeStyle) {
                    themeStyle.remove();
                }
            }

            window.__cpalgoApplyTheme = applyAll;
            applyAll();

            if (!window.__cpalgoThemeListenersInstalled) {
                window.__cpalgoThemeListenersInstalled = true;
                document.addEventListener('DOMContentLoaded', applyAll);
                window.addEventListener('popstate', applyAll);
                window.addEventListener('hashchange', applyAll);

                const observer = new MutationObserver(function() {
                    if (window.__cpalgoApplying) return;
                    window.__cpalgoApplying = true;
                    try { applyAll(); } finally { window.__cpalgoApplying = false; }
                });
                const root = document.documentElement;
                if (root) {
                    observer.observe(root, {
                        attributes: true,
                        attributeFilter: ['data-md-color-scheme'],
                        subtree: true
                    });
                    if (document.head) {
                        observer.observe(document.head, { childList: true });
                    }
                }
            }
        })();
        """
    }

    private func extractPracticeProblemsFromDOM() async {
        let js = """
        const article = document.querySelector('article');
        if (!article) return [];
        const links = Array.from(article.querySelectorAll('a[href^="http"]'));
        const results = [];
        const seen = new Set();
        for (const a of links) {
            const href = a.href;
            if (!href || seen.has(href)) continue;
            if (href.includes('cp-algorithms.com') || href.includes('zensical.org') || href.includes('creativecommons.org') || href.includes('e-maxx.ru')) continue;
            if (href.includes('github.com/cp-algorithms')) continue;
            const text = (a.innerText || a.textContent || '').trim();
            if (!text) continue;
            seen.add(href);
            results.push({ title: text, url: href });
        }
        return results;
        """

        guard let raw = try? await page.callJavaScript(js) as? [[String: Any]] else {
            return
        }

        var extracted: [ExternalProblemLink] = []
        for entry in raw {
            guard let title = entry["title"] as? String,
                  let urlString = entry["url"] as? String,
                  let url = URL(string: urlString) else {
                continue
            }
            extracted.append(
                ExternalProblemLink(
                    id: urlString,
                    title: title,
                    urlString: urlString,
                    platformName: URLClassifier.platformName(for: url)
                )
            )
        }
        activePageProblems = extracted
    }

    private func jsonQuoted(_ string: String) -> String {
        guard let data = try? JSONEncoder().encode(string),
              let encoded = String(data: data, encoding: .utf8) else {
            return "\"\""
        }
        return encoded
    }

    // MARK: - Search Index Refresh (On-Demand & Background)

    func refreshSearchIndexIfNeeded() async {
        if searchEngine.documents.isEmpty {
            await refreshSearchIndex(force: true)
            return
        }
        guard let interval = refreshSchedule.intervalSeconds,
              let lastUpdate = indexUpdatedAt else {
            return
        }
        if Date().timeIntervalSince(lastUpdate) >= interval {
            await refreshSearchIndex(force: false)
        }
    }

    func refreshSearchIndex(force: Bool) async {
        guard !isRefreshingIndex else { return }
        if !force, let interval = refreshSchedule.intervalSeconds,
           let lastUpdate = indexUpdatedAt,
           Date().timeIntervalSince(lastUpdate) < interval {
            return
        }

        isRefreshingIndex = true
        indexRefreshError = nil
        defer { isRefreshingIndex = false }

        do {
            let snapshot = try await SearchIndexBuilder.fetchAndBuild()
            libraryService.saveSearchIndexSnapshot(snapshot)
            let builtEngine = await Task.detached(priority: .userInitiated) {
                LocalSearchEngine(documents: snapshot.documents, categories: snapshot.categories)
            }.value
            self.searchEngine = builtEngine
            self.indexUpdatedAt = snapshot.updatedAt
            self.scheduleNextBackgroundRefresh()
        } catch {
            self.indexRefreshError = error.localizedDescription
        }
    }

    func scheduleNextBackgroundRefresh() {
        #if os(macOS)
        configureMacBackgroundRefreshIfNeeded()
        #elseif canImport(BackgroundTasks) && !os(visionOS)
        guard let interval = refreshSchedule.intervalSeconds else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: CPAlgorithmsConstants.backgroundTaskIdentifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: CPAlgorithmsConstants.backgroundTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        try? BGTaskScheduler.shared.submit(request)
        #endif
    }

    private func configureMacBackgroundRefreshIfNeeded() {
        #if os(macOS)
        macBackgroundScheduler?.invalidate()
        macBackgroundScheduler = nil

        guard let interval = refreshSchedule.intervalSeconds else { return }
        let scheduler = NSBackgroundActivityScheduler(identifier: CPAlgorithmsConstants.backgroundTaskIdentifier)
        scheduler.repeats = true
        scheduler.interval = interval
        scheduler.qualityOfService = .utility
        scheduler.schedule { [weak self] completion in
            Task { @MainActor in
                await self?.refreshSearchIndex(force: false)
                completion(.finished)
            }
        }
        macBackgroundScheduler = scheduler
        #endif
    }
}
