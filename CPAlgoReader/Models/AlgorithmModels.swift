import Foundation

nonisolated enum CPAlgorithmsConstants {
    static let baseURL = URL(string: "https://cp-algorithms.com/")!
    static let searchIndexURL = URL(string: "https://cp-algorithms.com/search.json")!
    static let navigationURL = URL(string: "https://cp-algorithms.com/navigation.html")!
    static let offlineScheme = "cpalgo-offline"
    static let backgroundTaskIdentifier = "com.cpalgorithms.reader.search-refresh"

    static func articleURL(for relativePath: String) -> URL {
        let cleaned = relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if let url = URL(string: cleaned, relativeTo: baseURL)?.absoluteURL {
            return url
        }
        return baseURL
    }

    static func offlineURL(for relativePath: String) -> URL {
        var components = URLComponents()
        components.scheme = offlineScheme
        components.host = "article"
        let parts = relativePath.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let pathPart = String(parts.first ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components.path = "/" + pathPart
        if parts.count > 1 {
            components.fragment = String(parts[1])
        }
        return components.url ?? URL(string: "\(offlineScheme)://article/")!
    }
}

nonisolated struct AlgorithmArticle: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let title: String
    let relativePath: String
    let categoryPath: [String]
    let tags: [String]

    var url: URL {
        CPAlgorithmsConstants.articleURL(for: relativePath)
    }

    var breadcrumb: String {
        let parent = categoryPath.dropLast()
        return parent.isEmpty ? "General" : parent.joined(separator: " › ")
    }
}

nonisolated struct TopicSubcategory: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let name: String
    var articles: [AlgorithmArticle]
}

nonisolated struct TopicCategory: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let name: String
    var subcategories: [TopicSubcategory]
    var directArticles: [AlgorithmArticle]

    var allArticles: [AlgorithmArticle] {
        directArticles + subcategories.flatMap(\.articles)
    }

    var symbolName: String {
        let lower = name.lowercased()
        if lower.contains("algebra") && !lower.contains("linear") {
            return "function"
        } else if lower.contains("linear algebra") {
            return "square.grid.3x3"
        } else if lower.contains("data structure") {
            return "square.stack.3d.up"
        } else if lower.contains("dynamic programming") {
            return "tablecells"
        } else if lower.contains("string") {
            return "textformat.abc"
        } else if lower.contains("combinatorics") {
            return "dice"
        } else if lower.contains("numerical") {
            return "chart.xyaxis.line"
        } else if lower.contains("geometry") {
            return "triangle"
        } else if lower.contains("graph") {
            return "point.3.connected.trianglepath.dotted"
        } else if lower.contains("sequence") {
            return "list.number"
        } else if lower.contains("game") {
            return "gamecontroller"
        } else if lower.contains("schedule") {
            return "calendar.badge.clock"
        } else if lower.contains("home") {
            return "house"
        }
        return "book.pages"
    }
}

nonisolated struct SearchDocument: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let location: String
    let level: Int
    let title: String
    let plainText: String
    let path: [String]
    let tags: [String]

    var articleRelativePath: String {
        location.split(separator: "#", maxSplits: 1).first.map(String.init) ?? location
    }

    var isArticleRoot: Bool {
        level <= 1 && !location.contains("#")
    }

    var articleTitle: String {
        path.last ?? title
    }

    var breadcrumb: String {
        let parent = path.dropLast()
        return parent.isEmpty ? "cp-algorithms" : parent.joined(separator: " › ")
    }

    var url: URL {
        CPAlgorithmsConstants.articleURL(for: location)
    }
}

nonisolated struct SearchHit: Identifiable, Hashable, Sendable {
    let id: String
    let document: SearchDocument
    let score: Double
    let snippet: String
}

nonisolated enum SearchScope: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case articles = "Articles"
    case sections = "Sections"
    case offlineOnly = "Offline"

    var id: String { rawValue }
}

nonisolated struct SearchIndexSnapshot: Codable, Sendable {
    let updatedAt: Date
    let documents: [SearchDocument]
    let categories: [TopicCategory]
}

nonisolated struct ExternalProblemLink: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let title: String
    let urlString: String
    let platformName: String

    var url: URL? {
        URL(string: urlString)
    }
}

nonisolated struct BookmarkItem: Identifiable, Hashable, Codable, Sendable {
    let id: String
    var title: String
    let urlString: String
    var categoryBreadcrumb: String
    var personalNote: String
    let createdAt: Date
    var isExternal: Bool

    var url: URL? {
        URL(string: urlString)
    }

    var relativePathIfInternal: String? {
        URLClassifier.relativePath(for: urlString)
    }
}

nonisolated struct OfflineArticle: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let title: String
    let urlString: String
    let categoryBreadcrumb: String
    var downloadedAt: Date
    var byteSize: Int64
    var personalNote: String
    let localHTMLFilename: String
    var problemLinks: [ExternalProblemLink]

    var url: URL? {
        URL(string: urlString)
    }

    var offlineURL: URL {
        CPAlgorithmsConstants.offlineURL(for: id)
    }
}

nonisolated struct OfflineSearchHit: Identifiable, Hashable, Sendable {
    let id: String
    let article: OfflineArticle
    let score: Double
    let snippet: String
    let matchSource: String?
}

nonisolated struct RecentHistoryItem: Identifiable, Hashable, Codable, Sendable {
    let id: String
    var title: String
    let urlString: String
    var categoryBreadcrumb: String
    var visitedAt: Date
}

nonisolated enum IndexRefreshSchedule: String, CaseIterable, Identifiable, Codable, Sendable {
    case every12Hours = "Every 12 Hours"
    case daily = "Daily"
    case manual = "Manual Only"

    var id: String { rawValue }

    var intervalSeconds: TimeInterval? {
        switch self {
        case .every12Hours: 12 * 3600
        case .daily: 24 * 3600
        case .manual: nil
        }
    }
}

nonisolated enum AppAppearance: String, CaseIterable, Identifiable, Codable, Sendable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon.fill"
        }
    }
}

nonisolated enum URLClassifier {
    static let internalHosts: Set<String> = [
        "cp-algorithms.com",
        "www.cp-algorithms.com",
        "e-maxx-eng.github.io"
    ]

    static func isInternalCPAlgorithms(_ url: URL) -> Bool {
        if url.scheme == CPAlgorithmsConstants.offlineScheme {
            return true
        }
        guard let host = url.host?.lowercased() else { return false }
        return internalHosts.contains(host)
    }

    static func isOfflineScheme(_ url: URL) -> Bool {
        url.scheme == CPAlgorithmsConstants.offlineScheme
    }

    static func canonicalKey(for url: URL) -> String {
        if url.scheme == CPAlgorithmsConstants.offlineScheme {
            let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return CPAlgorithmsConstants.articleURL(for: path).absoluteString
        }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: true)
        components?.fragment = nil
        if let host = components?.host?.lowercased(), host == "www.cp-algorithms.com" {
            components?.host = "cp-algorithms.com"
        }
        return components?.url?.absoluteString ?? url.absoluteString
    }

    static func relativePath(for urlString: String) -> String? {
        guard let url = URL(string: urlString) else { return nil }
        return relativePath(for: url)
    }

    static func relativePath(for url: URL) -> String? {
        if url.scheme == CPAlgorithmsConstants.offlineScheme {
            let trimmed = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return trimmed.isEmpty ? "index.html" : trimmed
        }
        guard isInternalCPAlgorithms(url) else { return nil }
        let trimmed = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return trimmed.isEmpty ? "index.html" : trimmed
    }

    static func platformName(for url: URL) -> String {
        let host = (url.host ?? "").lowercased()
        if host.contains("codeforces") { return "Codeforces" }
        if host.contains("leetcode") { return "LeetCode" }
        if host.contains("spoj") { return "SPOJ" }
        if host.contains("codechef") { return "CodeChef" }
        if host.contains("atcoder") { return "AtCoder" }
        if host.contains("onlinejudge") || host.contains("uva") { return "UVa" }
        if host.contains("vjudge") { return "VJudge" }
        if host.contains("cses") { return "CSES" }
        if host.contains("hackerrank") { return "HackerRank" }
        if host.contains("hackerearth") { return "HackerEarth" }
        if host.contains("topcoder") { return "TopCoder" }
        if host.contains("github") { return "GitHub" }
        if host.contains("wikipedia") { return "Wikipedia" }
        if host.contains("e-maxx") { return "e-maxx" }
        return host.replacingOccurrences(of: "www.", with: "")
    }

    static func platformSymbol(for platformName: String) -> String {
        switch platformName {
        case "Codeforces": return "chart.bar.fill"
        case "LeetCode": return "curlybraces"
        case "AtCoder": return "flag.checkered"
        case "CSES": return "terminal"
        case "SPOJ", "UVa", "VJudge", "CodeChef": return "laptopcomputer"
        case "GitHub": return "chevron.left.forwardslash.chevron.right"
        case "Wikipedia": return "book.closed"
        default: return "safari"
        }
    }
}
