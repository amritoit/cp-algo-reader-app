import Foundation
import Observation
import WebKit

@Observable
@MainActor
final class OfflineLibraryService {
    private(set) var bookmarks: [BookmarkItem] = []
    private(set) var offlineArticles: [OfflineArticle] = []
    private(set) var recentHistory: [RecentHistoryItem] = []
    private(set) var downloadingPaths: Set<String> = []
    private(set) var batchDownloadProgress: (completed: Int, total: Int)?
    var lastErrorMessage: String?

    private var offlineArticlePlainTextCache: [String: String] = [:]

    let rootDirectory: URL
    let offlineHTMLDirectory: URL
    let offlineAssetsDirectory: URL

    private let bookmarksFileURL: URL
    private let offlineMetadataFileURL: URL
    private let historyFileURL: URL
    private let searchIndexFileURL: URL
    private let session: URLSession

    init(rootDirectory: URL? = nil, session: URLSession = .shared) {
        let baseDir: URL
        if let rootDirectory {
            baseDir = rootDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            baseDir = appSupport.appendingPathComponent("CPAlgorithms", isDirectory: true)
        }

        self.rootDirectory = baseDir
        self.offlineHTMLDirectory = baseDir.appendingPathComponent("OfflineHTML", isDirectory: true)
        self.offlineAssetsDirectory = baseDir.appendingPathComponent("OfflineAssets", isDirectory: true)
        self.bookmarksFileURL = baseDir.appendingPathComponent("bookmarks.json")
        self.offlineMetadataFileURL = baseDir.appendingPathComponent("offline_articles.json")
        self.historyFileURL = baseDir.appendingPathComponent("recent_history.json")
        self.searchIndexFileURL = baseDir.appendingPathComponent("search_index.json")
        self.session = session

        ensureDirectories()
        loadAll()
    }

    private func ensureDirectories() {
        let fm = FileManager.default
        try? fm.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: offlineHTMLDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: offlineAssetsDirectory, withIntermediateDirectories: true)
    }

    private func loadAll() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        if let data = try? Data(contentsOf: bookmarksFileURL),
           let items = try? decoder.decode([BookmarkItem].self, from: data) {
            bookmarks = items.sorted { $0.createdAt > $1.createdAt }
        }

        if let data = try? Data(contentsOf: offlineMetadataFileURL),
           let items = try? decoder.decode([OfflineArticle].self, from: data) {
            offlineArticles = items.sorted { $0.downloadedAt > $1.downloadedAt }
        }

        if let data = try? Data(contentsOf: historyFileURL),
           let items = try? decoder.decode([RecentHistoryItem].self, from: data) {
            recentHistory = items.sorted { $0.visitedAt > $1.visitedAt }
        }
    }

    // MARK: - Search Index Snapshot Persistence

    func loadSearchIndexSnapshot() -> SearchIndexSnapshot? {
        guard let data = try? Data(contentsOf: searchIndexFileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(SearchIndexSnapshot.self, from: data)
    }

    func saveSearchIndexSnapshot(_ snapshot: SearchIndexSnapshot) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: searchIndexFileURL, options: .atomic)
        }
    }

    // MARK: - Bookmarks

    func isBookmarked(url: URL) -> Bool {
        let key = URLClassifier.canonicalKey(for: url)
        return bookmarks.contains { $0.id == key }
    }

    func bookmark(for url: URL) -> BookmarkItem? {
        let key = URLClassifier.canonicalKey(for: url)
        return bookmarks.first { $0.id == key }
    }

    func toggleBookmark(url: URL, title: String, categoryBreadcrumb: String) {
        let key = URLClassifier.canonicalKey(for: url)
        if let index = bookmarks.firstIndex(where: { $0.id == key }) {
            bookmarks.remove(at: index)
        } else {
            let isExternal = !URLClassifier.isInternalCPAlgorithms(url)
            let cleanTitle = title.replacingOccurrences(of: " - Algorithms for Competitive Programming", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let item = BookmarkItem(
                id: key,
                title: cleanTitle.isEmpty ? (url.host ?? "Bookmark") : cleanTitle,
                urlString: key,
                categoryBreadcrumb: categoryBreadcrumb.isEmpty ? (isExternal ? URLClassifier.platformName(for: url) : "cp-algorithms") : categoryBreadcrumb,
                personalNote: "",
                createdAt: Date(),
                isExternal: isExternal
            )
            bookmarks.insert(item, at: 0)
        }
        persistBookmarks()
    }

    func updateBookmarkNote(id: String, note: String) {
        guard let index = bookmarks.firstIndex(where: { $0.id == id }) else { return }
        bookmarks[index].personalNote = note
        persistBookmarks()
    }

    func removeBookmark(id: String) {
        bookmarks.removeAll { $0.id == id }
        persistBookmarks()
    }

    func searchBookmarks(query: String, items: [BookmarkItem]? = nil) -> [BookmarkItem] {
        let source = items ?? bookmarks
        let terms = Self.searchTerms(from: query)
        guard !terms.isEmpty else { return source }

        return source.filter { item in
            let haystack = [
                item.title,
                item.categoryBreadcrumb,
                item.personalNote,
                item.urlString
            ].joined(separator: " ").lowercased()
            return terms.allSatisfy { haystack.contains($0) }
        }
    }

    private func persistBookmarks() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(bookmarks) {
            try? data.write(to: bookmarksFileURL, options: .atomic)
        }
    }

    // MARK: - Recent History

    func recordVisit(url: URL, title: String, categoryBreadcrumb: String) {
        guard URLClassifier.isInternalCPAlgorithms(url) else { return }
        let key = URLClassifier.canonicalKey(for: url)
        let cleanTitle = title.replacingOccurrences(of: " - Algorithms for Competitive Programming", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }

        recentHistory.removeAll { $0.id == key }
        let item = RecentHistoryItem(
            id: key,
            title: cleanTitle,
            urlString: key,
            categoryBreadcrumb: categoryBreadcrumb,
            visitedAt: Date()
        )
        recentHistory.insert(item, at: 0)
        if recentHistory.count > 40 {
            recentHistory = Array(recentHistory.prefix(40))
        }
        persistHistory()
    }

    func clearHistory() {
        recentHistory.removeAll()
        persistHistory()
    }

    private func persistHistory() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(recentHistory) {
            try? data.write(to: historyFileURL, options: .atomic)
        }
    }

    // MARK: - Offline Articles

    var offlineRelativePaths: Set<String> {
        Set(offlineArticles.map(\.id))
    }

    var totalOfflineBytes: Int64 {
        let htmlBytes = offlineArticles.reduce(Int64(0)) { $0 + $1.byteSize }
        let assetFiles = (try? FileManager.default.contentsOfDirectory(
            at: offlineAssetsDirectory,
            includingPropertiesForKeys: [.fileSizeKey]
        )) ?? []
        let assetBytes = assetFiles.reduce(Int64(0)) { partial, fileURL in
            let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return partial + Int64(size)
        }
        return htmlBytes + assetBytes
    }

    func isDownloaded(relativePath: String) -> Bool {
        let normalized = HTMLTextUtilities.normalizeRelativePath(relativePath)
            .split(separator: "#", maxSplits: 1).first.map(String.init) ?? relativePath
        return offlineArticles.contains { $0.id == normalized }
    }

    func offlineArticle(for relativePath: String) -> OfflineArticle? {
        let normalized = HTMLTextUtilities.normalizeRelativePath(relativePath)
            .split(separator: "#", maxSplits: 1).first.map(String.init) ?? relativePath
        return offlineArticles.first { $0.id == normalized }
    }

    func offlineArticle(for url: URL) -> OfflineArticle? {
        guard let rel = URLClassifier.relativePath(for: url) else { return nil }
        return offlineArticle(for: rel)
    }

    func downloadArticle(relativePath: String, title: String, categoryBreadcrumb: String) async {
        let cleanRel = HTMLTextUtilities.normalizeRelativePath(relativePath)
            .split(separator: "#", maxSplits: 1).first.map(String.init) ?? relativePath
        guard !cleanRel.isEmpty, !downloadingPaths.contains(cleanRel) else { return }

        downloadingPaths.insert(cleanRel)
        defer { downloadingPaths.remove(cleanRel) }

        do {
            let articleURL = CPAlgorithmsConstants.articleURL(for: cleanRel)
            let htmlData = try await fetchData(from: articleURL)
            guard let rawHTML = String(data: htmlData, encoding: .utf8) else {
                throw URLError(.cannotDecodeContentData)
            }

            let assets = HTMLTextUtilities.extractAssetURLs(from: rawHTML, pageURL: articleURL)
            var cachedCSSPaths: [URL: String] = [:]
            for cssURL in assets.stylesheets {
                if let assetName = await cacheAssetIfNeeded(from: cssURL, forcedFilename: nil) {
                    cachedCSSPaths[cssURL] = assetName
                }
            }

            var cachedImagePaths: [URL: String] = [:]
            for imageURL in assets.images {
                if let assetName = await cacheAssetIfNeeded(from: imageURL, forcedFilename: nil) {
                    cachedImagePaths[imageURL] = assetName
                }
            }

            let configURL = CPAlgorithmsConstants.baseURL.appendingPathComponent("javascript/config.js")
            let hasConfigJS = (await cacheAssetIfNeeded(from: configURL, forcedFilename: "config.js")) != nil

            let mathJaxURL = URL(string: "https://unpkg.com/mathjax@3/es5/tex-mml-svg.js")!
            let hasMathJax = (await cacheAssetIfNeeded(from: mathJaxURL, forcedFilename: "tex-mml-svg.js")) != nil

            let offlineHTML = HTMLTextUtilities.makeOfflineReadyHTML(
                rawHTML: rawHTML,
                articleURL: articleURL,
                cachedCSSPaths: cachedCSSPaths,
                cachedImagePaths: cachedImagePaths,
                hasLocalMathJax: hasMathJax,
                hasLocalConfigJS: hasConfigJS
            )

            let filename = safeFilename(for: cleanRel)
            let targetFile = offlineHTMLDirectory.appendingPathComponent(filename)
            guard let outData = offlineHTML.data(using: .utf8) else {
                throw URLError(.cannotCreateFile)
            }
            try outData.write(to: targetFile, options: .atomic)

            let problems = HTMLTextUtilities.extractExternalProblemLinks(from: rawHTML)
            offlineArticlePlainTextCache[cleanRel] = HTMLTextUtilities.extractArticlePlainText(from: rawHTML)
            let cleanTitle = title.replacingOccurrences(of: " - Algorithms for Competitive Programming", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            let existingNote = offlineArticles.first(where: { $0.id == cleanRel })?.personalNote ?? ""
            let record = OfflineArticle(
                id: cleanRel,
                title: cleanTitle.isEmpty ? cleanRel : cleanTitle,
                urlString: articleURL.absoluteString,
                categoryBreadcrumb: categoryBreadcrumb.isEmpty ? "cp-algorithms" : categoryBreadcrumb,
                downloadedAt: Date(),
                byteSize: Int64(outData.count),
                personalNote: existingNote,
                localHTMLFilename: filename,
                problemLinks: problems
            )

            offlineArticles.removeAll { $0.id == cleanRel }
            offlineArticles.insert(record, at: 0)
            persistOfflineArticles()
        } catch {
            lastErrorMessage = "Failed to download \(title): \(error.localizedDescription)"
        }
    }

    func downloadCategory(_ category: TopicCategory) async {
        let articles = category.allArticles
        guard !articles.isEmpty else { return }

        batchDownloadProgress = (0, articles.count)
        defer { batchDownloadProgress = nil }

        var completed = 0
        for article in articles {
            if !isDownloaded(relativePath: article.relativePath) {
                await downloadArticle(
                    relativePath: article.relativePath,
                    title: article.title,
                    categoryBreadcrumb: article.breadcrumb
                )
            }
            completed += 1
            batchDownloadProgress = (completed, articles.count)
        }
    }

    func updateOfflineNote(id: String, note: String) {
        guard let index = offlineArticles.firstIndex(where: { $0.id == id }) else { return }
        offlineArticles[index].personalNote = note
        persistOfflineArticles()
    }

    func deleteOfflineArticle(id: String) {
        if let existing = offlineArticles.first(where: { $0.id == id }) {
            let file = offlineHTMLDirectory.appendingPathComponent(existing.localHTMLFilename)
            try? FileManager.default.removeItem(at: file)
        }
        offlineArticlePlainTextCache.removeValue(forKey: id)
        offlineArticles.removeAll { $0.id == id }
        persistOfflineArticles()
    }

    func clearAllOfflineArticles() {
        for article in offlineArticles {
            let file = offlineHTMLDirectory.appendingPathComponent(article.localHTMLFilename)
            try? FileManager.default.removeItem(at: file)
        }
        offlineArticlePlainTextCache.removeAll()
        offlineArticles.removeAll()
        if let assets = try? FileManager.default.contentsOfDirectory(at: offlineAssetsDirectory, includingPropertiesForKeys: nil) {
            for asset in assets {
                try? FileManager.default.removeItem(at: asset)
            }
        }
        persistOfflineArticles()
    }

    // MARK: - Offline Document Search

    func warmOfflineSearchCache() async {
        let missing: [(id: String, fileURL: URL)] = offlineArticles.compactMap { article in
            guard offlineArticlePlainTextCache[article.id] == nil else { return nil }
            return (article.id, offlineHTMLDirectory.appendingPathComponent(article.localHTMLFilename))
        }
        guard !missing.isEmpty else { return }

        let extracted = await Task.detached(priority: .utility) {
            var results: [String: String] = [:]
            results.reserveCapacity(missing.count)
            for entry in missing {
                if let html = try? String(contentsOf: entry.fileURL, encoding: .utf8) {
                    results[entry.id] = HTMLTextUtilities.extractArticlePlainText(from: html)
                }
            }
            return results
        }.value

        for (id, text) in extracted where offlineArticlePlainTextCache[id] == nil {
            offlineArticlePlainTextCache[id] = text
        }
    }

    func searchOfflineArticles(query: String) -> [OfflineSearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let queryLower = trimmed.lowercased()
        let terms = Self.searchTerms(from: trimmed)
        guard !terms.isEmpty else { return [] }

        var hits: [OfflineSearchHit] = []
        for article in offlineArticles {
            let titleLower = article.title.lowercased()
            let breadcrumbLower = article.categoryBreadcrumb.lowercased()
            let noteLower = article.personalNote.lowercased()
            let problemsText = article.problemLinks
                .map { "\($0.title) \($0.platformName)" }
                .joined(separator: " • ")
            let problemsLower = problemsText.lowercased()
            let bodyText = plainTextContent(for: article)
            let bodyLower = bodyText.lowercased()

            let allTermsMatch = terms.allSatisfy { term in
                titleLower.contains(term) ||
                breadcrumbLower.contains(term) ||
                noteLower.contains(term) ||
                problemsLower.contains(term) ||
                bodyLower.contains(term)
            }
            guard allTermsMatch else { continue }

            var score = 0.0
            if titleLower == queryLower {
                score += 140
            } else if titleLower.hasPrefix(queryLower) {
                score += 95
            } else if titleLower.contains(queryLower) {
                score += 70
            }

            if breadcrumbLower.contains(queryLower) {
                score += 30
            }
            if noteLower.contains(queryLower) {
                score += 45
            }
            if problemsLower.contains(queryLower) {
                score += 25
            }
            if bodyLower.contains(queryLower) {
                score += 30
            }

            for term in terms {
                if titleLower.contains(term) { score += 20 }
                if noteLower.contains(term) { score += 12 }
                if breadcrumbLower.contains(term) { score += 8 }
                if problemsLower.contains(term) { score += 6 }
                if bodyLower.contains(term) { score += 5 }
            }

            let (snippet, matchSource) = makeOfflineSnippet(
                article: article,
                bodyText: bodyText,
                problemsText: problemsText,
                queryLower: queryLower,
                terms: terms
            )

            hits.append(
                OfflineSearchHit(
                    id: article.id,
                    article: article,
                    score: score,
                    snippet: snippet,
                    matchSource: matchSource
                )
            )
        }

        hits.sort {
            if $0.score != $1.score {
                return $0.score > $1.score
            }
            return $0.article.downloadedAt > $1.article.downloadedAt
        }
        return hits
    }

    func saveOfflineDocument(
        relativePath: String,
        title: String,
        categoryBreadcrumb: String,
        htmlContent: String,
        personalNote: String? = nil,
        problemLinks: [ExternalProblemLink] = []
    ) throws {
        let cleanRel = HTMLTextUtilities.normalizeRelativePath(relativePath)
            .split(separator: "#", maxSplits: 1).first.map(String.init) ?? relativePath
        let filename = safeFilename(for: cleanRel)
        let targetFile = offlineHTMLDirectory.appendingPathComponent(filename)
        guard let data = htmlContent.data(using: .utf8) else {
            throw URLError(.cannotCreateFile)
        }
        try data.write(to: targetFile, options: .atomic)
        offlineArticlePlainTextCache[cleanRel] = HTMLTextUtilities.extractArticlePlainText(from: htmlContent)

        let existingNote = offlineArticles.first(where: { $0.id == cleanRel })?.personalNote ?? ""
        let record = OfflineArticle(
            id: cleanRel,
            title: title.isEmpty ? cleanRel : title,
            urlString: CPAlgorithmsConstants.articleURL(for: cleanRel).absoluteString,
            categoryBreadcrumb: categoryBreadcrumb.isEmpty ? "cp-algorithms" : categoryBreadcrumb,
            downloadedAt: Date(),
            byteSize: Int64(data.count),
            personalNote: personalNote ?? existingNote,
            localHTMLFilename: filename,
            problemLinks: problemLinks
        )
        offlineArticles.removeAll { $0.id == cleanRel }
        offlineArticles.insert(record, at: 0)
        persistOfflineArticles()
    }

    private func plainTextContent(for article: OfflineArticle) -> String {
        if let cached = offlineArticlePlainTextCache[article.id] {
            return cached
        }
        let fileURL = offlineHTMLDirectory.appendingPathComponent(article.localHTMLFilename)
        guard let html = try? String(contentsOf: fileURL, encoding: .utf8) else {
            offlineArticlePlainTextCache[article.id] = ""
            return ""
        }
        let extracted = HTMLTextUtilities.extractArticlePlainText(from: html)
        offlineArticlePlainTextCache[article.id] = extracted
        return extracted
    }

    private func makeOfflineSnippet(
        article: OfflineArticle,
        bodyText: String,
        problemsText: String,
        queryLower: String,
        terms: [String]
    ) -> (snippet: String, matchSource: String?) {
        let sources: [(text: String, label: String)] = [
            (article.personalNote, "Study Note"),
            (bodyText, "In Document"),
            (problemsText, "Practice Links")
        ]

        // 1. Prefer an exact phrase match in any source
        for source in sources {
            if let snippet = Self.extractSnippet(in: source.text, queryLower: queryLower, terms: [], requireAllTerms: false) {
                return (snippet, source.label)
            }
        }

        // 2. Next prefer a single source that contains all search terms
        if terms.count > 1 {
            for source in sources {
                if let snippet = Self.extractSnippet(in: source.text, queryLower: queryLower, terms: terms, requireAllTerms: true) {
                    return (snippet, source.label)
                }
            }
        }

        // 3. Fall back to the first matching term (e.g. query spans title + body)
        for source in sources {
            if let snippet = Self.extractSnippet(in: source.text, queryLower: queryLower, terms: terms, requireAllTerms: false) {
                return (snippet, source.label)
            }
        }

        return ("", nil)
    }

    private static func extractSnippet(
        in text: String,
        queryLower: String,
        terms: [String],
        requireAllTerms: Bool
    ) -> String? {
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()
        if requireAllTerms && !terms.allSatisfy({ lower.contains($0) }) {
            return nil
        }
        guard let range = lower.range(of: queryLower) ?? terms.lazy.compactMap({ lower.range(of: $0) }).first else {
            return nil
        }

        let startOffset = max(0, text.distance(from: text.startIndex, to: range.lowerBound) - 48)
        let startIndex = text.index(text.startIndex, offsetBy: startOffset)
        let endOffset = min(text.count, startOffset + 170)
        let endIndex = text.index(text.startIndex, offsetBy: endOffset)

        var snippet = String(text[startIndex..<endIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
        if startOffset > 0 { snippet = "…" + snippet }
        if endOffset < text.count { snippet += "…" }
        return snippet
    }

    private static func searchTerms(from query: String) -> [String] {
        query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
    }

    private func persistOfflineArticles() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(offlineArticles) {
            try? data.write(to: offlineMetadataFileURL, options: .atomic)
        }
    }

    private func cacheAssetIfNeeded(from remoteURL: URL, forcedFilename: String?) async -> String? {
        let filename = forcedFilename ?? safeAssetFilename(for: remoteURL)
        let localURL = offlineAssetsDirectory.appendingPathComponent(filename)
        if FileManager.default.fileExists(atPath: localURL.path) {
            return filename
        }

        do {
            let data = try await fetchData(from: remoteURL)
            try data.write(to: localURL, options: .atomic)
            return filename
        } catch {
            return nil
        }
    }

    private func fetchData(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
    }

    func safeFilename(for relativePath: String) -> String {
        let cleaned = relativePath
            .replacingOccurrences(of: "/", with: "__")
            .replacingOccurrences(of: ":", with: "_")
        return cleaned.hasSuffix(".html") ? cleaned : "\(cleaned).html"
    }

    private func safeAssetFilename(for url: URL) -> String {
        let pathPart = url.path
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .replacingOccurrences(of: "/", with: "__")
        if pathPart.isEmpty {
            return "asset_\(abs(url.absoluteString.hashValue))"
        }
        return pathPart
    }

    func makeSchemeHandler() -> OfflineURLSchemeHandler {
        OfflineURLSchemeHandler(
            htmlDirectory: offlineHTMLDirectory,
            assetsDirectory: offlineAssetsDirectory
        )
    }
}

struct OfflineURLSchemeHandler: URLSchemeHandler, Sendable {
    let htmlDirectory: URL
    let assetsDirectory: URL

    nonisolated func reply(for request: URLRequest) -> some AsyncSequence<URLSchemeTaskResult, any Error> {
        let htmlDir = htmlDirectory
        let assetsDir = assetsDirectory

        return AsyncThrowingStream { continuation in
            guard let url = request.url else {
                continuation.finish(throwing: URLError(.badURL))
                return
            }

            let host = (url.host ?? "").lowercased()
            let trimmedPath = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

            let fileURL: URL
            let mimeType: String

            if host == "assets" {
                fileURL = assetsDir.appendingPathComponent(trimmedPath)
                mimeType = Self.mimeType(forExtension: fileURL.pathExtension)
            } else {
                let cleaned = trimmedPath
                    .replacingOccurrences(of: "/", with: "__")
                    .replacingOccurrences(of: ":", with: "_")
                let filename = cleaned.hasSuffix(".html") ? cleaned : "\(cleaned).html"
                fileURL = htmlDir.appendingPathComponent(filename)
                mimeType = "text/html"
            }

            guard let data = try? Data(contentsOf: fileURL) else {
                continuation.finish(throwing: URLError(.fileDoesNotExist))
                return
            }

            let response = URLResponse(
                url: url,
                mimeType: mimeType,
                expectedContentLength: data.count,
                textEncodingName: mimeType.hasPrefix("text/") || mimeType.contains("javascript") || mimeType.contains("svg") ? "utf-8" : nil
            )

            continuation.yield(.response(response))
            continuation.yield(.data(data))
            continuation.finish()
        }
    }

    nonisolated private static func mimeType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm": return "text/html"
        case "css": return "text/css"
        case "js": return "application/javascript"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "woff2": return "font/woff2"
        case "json": return "application/json"
        default: return "application/octet-stream"
        }
    }
}
