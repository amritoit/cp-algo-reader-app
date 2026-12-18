import Foundation
import SwiftUI
import Testing
@testable import CPAlgoReader

struct CPAlgoReaderTests {
    // MARK: - URL Classification & Canonicalization

    @Test func urlClassificationAndPlatformDetection() throws {
        let internalURL = try #require(URL(string: "https://cp-algorithms.com/algebra/binary-exp.html#implementation"))
        let wwwInternalURL = try #require(URL(string: "https://www.cp-algorithms.com/algebra/binary-exp.html"))
        let offlineURL = CPAlgorithmsConstants.offlineURL(for: "algebra/binary-exp.html")
        let codeforcesURL = try #require(URL(string: "https://codeforces.com/problemset/problem/630/I"))
        let leetcodeURL = try #require(URL(string: "https://leetcode.com/problems/range-sum-query-mutable/"))
        let csesURL = try #require(URL(string: "https://cses.fi/problemset/task/1648"))

        #expect(URLClassifier.isInternalCPAlgorithms(internalURL))
        #expect(URLClassifier.isInternalCPAlgorithms(wwwInternalURL))
        #expect(URLClassifier.isInternalCPAlgorithms(offlineURL))
        #expect(URLClassifier.isOfflineScheme(offlineURL))
        #expect(!URLClassifier.isInternalCPAlgorithms(codeforcesURL))

        #expect(URLClassifier.canonicalKey(for: internalURL) == URLClassifier.canonicalKey(for: wwwInternalURL))
        #expect(URLClassifier.canonicalKey(for: internalURL) == URLClassifier.canonicalKey(for: offlineURL))
        #expect(URLClassifier.relativePath(for: offlineURL) == "algebra/binary-exp.html")

        #expect(URLClassifier.platformName(for: codeforcesURL) == "Codeforces")
        #expect(URLClassifier.platformName(for: leetcodeURL) == "LeetCode")
        #expect(URLClassifier.platformName(for: csesURL) == "CSES")
    }

    // MARK: - HTML Utilities & Offline Rewriting

    @Test func plainTextAndEntityDecoding() {
        let html = """
        <style>.hidden { display: none; }</style>
        <h1>Binary &amp; Exponentiation</h1>
        <p>Computes $a^n \\bmod m$ in $O(\\log n)$ &le; 64 steps &mdash; fast&#39;s trick!</p>
        <script>console.log("ignored");</script>
        """
        let text = HTMLTextUtilities.plainText(from: html)
        #expect(text.contains("Binary & Exponentiation"))
        #expect(text.contains("≤ 64 steps — fast's trick!"))
        #expect(!text.contains("display: none"))
        #expect(!text.contains("console.log"))
    }

    @Test func navigationHTMLParsingAndProblemExtraction() {
        let navHTML = """
        <html><body><article class="md-content__inner md-typeset">
        <ul>
          <li><a href="index.html">Main Page</a></li>
          <li>Algebra
            <ul>
              <li>Fundamentals
                <ul>
                  <li><a href="algebra/binary-exp.html">Binary Exponentiation</a></li>
                  <li><a href="algebra/euclid-algorithm.html">Euclidean algorithm</a></li>
                </ul>
              </li>
              <li><a href="algebra/overview.html">Overview</a></li>
            </ul>
          </li>
        </ul>
        </article></body></html>
        """

        let categories = HTMLTextUtilities.parseNavigationHTML(
            navHTML,
            tagsByPath: ["algebra/binary-exp.html": ["Known"]]
        )
        #expect(categories.count == 1)
        let algebra = categories[0]
        #expect(algebra.name == "Algebra")
        #expect(algebra.directArticles.count == 1)
        #expect(algebra.subcategories.count == 1)
        #expect(algebra.subcategories[0].name == "Fundamentals")
        #expect(algebra.subcategories[0].articles.count == 2)
        #expect(algebra.subcategories[0].articles[0].tags == ["Known"])

        let articleHTML = """
        <article>
          <h2 id="practice-problems">Practice Problems</h2>
          <ul>
            <li><a href="https://codeforces.com/problemset/problem/630/I">Codeforces - Parking Lot</a></li>
            <li><a href="https://www.spoj.com/problems/MODEX/">SPOJ - MODEX</a></li>
            <li><a href="https://cp-algorithms.com/algebra/euclid-algorithm.html">Internal link ignored</a></li>
            <li><a href="https://github.com/cp-algorithms/cp-algorithms">Repo link ignored</a></li>
          </ul>
          <h2 id="contributors">Contributors</h2>
        </article>
        """
        let problems = HTMLTextUtilities.extractExternalProblemLinks(from: articleHTML)
        #expect(problems.count == 2)
        #expect(problems[0].platformName == "Codeforces")
        #expect(problems[1].platformName == "SPOJ")
    }

    @Test func offlineHTMLRewriting() throws {
        let articleURL = try #require(URL(string: "https://cp-algorithms.com/algebra/binary-exp.html"))
        let cssURL = try #require(URL(string: "https://cp-algorithms.com/assets/stylesheets/main.css"))
        let imgURL = try #require(URL(string: "https://cp-algorithms.com/img/tree.png"))

        let rawHTML = """
        <html>
        <head>
          <link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Roboto">
          <link rel="stylesheet" href="../assets/stylesheets/main.css">
          <script id="__analytics">track();</script>
        </head>
        <body>
          <img src="../img/tree.png">
          <a href="euclid-algorithm.html">Euclid</a>
          <a href="https://codeforces.com/problemset/problem/1/A">CF 1A</a>
          <script src="../javascript/config.js"></script>
          <script src="https://unpkg.com/mathjax@3/es5/tex-mml-chtml.js"></script>
          <script src="https://polyfill.io/v3/polyfill.min.js"></script>
        </body>
        </html>
        """

        let rewritten = HTMLTextUtilities.makeOfflineReadyHTML(
            rawHTML: rawHTML,
            articleURL: articleURL,
            cachedCSSPaths: [cssURL: "assets__stylesheets__main.css"],
            cachedImagePaths: [imgURL: "img__tree.png"],
            hasLocalMathJax: true,
            hasLocalConfigJS: true
        )

        #expect(!rewritten.contains("fonts.googleapis.com"))
        #expect(!rewritten.contains("__analytics"))
        #expect(!rewritten.contains("polyfill.io"))
        #expect(rewritten.contains("cpalgo-offline://assets/assets__stylesheets__main.css"))
        #expect(rewritten.contains("cpalgo-offline://assets/img__tree.png"))
        #expect(rewritten.contains("cpalgo-offline://assets/config.js"))
        #expect(rewritten.contains("cpalgo-offline://assets/tex-mml-svg.js"))
        #expect(rewritten.contains("https://cp-algorithms.com/algebra/euclid-algorithm.html"))
        #expect(rewritten.contains("https://codeforces.com/problemset/problem/1/A"))
    }

    // MARK: - Local Search Index Engine

    @Test func searchIndexBuildingAndQueryRanking() throws {
        let jsonString = """
        {
          "items": [
            {
              "location": "data_structures/segment_tree.html",
              "level": 1,
              "title": "Segment Tree",
              "text": "<p>A Segment Tree supports range queries and point updates in logarithmic time.</p>",
              "path": ["Data Structures", "Trees", "Segment Tree"],
              "tags": ["Original", "Range Query"]
            },
            {
              "location": "data_structures/segment_tree.html#lazy-propagation",
              "level": 2,
              "title": "Lazy Propagation",
              "text": "<p>Range updates in O(log n) using delayed propagation.</p>",
              "path": ["Data Structures", "Trees", "Segment Tree"],
              "tags": []
            },
            {
              "location": "graph/dijkstra.html",
              "level": 1,
              "title": "Dijkstra Algorithm",
              "text": "<p>Shortest paths from a single source with non-negative edge weights.</p>",
              "path": ["Graph", "Single-source shortest paths", "Dijkstra Algorithm"],
              "tags": ["Known"]
            }
          ]
        }
        """

        let snapshot = try SearchIndexBuilder.buildSnapshot(
            searchJSONData: Data(jsonString.utf8),
            navigationHTML: nil
        )
        #expect(snapshot.documents.count == 3)
        #expect(snapshot.categories.count == 2)

        let engine = LocalSearchEngine(documents: snapshot.documents, categories: snapshot.categories)

        // Prefix search works
        let segHits = engine.search(query: "seg", scope: .all)
        #expect(segHits.first?.document.title == "Segment Tree")

        // Section-only scope filters out root pages
        let sectionHits = engine.search(query: "range", scope: .sections)
        #expect(sectionHits.count == 1)
        #expect(sectionHits[0].document.title == "Lazy Propagation")

        // Offline-only scope filters by downloaded relative paths
        let offlineHits = engine.search(
            query: "dijkstra",
            scope: .offlineOnly,
            offlinePaths: ["data_structures/segment_tree.html"]
        )
        #expect(offlineHits.isEmpty)

        let matchingOffline = engine.search(
            query: "dijkstra",
            scope: .offlineOnly,
            offlinePaths: ["graph/dijkstra.html"]
        )
        #expect(matchingOffline.count == 1)
    }

    // MARK: - Local Bookmarks, Notes & History Persistence

    @MainActor
    @Test func localBookmarksNotesAndHistoryPersistence() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CPAlgoTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let service = OfflineLibraryService(rootDirectory: tempDir)
        let articleURL = CPAlgorithmsConstants.articleURL(for: "graph/dijkstra.html")
        let cfURL = try #require(URL(string: "https://codeforces.com/problemset/problem/20/C"))

        service.toggleBookmark(url: articleURL, title: "Dijkstra Algorithm", categoryBreadcrumb: "Graph")
        service.toggleBookmark(url: cfURL, title: "Codeforces 20C", categoryBreadcrumb: "Codeforces")
        #expect(service.bookmarks.count == 2)
        #expect(service.isBookmarked(url: articleURL))

        let articleBookmark = try #require(service.bookmark(for: articleURL))
        service.updateBookmarkNote(id: articleBookmark.id, note: "Remember priority_queue min-heap comparator")

        service.recordVisit(url: articleURL, title: "Dijkstra Algorithm", categoryBreadcrumb: "Graph")
        #expect(service.recentHistory.count == 1)

        // Reload from disk with a fresh instance
        let reloaded = OfflineLibraryService(rootDirectory: tempDir)
        #expect(reloaded.bookmarks.count == 2)
        #expect(reloaded.bookmark(for: articleURL)?.personalNote == "Remember priority_queue min-heap comparator")
        #expect(reloaded.recentHistory.count == 1)

        reloaded.clearHistory()
        #expect(reloaded.recentHistory.isEmpty)
    }

    // MARK: - Appearance & Dark Mode

    @MainActor
    @Test func appearancePreferenceAndDarkModeResolution() {
        let previousAppearance = UserDefaults.standard.string(forKey: "appAppearance")
        defer {
            if let previousAppearance {
                UserDefaults.standard.set(previousAppearance, forKey: "appAppearance")
            } else {
                UserDefaults.standard.removeObject(forKey: "appAppearance")
            }
        }
        UserDefaults.standard.removeObject(forKey: "appAppearance")

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CPAlgoTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let state = AppState(libraryService: OfflineLibraryService(rootDirectory: tempDir))
        state.appearance = .system
        state.updateSystemColorScheme(.light)
        #expect(state.preferredColorScheme == nil)
        #expect(!state.isDarkModeActive)

        state.updateSystemColorScheme(.dark)
        #expect(state.isDarkModeActive)

        state.toggleDarkMode()
        #expect(state.appearance == .light)
        #expect(state.preferredColorScheme == .light)
        #expect(!state.isDarkModeActive)

        state.toggleDarkMode()
        #expect(state.appearance == .dark)
        #expect(state.preferredColorScheme == .dark)
        #expect(state.isDarkModeActive)
    }

    // MARK: - Bookmark & Offline Document Search

    @MainActor
    @Test func bookmarkSearchAcrossTitleBreadcrumbNoteAndURL() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CPAlgoTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let service = OfflineLibraryService(rootDirectory: tempDir)
        let kmpURL = CPAlgorithmsConstants.articleURL(for: "string/prefix-function.html")
        let dsuURL = CPAlgorithmsConstants.articleURL(for: "data_structures/disjoint_set_union.html")
        let cfURL = try #require(URL(string: "https://codeforces.com/problemset/problem/1200/E"))

        service.toggleBookmark(
            url: kmpURL,
            title: "Prefix function. Knuth–Morris–Pratt algorithm",
            categoryBreadcrumb: "String Processing › Fundamentals"
        )
        service.toggleBookmark(
            url: dsuURL,
            title: "Disjoint Set Union",
            categoryBreadcrumb: "Data Structures › Trees"
        )
        service.toggleBookmark(
            url: cfURL,
            title: "Codeforces 1200E - Compress Words",
            categoryBreadcrumb: "Codeforces"
        )

        if let dsuBookmark = service.bookmark(for: dsuURL) {
            service.updateBookmarkNote(id: dsuBookmark.id, note: "Path compression and union by rank")
        }

        // Title match
        let titleHits = service.searchBookmarks(query: "knuth")
        #expect(titleHits.count == 1)
        #expect(titleHits.first?.id == URLClassifier.canonicalKey(for: kmpURL))

        // Breadcrumb match
        let categoryHits = service.searchBookmarks(query: "string processing")
        #expect(categoryHits.count == 1)
        #expect(categoryHits.first?.id == URLClassifier.canonicalKey(for: kmpURL))

        // Personal note multi-term match
        let noteHits = service.searchBookmarks(query: "compression rank")
        #expect(noteHits.count == 1)
        #expect(noteHits.first?.id == URLClassifier.canonicalKey(for: dsuURL))

        // URL match
        let urlHits = service.searchBookmarks(query: "1200/e")
        #expect(urlHits.count == 1)
        #expect(urlHits.first?.id == URLClassifier.canonicalKey(for: cfURL))

        // Filtered subset respects `items` parameter
        let externalOnly = service.bookmarks.filter(\.isExternal)
        #expect(service.searchBookmarks(query: "compression", items: externalOnly).isEmpty)
        #expect(service.searchBookmarks(query: "   ").count == 3)
    }

    @MainActor
    @Test func offlineDocumentFullTextAndNoteSearch() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CPAlgoTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let service = OfflineLibraryService(rootDirectory: tempDir)

        let fenwickHTML = """
        <html>
        <body>
          <nav class="md-nav">Sidebar navigation noise onlyinnav</nav>
          <article>
            <h1>Fenwick Tree</h1>
            <p>A Fenwick tree computes prefix sums in logarithmic time using the lowest set bit trick.</p>
            <script>const ignoredToken = "ignoredscripttoken";</script>
          </article>
        </body>
        </html>
        """

        let centroidHTML = """
        <html>
        <body>
          <article>
            <h1>Centroid Decomposition</h1>
            <p>Divide and conquer on trees by recursively finding a centroid vertex.</p>
          </article>
        </body>
        </html>
        """

        try service.saveOfflineDocument(
            relativePath: "data_structures/fenwick.html",
            title: "Fenwick Tree",
            categoryBreadcrumb: "Data Structures › Trees",
            htmlContent: fenwickHTML,
            personalNote: "Remember 1-based indexing i += i & -i",
            problemLinks: [
                ExternalProblemLink(
                    id: "https://cses.fi/problemset/task/1648",
                    title: "CSES Dynamic Range Sum Queries",
                    urlString: "https://cses.fi/problemset/task/1648",
                    platformName: "CSES"
                )
            ]
        )
        try service.saveOfflineDocument(
            relativePath: "graph/centroid.html",
            title: "Centroid Decomposition",
            categoryBreadcrumb: "Graph › Trees",
            htmlContent: centroidHTML,
            personalNote: "Useful for path queries on static trees"
        )

        // Freshly loaded service without pre-warmed memory cache should lazily extract HTML body text
        let reloaded = OfflineLibraryService(rootDirectory: tempDir)
        let bodyHits = reloaded.searchOfflineArticles(query: "lowest set bit")
        #expect(bodyHits.count == 1)
        #expect(bodyHits[0].article.id == "data_structures/fenwick.html")
        #expect(bodyHits[0].matchSource == "In Document")
        #expect(bodyHits[0].snippet.contains("lowest set bit"))

        // Navigation outside <article> and <script> inside <article> are ignored
        #expect(reloaded.searchOfflineArticles(query: "onlyinnav").isEmpty)
        #expect(reloaded.searchOfflineArticles(query: "ignoredscripttoken").isEmpty)

        // Personal study note match produces Study Note snippet
        let noteHits = reloaded.searchOfflineArticles(query: "1-based indexing")
        #expect(noteHits.count == 1)
        #expect(noteHits[0].matchSource == "Study Note")
        #expect(noteHits[0].snippet.contains("1-based"))

        // Practice problem link match produces Practice Links snippet
        let problemHits = reloaded.searchOfflineArticles(query: "Dynamic Range Sum")
        #expect(problemHits.count == 1)
        #expect(problemHits[0].matchSource == "Practice Links")

        // Warming cache on remaining uncached documents works asynchronously too
        await reloaded.warmOfflineSearchCache()
        let centroidHits = reloaded.searchOfflineArticles(query: "divide centroid")
        #expect(centroidHits.count == 1)
        #expect(centroidHits[0].article.id == "graph/centroid.html")

        // Deleting an offline article clears it and its cached plain text from search results
        reloaded.deleteOfflineArticle(id: "data_structures/fenwick.html")
        #expect(reloaded.searchOfflineArticles(query: "lowest set bit").isEmpty)
    }

    @MainActor
    @Test func appStateOfflineSearchScopeFallback() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CPAlgoTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let service = OfflineLibraryService(rootDirectory: tempDir)
        let html = """
        <html><body><article>
          <h1>Z-function</h1>
          <p>Computes the longest common prefix of suffixes in linear time using the Z-box invariant.</p>
        </article></body></html>
        """
        try service.saveOfflineDocument(
            relativePath: "string/z-function.html",
            title: "Z-function",
            categoryBreadcrumb: "String Processing › Fundamentals",
            htmlContent: html,
            personalNote: "Compare carefully with prefix function"
        )

        let state = AppState(libraryService: service)
        state.searchScope = .offlineOnly
        state.searchQuery = "Z-box invariant"

        let hits = state.searchResults
        #expect(hits.count == 1)
        #expect(hits[0].document.articleRelativePath == "string/z-function.html")
        #expect(hits[0].document.tags == ["In Document"])
        #expect(hits[0].snippet.contains("Z-box invariant"))

        // Opening the hit under offline scope prefers the offline copy
        state.openSearchHit(hits[0])
        #expect(state.isViewingOfflineCopy)
        #expect(state.currentArticleURL == CPAlgorithmsConstants.articleURL(for: "string/z-function.html"))
    }
}
