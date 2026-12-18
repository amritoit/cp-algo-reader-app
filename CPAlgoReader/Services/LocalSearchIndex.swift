import Foundation

nonisolated private struct RawSearchJSONPayload: Decodable, Sendable {
    struct Item: Decodable, Sendable {
        let location: String
        let level: Int?
        let title: String
        let text: String
        let path: [String]?
        let tags: [String]?
    }

    let items: [Item]
}

nonisolated struct LocalSearchEngine: Sendable {
    let documents: [SearchDocument]
    let categories: [TopicCategory]
    let articlesByPath: [String: AlgorithmArticle]
    private let invertedIndex: [String: [Int]]
    private let sortedTokens: [String]

    init(documents: [SearchDocument] = [], categories: [TopicCategory] = []) {
        self.documents = documents
        self.categories = categories

        var articleLookup: [String: AlgorithmArticle] = [:]
        for category in categories {
            for article in category.allArticles {
                articleLookup[article.relativePath] = article
            }
        }
        // Ensure any root document missing from navigation.html is still resolvable by path
        for doc in documents where doc.isArticleRoot {
            let path = doc.articleRelativePath
            if articleLookup[path] == nil {
                articleLookup[path] = AlgorithmArticle(
                    id: path,
                    title: doc.articleTitle,
                    relativePath: path,
                    categoryPath: doc.path,
                    tags: doc.tags
                )
            }
        }
        self.articlesByPath = articleLookup

        var tokenToDocs: [String: Set<Int>] = [:]
        for (docIndex, doc) in documents.enumerated() {
            let combined = [
                doc.title,
                doc.path.joined(separator: " "),
                doc.tags.joined(separator: " "),
                doc.plainText
            ].joined(separator: " ")

            for token in Self.tokenize(combined) {
                tokenToDocs[token, default: []].insert(docIndex)
            }
        }

        var indexMap: [String: [Int]] = [:]
        indexMap.reserveCapacity(tokenToDocs.count)
        for (token, indices) in tokenToDocs {
            indexMap[token] = indices.sorted()
        }
        self.invertedIndex = indexMap
        self.sortedTokens = indexMap.keys.sorted()
    }

    static func tokenize(_ text: String) -> [String] {
        let lower = text.lowercased()
        var tokens: [String] = []
        var current = ""

        for scalar in lower.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "+" || scalar == "-" || scalar == "_" {
                current.unicodeScalars.append(scalar)
            } else if !current.isEmpty {
                let trimmed = current.trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
                if !trimmed.isEmpty {
                    tokens.append(trimmed)
                    // Also index sub-parts split by '-' or '_' (e.g. "binary-exp" -> "binary", "exp")
                    if trimmed.contains("-") || trimmed.contains("_") {
                        let parts = trimmed.split { $0 == "-" || $0 == "_" }
                        for part in parts where part.count >= 2 {
                            tokens.append(String(part))
                        }
                    }
                }
                current.removeAll(keepingCapacity: true)
            }
        }

        if !current.isEmpty {
            let trimmed = current.trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
            if !trimmed.isEmpty {
                tokens.append(trimmed)
                if trimmed.contains("-") || trimmed.contains("_") {
                    let parts = trimmed.split { $0 == "-" || $0 == "_" }
                    for part in parts where part.count >= 2 {
                        tokens.append(String(part))
                    }
                }
            }
        }

        return tokens
    }

    func search(
        query: String,
        scope: SearchScope = .all,
        offlinePaths: Set<String> = [],
        limit: Int = 60
    ) -> [SearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let queryLower = trimmed.lowercased()
        let queryTokens = Array(Set(Self.tokenize(queryLower)))
        guard !queryTokens.isEmpty else { return [] }

        // Gather candidate document indices via inverted index (prefix-aware for last token / all tokens)
        var candidateSets: [Set<Int>] = []
        for token in queryTokens {
            var matchedForToken = Set<Int>()
            if let exact = invertedIndex[token] {
                matchedForToken.formUnion(exact)
            }
            if token.count >= 2 {
                for indexedToken in tokensWithPrefix(token) {
                    if let docs = invertedIndex[indexedToken] {
                        matchedForToken.formUnion(docs)
                    }
                    if matchedForToken.count > 600 { break }
                }
            }
            if matchedForToken.isEmpty {
                return []
            }
            candidateSets.append(matchedForToken)
        }

        guard var candidates = candidateSets.min(by: { $0.count < $1.count }) else {
            return []
        }
        for set in candidateSets {
            candidates.formIntersection(set)
        }

        var hits: [SearchHit] = []
        hits.reserveCapacity(min(candidates.count, limit))

        for docIndex in candidates {
            let doc = documents[docIndex]

            switch scope {
            case .all:
                break
            case .articles:
                guard doc.isArticleRoot else { continue }
            case .sections:
                guard !doc.isArticleRoot else { continue }
            case .offlineOnly:
                guard offlinePaths.contains(doc.articleRelativePath) else { continue }
            }

            let score = scoreDocument(doc, queryLower: queryLower, queryTokens: queryTokens)
            if score > 0 {
                let snippet = makeSnippet(for: doc, queryLower: queryLower, queryTokens: queryTokens)
                hits.append(SearchHit(id: doc.id, document: doc, score: score, snippet: snippet))
            }
        }

        hits.sort {
            if $0.score != $1.score {
                return $0.score > $1.score
            }
            if $0.document.isArticleRoot != $1.document.isArticleRoot {
                return $0.document.isArticleRoot && !$1.document.isArticleRoot
            }
            return $0.document.title.localizedCaseInsensitiveCompare($1.document.title) == .orderedAscending
        }

        if hits.count > limit {
            return Array(hits.prefix(limit))
        }
        return hits
    }

    private func tokensWithPrefix(_ prefix: String) -> ArraySlice<String> {
        var low = 0
        var high = sortedTokens.count
        while low < high {
            let mid = (low + high) / 2
            if sortedTokens[mid] < prefix {
                low = mid + 1
            } else {
                high = mid
            }
        }
        let start = low
        var end = start
        while end < sortedTokens.count && sortedTokens[end].hasPrefix(prefix) && (end - start) < 40 {
            end += 1
        }
        return sortedTokens[start..<end]
    }

    private func scoreDocument(_ doc: SearchDocument, queryLower: String, queryTokens: [String]) -> Double {
        let titleLower = doc.title.lowercased()
        let pathLower = doc.path.joined(separator: " ").lowercased()
        let tagsLower = doc.tags.joined(separator: " ").lowercased()
        let bodyLower = doc.plainText.lowercased()

        var score = 0.0

        if titleLower == queryLower {
            score += 140
        } else if titleLower.hasPrefix(queryLower) {
            score += 95
        } else if titleLower.contains(queryLower) {
            score += 70
        }

        if pathLower.contains(queryLower) {
            score += 35
        }

        if tagsLower.contains(queryLower) {
            score += 25
        }

        var titleTokenMatches = 0
        for token in queryTokens {
            if titleLower.contains(token) {
                titleTokenMatches += 1
                score += 22
            } else if pathLower.contains(token) {
                score += 10
            } else if tagsLower.contains(token) {
                score += 8
            }

            if bodyLower.contains(token) {
                score += 5
            }
        }

        if titleTokenMatches == queryTokens.count {
            score += 30
        }

        if bodyLower.contains(queryLower) {
            score += 18
        }

        if doc.isArticleRoot {
            score += 14
        }

        return score
    }

    private func makeSnippet(for doc: SearchDocument, queryLower: String, queryTokens: [String]) -> String {
        let text = doc.plainText
        guard !text.isEmpty else {
            return doc.breadcrumb
        }

        let lower = text.lowercased()
        let matchRange = lower.range(of: queryLower) ?? queryTokens.lazy.compactMap { lower.range(of: $0) }.first

        guard let range = matchRange else {
            return String(text.prefix(160))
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
}

nonisolated enum SearchIndexBuilder {
    static func fetchAndBuild(using session: URLSession = .shared) async throws -> SearchIndexSnapshot {
        async let searchDataTask = fetchData(from: CPAlgorithmsConstants.searchIndexURL, session: session)
        async let navHTMLTask: String? = try? await fetchString(from: CPAlgorithmsConstants.navigationURL, session: session)

        let searchData = try await searchDataTask
        let navHTML = await navHTMLTask

        return try await Task.detached(priority: .userInitiated) {
            try buildSnapshot(searchJSONData: searchData, navigationHTML: navHTML)
        }.value
    }

    static func buildSnapshot(searchJSONData: Data, navigationHTML: String?) throws -> SearchIndexSnapshot {
        let decoded = try JSONDecoder().decode(RawSearchJSONPayload.self, from: searchJSONData)

        var tagsByArticlePath: [String: [String]] = [:]
        var documents: [SearchDocument] = []
        documents.reserveCapacity(decoded.items.count)

        for item in decoded.items {
            let cleanLocation = HTMLTextUtilities.normalizeRelativePath(item.location)
            let articlePath = cleanLocation.split(separator: "#", maxSplits: 1).first.map(String.init) ?? cleanLocation

            // Skip utility tag index anchors from cluttering article results while preserving real pages
            if articlePath == "tags.html" && cleanLocation.contains("#") {
                continue
            }

            let level = item.level ?? (cleanLocation.contains("#") ? 2 : 1)
            let tags = item.tags ?? []
            if level <= 1 && !tags.isEmpty {
                tagsByArticlePath[articlePath] = tags
            }

            let cleanTitle = HTMLTextUtilities.plainText(from: item.title)
            let cleanText = HTMLTextUtilities.plainText(from: item.text)

            documents.append(
                SearchDocument(
                    id: cleanLocation,
                    location: cleanLocation,
                    level: level,
                    title: cleanTitle.isEmpty ? item.title : cleanTitle,
                    plainText: cleanText,
                    path: item.path ?? [],
                    tags: tags
                )
            )
        }

        var categories: [TopicCategory] = []
        if let navigationHTML, !navigationHTML.isEmpty {
            categories = HTMLTextUtilities.parseNavigationHTML(navigationHTML, tagsByPath: tagsByArticlePath)
        }

        if categories.isEmpty {
            categories = fallbackCategories(from: documents)
        }

        return SearchIndexSnapshot(
            updatedAt: Date(),
            documents: documents,
            categories: categories
        )
    }

    private static func fallbackCategories(from documents: [SearchDocument]) -> [TopicCategory] {
        var order: [String] = []
        var grouped: [String: [String: [AlgorithmArticle]]] = [:]
        var directMap: [String: [AlgorithmArticle]] = [:]
        var subOrder: [String: [String]] = [:]

        for doc in documents where doc.isArticleRoot {
            guard let top = doc.path.first, top.lowercased() != "home" else { continue }
            if !order.contains(top) { order.append(top) }

            let article = AlgorithmArticle(
                id: doc.articleRelativePath,
                title: doc.articleTitle,
                relativePath: doc.articleRelativePath,
                categoryPath: doc.path,
                tags: doc.tags
            )

            if doc.path.count >= 3 {
                let sub = doc.path[1]
                if !(subOrder[top]?.contains(sub) ?? false) {
                    subOrder[top, default: []].append(sub)
                }
                grouped[top, default: [:]][sub, default: []].append(article)
            } else {
                directMap[top, default: []].append(article)
            }
        }

        return order.map { top in
            let subs = (subOrder[top] ?? []).map { sub in
                TopicSubcategory(
                    id: "\(top)/\(sub)",
                    name: sub,
                    articles: grouped[top]?[sub] ?? []
                )
            }
            return TopicCategory(
                id: top,
                name: top,
                subcategories: subs,
                directArticles: directMap[top] ?? []
            )
        }
    }

    private static func fetchData(from url: URL, session: URLSession) async throws -> Data {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 30
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return data
    }

    private static func fetchString(from url: URL, session: URLSession) async throws -> String {
        let data = try await fetchData(from: url, session: session)
        guard let str = String(data: data, encoding: .utf8) else {
            throw URLError(.cannotDecodeContentData)
        }
        return str
    }
}
