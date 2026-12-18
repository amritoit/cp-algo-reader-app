import Foundation

enum HTMLTextUtilities {
    /// Extracts readable plain text from the main article body of an HTML document,
    /// skipping surrounding navigation sidebars, headers, footers, scripts, and styles.
    nonisolated static func extractArticlePlainText(from html: String) -> String {
        guard !html.isEmpty else { return "" }

        let targetSlice: String
        if let articleStart = html.range(of: "<article", options: .caseInsensitive),
           let articleTagEnd = html[articleStart.upperBound...].range(of: ">"),
           let articleEnd = html[articleTagEnd.upperBound...].range(of: "</article>", options: .caseInsensitive) {
            targetSlice = String(html[articleTagEnd.upperBound..<articleEnd.lowerBound])
        } else if let bodyStart = html.range(of: "<body", options: .caseInsensitive),
                  let bodyTagEnd = html[bodyStart.upperBound...].range(of: ">"),
                  let bodyEnd = html[bodyTagEnd.upperBound...].range(of: "</body>", options: .caseInsensitive) {
            targetSlice = String(html[bodyTagEnd.upperBound..<bodyEnd.lowerBound])
        } else {
            targetSlice = html
        }

        return plainText(from: targetSlice)
    }

    nonisolated static func plainText(from html: String) -> String {
        guard !html.isEmpty else { return "" }

        var output = ""
        output.reserveCapacity(html.count)

        var inTag = false
        var inScriptOrStyle = false
        var tagBuffer = ""
        var previousWasSpace = false

        var index = html.startIndex
        while index < html.endIndex {
            let char = html[index]

            if inTag {
                if char == ">" {
                    inTag = false
                    let lowerTag = tagBuffer.lowercased()
                    if lowerTag.hasPrefix("script") || lowerTag.hasPrefix("style") {
                        inScriptOrStyle = true
                    } else if lowerTag.hasPrefix("/script") || lowerTag.hasPrefix("/style") {
                        inScriptOrStyle = false
                    } else if lowerTag.hasPrefix("p") || lowerTag.hasPrefix("/p") ||
                                lowerTag.hasPrefix("li") || lowerTag.hasPrefix("/li") ||
                                lowerTag.hasPrefix("br") || lowerTag.hasPrefix("h") ||
                                lowerTag.hasPrefix("/h") || lowerTag.hasPrefix("div") ||
                                lowerTag.hasPrefix("pre") || lowerTag.hasPrefix("/pre") {
                        if !previousWasSpace && !output.isEmpty {
                            output.append(" ")
                            previousWasSpace = true
                        }
                    }
                    tagBuffer.removeAll(keepingCapacity: true)
                } else {
                    if tagBuffer.count < 16 {
                        tagBuffer.append(char)
                    }
                }
                index = html.index(after: index)
                continue
            }

            if char == "<" {
                inTag = true
                tagBuffer.removeAll(keepingCapacity: true)
                index = html.index(after: index)
                continue
            }

            if inScriptOrStyle {
                index = html.index(after: index)
                continue
            }

            if char == "&", let semi = html[index...].firstIndex(of: ";") {
                let distance = html.distance(from: index, to: semi)
                if distance <= 12 {
                    let entity = String(html[html.index(after: index)..<semi])
                    if let decoded = decodeHTMLEntity(entity) {
                        for scalar in decoded {
                            if scalar.isWhitespace {
                                if !previousWasSpace && !output.isEmpty {
                                    output.append(" ")
                                    previousWasSpace = true
                                }
                            } else {
                                output.append(scalar)
                                previousWasSpace = false
                            }
                        }
                        index = html.index(after: semi)
                        continue
                    }
                }
            }

            if char.isWhitespace || char.isNewline {
                if !previousWasSpace && !output.isEmpty {
                    output.append(" ")
                    previousWasSpace = true
                }
            } else {
                output.append(char)
                previousWasSpace = false
            }

            index = html.index(after: index)
        }

        return output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated static func decodeHTMLEntity(_ entity: String) -> String? {
        switch entity {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos", "#39": return "'"
        case "nbsp", "emsp", "ensp", "thinsp": return " "
        case "mdash": return "—"
        case "ndash": return "–"
        case "hellip": return "…"
        case "laquo": return "«"
        case "raquo": return "»"
        case "cdot": return "·"
        case "times": return "×"
        case "le": return "≤"
        case "ge": return "≥"
        default:
            if entity.hasPrefix("#x") || entity.hasPrefix("#X") {
                if let code = UInt32(entity.dropFirst(2), radix: 16),
                   let scalar = UnicodeScalar(code) {
                    return String(scalar)
                }
            } else if entity.hasPrefix("#") {
                if let code = UInt32(entity.dropFirst(1), radix: 10),
                   let scalar = UnicodeScalar(code) {
                    return String(scalar)
                }
            }
            return nil
        }
    }

    /// Parses https://cp-algorithms.com/navigation.html's nested <ul><li> structure into TopicCategory hierarchy.
    nonisolated static func parseNavigationHTML(_ html: String, tagsByPath: [String: [String]] = [:]) -> [TopicCategory] {
        guard let articleStart = html.range(of: "<article"),
              let articleTagEnd = html[articleStart.upperBound...].range(of: ">"),
              let articleEnd = html[articleTagEnd.upperBound...].range(of: "</article>") else {
            return []
        }

        let articleBody = String(html[articleTagEnd.upperBound..<articleEnd.lowerBound])
        guard let firstUL = articleBody.range(of: "<ul>") else {
            return []
        }

        let listSlice = String(articleBody[firstUL.lowerBound...])
        let nodes = parseListNodes(from: listSlice)

        var categories: [TopicCategory] = []
        for topNode in nodes {
            let categoryName = topNode.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !categoryName.isEmpty, categoryName.lowercased() != "home" else {
                continue
            }

            var subcategories: [TopicSubcategory] = []
            var directArticles: [AlgorithmArticle] = []

            for child in topNode.children {
                if let href = child.href {
                    let cleanPath = normalizeRelativePath(href)
                    let article = AlgorithmArticle(
                        id: cleanPath,
                        title: child.title,
                        relativePath: cleanPath,
                        categoryPath: [categoryName, child.title],
                        tags: tagsByPath[cleanPath] ?? []
                    )
                    directArticles.append(article)
                } else if !child.children.isEmpty {
                    let subName = child.title
                    let articles = child.children.compactMap { leaf -> AlgorithmArticle? in
                        guard let href = leaf.href else { return nil }
                        let cleanPath = normalizeRelativePath(href)
                        return AlgorithmArticle(
                            id: cleanPath,
                            title: leaf.title,
                            relativePath: cleanPath,
                            categoryPath: [categoryName, subName, leaf.title],
                            tags: tagsByPath[cleanPath] ?? []
                        )
                    }
                    if !articles.isEmpty {
                        subcategories.append(
                            TopicSubcategory(
                                id: "\(categoryName)/\(subName)",
                                name: subName,
                                articles: articles
                            )
                        )
                    }
                }
            }

            if !subcategories.isEmpty || !directArticles.isEmpty {
                categories.append(
                    TopicCategory(
                        id: categoryName,
                        name: categoryName,
                        subcategories: subcategories,
                        directArticles: directArticles
                    )
                )
            }
        }

        return categories
    }

    private struct ParsedListNode {
        var title: String
        var href: String?
        var children: [ParsedListNode]
    }

    private nonisolated static func parseListNodes(from html: String) -> [ParsedListNode] {
        var index = html.startIndex

        func skipWhitespace() {
            while index < html.endIndex && (html[index].isWhitespace || html[index].isNewline) {
                index = html.index(after: index)
            }
        }

        func consumeUL() -> [ParsedListNode] {
            guard let ulOpen = html[index...].range(of: "<ul") else { return [] }
            guard let ulOpenEnd = html[ulOpen.upperBound...].range(of: ">") else { return [] }
            index = ulOpenEnd.upperBound

            var items: [ParsedListNode] = []
            while index < html.endIndex {
                skipWhitespace()
                if html[index...].hasPrefix("</ul>") {
                    index = html.index(index, offsetBy: 5)
                    break
                }
                if html[index...].hasPrefix("<li") {
                    if let node = consumeLI() {
                        items.append(node)
                    }
                } else if let nextTag = html[index...].firstIndex(of: "<") {
                    index = nextTag
                    if !html[index...].hasPrefix("</ul>") && !html[index...].hasPrefix("<li") {
                        index = html.index(after: index)
                    }
                } else {
                    break
                }
            }
            return items
        }

        func consumeLI() -> ParsedListNode? {
            guard let liOpenEnd = html[index...].range(of: ">") else { return nil }
            index = liOpenEnd.upperBound

            var rawLabel = ""
            var children: [ParsedListNode] = []

            while index < html.endIndex {
                if html[index...].hasPrefix("</li>") {
                    index = html.index(index, offsetBy: 5)
                    break
                } else if html[index...].hasPrefix("<ul") {
                    children.append(contentsOf: consumeUL())
                } else if html[index...].hasPrefix("<li") {
                    // Unclosed <li> recovery
                    break
                } else {
                    rawLabel.append(html[index])
                    index = html.index(after: index)
                }
            }

            let href = extractFirstHref(in: rawLabel)
            let title = plainText(from: rawLabel)
            guard !title.isEmpty else { return nil }
            return ParsedListNode(title: title, href: href, children: children)
        }

        return consumeUL()
    }

    private nonisolated static func extractFirstHref(in snippet: String) -> String? {
        guard let range = snippet.range(of: #"href\s*=\s*["']([^"']+)["']"#, options: .regularExpression) else {
            return nil
        }
        let match = String(snippet[range])
        guard let firstQuote = match.firstIndex(where: { $0 == "\"" || $0 == "'" }),
              let lastQuote = match.lastIndex(where: { $0 == "\"" || $0 == "'" }),
              firstQuote < lastQuote else {
            return nil
        }
        return String(match[match.index(after: firstQuote)..<lastQuote])
    }

    nonisolated static func normalizeRelativePath(_ href: String) -> String {
        var cleaned = href.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("https://cp-algorithms.com/") {
            cleaned = String(cleaned.dropFirst("https://cp-algorithms.com/".count))
        } else if cleaned.hasPrefix("http://cp-algorithms.com/") {
            cleaned = String(cleaned.dropFirst("http://cp-algorithms.com/".count))
        }
        while cleaned.hasPrefix("./") || cleaned.hasPrefix("/") {
            if cleaned.hasPrefix("./") {
                cleaned = String(cleaned.dropFirst(2))
            } else {
                cleaned = String(cleaned.dropFirst(1))
            }
        }
        return cleaned
    }

    /// Extracts external competitive programming links (Codeforces, SPOJ, LeetCode, UVa, etc.) from article HTML.
    nonisolated static func extractExternalProblemLinks(from html: String) -> [ExternalProblemLink] {
        let searchRegion: String
        if let practiceRange = html.range(of: "id=\"practice-problems\"", options: .caseInsensitive) {
            let tail = html[practiceRange.lowerBound...]
            if let contributorsRange = tail.range(of: "id=\"contributors\"", options: .caseInsensitive) {
                searchRegion = String(tail[..<contributorsRange.lowerBound])
            } else if let articleEnd = tail.range(of: "</article>") {
                searchRegion = String(tail[..<articleEnd.lowerBound])
            } else {
                searchRegion = String(tail)
            }
        } else if let articleStart = html.range(of: "<article"),
                  let articleEnd = html[articleStart.lowerBound...].range(of: "</article>") {
            searchRegion = String(html[articleStart.lowerBound..<articleEnd.lowerBound])
        } else {
            searchRegion = html
        }

        let pattern = #"<a\s+[^>]*href\s*=\s*["'](https?://[^"']+)["'][^>]*>(.*?)</a>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return []
        }

        let nsRange = NSRange(searchRegion.startIndex..<searchRegion.endIndex, in: searchRegion)
        let matches = regex.matches(in: searchRegion, options: [], range: nsRange)

        var seen = Set<String>()
        var links: [ExternalProblemLink] = []

        for match in matches {
            guard match.numberOfRanges >= 3,
                  let urlRange = Range(match.range(at: 1), in: searchRegion),
                  let textRange = Range(match.range(at: 2), in: searchRegion) else {
                continue
            }

            let urlString = String(searchRegion[urlRange])
            guard let url = URL(string: urlString) else { continue }
            if URLClassifier.isInternalCPAlgorithms(url) { continue }

            let host = (url.host ?? "").lowercased()
            if host.contains("github.com") && urlString.contains("cp-algorithms") { continue }
            if host.contains("zensical.org") || host.contains("creativecommons.org") || host.contains("e-maxx.ru") {
                continue
            }

            let title = plainText(from: String(searchRegion[textRange]))
            guard !title.isEmpty, seen.insert(urlString).inserted else { continue }

            let platform = URLClassifier.platformName(for: url)
            links.append(
                ExternalProblemLink(
                    id: urlString,
                    title: title,
                    urlString: urlString,
                    platformName: platform
                )
            )
        }

        return links
    }

    /// Extracts stylesheet URLs and image URLs referenced by a cp-algorithms HTML page.
    nonisolated static func extractAssetURLs(from html: String, pageURL: URL) -> (stylesheets: [URL], images: [URL]) {
        var stylesheets: [URL] = []
        var images: [URL] = []

        if let cssRegex = try? NSRegularExpression(
            pattern: #"<link[^>]*rel\s*=\s*["']stylesheet["'][^>]*href\s*=\s*["']([^"']+)["']"#,
            options: [.caseInsensitive]
        ) {
            let range = NSRange(html.startIndex..<html.endIndex, in: html)
            for match in cssRegex.matches(in: html, range: range) {
                if let hrefRange = Range(match.range(at: 1), in: html) {
                    let href = String(html[hrefRange])
                    if !href.contains("fonts.googleapis.com"),
                       let resolved = URL(string: href, relativeTo: pageURL)?.absoluteURL {
                        stylesheets.append(resolved)
                    }
                }
            }
        }

        if let imgRegex = try? NSRegularExpression(
            pattern: #"<img[^>]*src\s*=\s*["']([^"']+)["']"#,
            options: [.caseInsensitive]
        ) {
            let range = NSRange(html.startIndex..<html.endIndex, in: html)
            for match in imgRegex.matches(in: html, range: range) {
                if let srcRange = Range(match.range(at: 1), in: html) {
                    let src = String(html[srcRange])
                    if !src.hasPrefix("data:"),
                       let resolved = URL(string: src, relativeTo: pageURL)?.absoluteURL {
                        images.append(resolved)
                    }
                }
            }
        }

        return (stylesheets, images)
    }

    /// Rewrites downloaded cp-algorithms HTML so stylesheets, MathJax, and images load 100% locally via `cpalgo-offline://`
    /// and internal article links stay valid.
    nonisolated static func makeOfflineReadyHTML(
        rawHTML: String,
        articleURL: URL,
        cachedCSSPaths: [URL: String],
        cachedImagePaths: [URL: String],
        hasLocalMathJax: Bool,
        hasLocalConfigJS: Bool
    ) -> String {
        var html = rawHTML

        // Replace external/relative stylesheet links with local cpalgo-offline://assets/ URLs
        for (remoteURL, localAssetPath) in cachedCSSPaths {
            let offlineAssetURL = "\(CPAlgorithmsConstants.offlineScheme)://assets/\(localAssetPath)"
            html = replacingAttributeValue(in: html, matchingResolvedURL: remoteURL, relativeTo: articleURL, with: offlineAssetURL)
        }

        // Remove Google Fonts stylesheet links so offline loading never stalls on fonts.googleapis.com
        if let fontRegex = try? NSRegularExpression(
            pattern: #"<link[^>]*fonts\.googleapis\.com[^>]*>"#,
            options: [.caseInsensitive]
        ) {
            let range = NSRange(html.startIndex..<html.endIndex, in: html)
            html = fontRegex.stringByReplacingMatches(in: html, range: range, withTemplate: "")
        }

        // Remove analytics / donation / sidebar toggle scripts that aren't needed offline
        if let analyticsRegex = try? NSRegularExpression(
            pattern: #"<script[^>]*id="__analytics"[^>]*>.*?</script>"#,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) {
            let range = NSRange(html.startIndex..<html.endIndex, in: html)
            html = analyticsRegex.stringByReplacingMatches(in: html, range: range, withTemplate: "")
        }

        // Replace cached images
        for (remoteURL, localAssetPath) in cachedImagePaths {
            let offlineAssetURL = "\(CPAlgorithmsConstants.offlineScheme)://assets/\(localAssetPath)"
            html = replacingAttributeValue(in: html, matchingResolvedURL: remoteURL, relativeTo: articleURL, with: offlineAssetURL)
        }

        // Replace MathJax & config.js with local offline copies when available
        if hasLocalConfigJS {
            if let configRegex = try? NSRegularExpression(
                pattern: #"<script[^>]*src\s*=\s*["'][^"']*javascript/config\.js["'][^>]*></script>"#,
                options: [.caseInsensitive]
            ) {
                let range = NSRange(html.startIndex..<html.endIndex, in: html)
                let replacement = "<script src=\"\(CPAlgorithmsConstants.offlineScheme)://assets/config.js\"></script>"
                html = configRegex.stringByReplacingMatches(in: html, range: range, withTemplate: replacement)
            }
        }

        if hasLocalMathJax {
            if let mathRegex = try? NSRegularExpression(
                pattern: #"<script[^>]*src\s*=\s*["'][^"']*mathjax[^"']*["'][^>]*></script>"#,
                options: [.caseInsensitive]
            ) {
                let range = NSRange(html.startIndex..<html.endIndex, in: html)
                let replacement = "<script src=\"\(CPAlgorithmsConstants.offlineScheme)://assets/tex-mml-svg.js\"></script>"
                html = mathRegex.stringByReplacingMatches(in: html, range: range, withTemplate: replacement)
            }
        }

        // Remove polyfill.io/cdnjs polyfill script so offline mode doesn't hang
        if let polyRegex = try? NSRegularExpression(
            pattern: #"<script[^>]*polyfill[^>]*></script>"#,
            options: [.caseInsensitive]
        ) {
            let range = NSRange(html.startIndex..<html.endIndex, in: html)
            html = polyRegex.stringByReplacingMatches(in: html, range: range, withTemplate: "")
        }

        // Rewrite relative internal .html links to absolute https://cp-algorithms.com/... URLs
        // so our NavigationDeciding handler can route them cleanly whether online or offline!
        if let hrefRegex = try? NSRegularExpression(
            pattern: #"(<a\s+[^>]*href\s*=\s*["'])([^"'#:]+(?:#[^"']*)?)(["'])"#,
            options: [.caseInsensitive]
        ) {
            let nsString = html as NSString
            let matches = hrefRegex.matches(in: html, range: NSRange(location: 0, length: nsString.length))
            var rebuilt = html
            for match in matches.reversed() {
                guard match.numberOfRanges >= 4 else { continue }
                let hrefRange = match.range(at: 2)
                let rawHref = nsString.substring(with: hrefRange)
                if rawHref.hasPrefix("http://") || rawHref.hasPrefix("https://") || rawHref.hasPrefix("cpalgo-offline://") {
                    continue
                }
                if let resolved = URL(string: rawHref, relativeTo: articleURL)?.absoluteString,
                   let swiftRange = Range(hrefRange, in: rebuilt) {
                    rebuilt.replaceSubrange(swiftRange, with: resolved)
                }
            }
            html = rebuilt
        }

        return html
    }

    private nonisolated static func replacingAttributeValue(
        in html: String,
        matchingResolvedURL targetURL: URL,
        relativeTo baseURL: URL,
        with replacement: String
    ) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: #"(?:href|src)\s*=\s*["']([^"']+)["']"#,
            options: [.caseInsensitive]
        ) else {
            return html
        }
        let nsString = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsString.length))
        var result = html
        for match in matches.reversed() {
            guard match.numberOfRanges >= 2 else { continue }
            let valueRange = match.range(at: 1)
            let rawValue = nsString.substring(with: valueRange)
            if let resolved = URL(string: rawValue, relativeTo: baseURL)?.absoluteURL,
               resolved == targetURL,
               let swiftRange = Range(valueRange, in: result) {
                result.replaceSubrange(swiftRange, with: replacement)
            }
        }
        return result
    }
}
