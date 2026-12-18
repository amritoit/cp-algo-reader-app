# CPAlgoReader

A native SwiftUI & WebKit reader for [cp-algorithms.com](https://cp-algorithms.com) built for **iOS**, **iPadOS**, and **macOS**. Designed for competitive programmers who want fast local search, reliable offline reading (including MathJax equations and code blocks), personal study notes, bookmarks, dark mode, and in-app access to linked practice problems.

## Features

- **Clean Reader & Dark Mode**
  - Strips navigation chrome and banners in Clean Reader Mode for distraction-free reading.
  - Supports **System**, **Light**, and **Dark** appearance modes across both live and offline pages (using `WKUserScript` + `MutationObserver` injection), plus optional smart dark mode for external problem pages.
- **Local Search Index**
  - Downloads and caches the cp-algorithms search index locally for instant offline-capable search across articles and sections.
  - Supports **All**, **Articles**, **Sections**, and **Offline** scopes, with configurable refresh intervals (**Every 12 Hours**, **Daily**, **Manual Only**) via `BGAppRefreshTask` on iOS and `NSBackgroundActivityScheduler` on macOS.
- **Offline Library & Full-Text Document Search**
  - Save individual articles or batch-download entire categories (with stylesheets, images, and MathJax assets served locally through a custom `cpalgo-offline://` `URLSchemeHandler`).
  - Automatically falls back to your saved offline copy if the network is unavailable.
  - Search inside downloaded offline HTML `<article>` content, personal study notes, and practice problem links with contextual snippets and match-source badges.
- **Bookmarks & Personal Study Notes**
  - Bookmark internal articles and external competitive programming problems (Codeforces, LeetCode, CSES, AtCoder, SPOJ, CodeChef, etc.).
  - Filter bookmarks (**All**, **Articles**, **External**), attach personal study notes, and search across titles, categories, notes, and URLs.
- **Practice Problems & In-App Browser**
  - Extracts external problem links from each article into a dedicated sheet with platform detection and one-tap bookmarking, opening links in an in-app browser sheet.
- **Adaptive Interface**
  - Uses a 5-tab layout (**Explore**, **Search**, **Bookmarks**, **Offline**, **Recent**) on compact iPhone screens and a `NavigationSplitView` sidebar layout on iPadOS and macOS.

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘D` | Bookmark / unbookmark current article |
| `⇧⌘S` | Download offline copy of current article |
| `⌘F` | Find in current article |
| `⇧⌘L` | Toggle Light / Dark mode |
| `⇧⌘R` | Refresh local search index |
| `⌥⌘,` | Open Index & Offline Settings |

## Project Structure

```text
AlgoReaderProject/
├── AlgoReaderProject.xcodeproj/
├── CPAlgoReader/
│   ├── MyApp.swift                    # App entry point, menu commands & background refresh
│   ├── ContentView.swift              # Adaptive TabView (iPhone) & NavigationSplitView (iPad/Mac)
│   ├── Info.plist                     # BGTaskScheduler identifier & background fetch mode
│   ├── Assets.xcassets/               # App icons and accent color
│   ├── Models/
│   │   └── AlgorithmModels.swift      # Article, search hit, bookmark & offline models
│   ├── Services/
│   │   ├── AppState.swift             # WebPage state, reader CSS/theme scripts & navigation
│   │   ├── HTMLTextUtilities.swift    # HTML parsing, entity decoding & offline rewriting
│   │   ├── LocalSearchIndex.swift     # Search index builder & local ranking engine
│   │   └── OfflineLibraryService.swift# Persistence, offline asset caching & document search
│   └── Views/
│       ├── AlgorithmReaderView.swift  # WebView reader, toolbar, offline switch & problem sheet
│       ├── TopicBrowseView.swift      # Hierarchical topic & category browser
│       ├── LocalSearchView.swift      # Scoped search results view
│       ├── BookmarksView.swift        # Searchable & filterable bookmarks list
│       ├── OfflineNotesView.swift     # Offline library manager & full-text search
│       ├── RecentHistoryView.swift    # Recently visited articles
│       ├── ExternalBrowserSheet.swift # In-app browser for external practice problems
│       ├── StudyNoteEditorSheet.swift # Modal editor for personal study notes
│       └── IndexSettingsSheet.swift   # Theme, index refresh, storage & history settings
├── CPAlgoReaderTests/
│   └── MyAppTests.swift               # Swift Testing unit tests
└── CPAlgoReaderUITests/
    └── CPAlgoReaderUITests.swift      # UI test target
```

## Getting Started

1. Clone the repository and open `AlgoReaderProject.xcodeproj` in Xcode.
2. Select the **CPAlgoReader** target → **Signing & Capabilities**, and choose your Apple Development team.
3. Select the **CPAlgoReader** scheme and pick an iOS Simulator, Mac, or connected iOS device.
4. Build and run with `⌘R`.

> **Note:** When running on a physical iPhone with a free Personal Team Apple ID, iOS development provisioning profiles expire after 7 days. Re-running from Xcode (`⌘R`) refreshes the signature without deleting your saved bookmarks, notes, or offline downloads.

## Running Tests

Unit tests are written using Apple's **Swift Testing** framework (`Testing`) in `CPAlgoReaderTests/MyAppTests.swift` and cover:

- URL classification, canonicalization, and judge platform detection
- HTML entity decoding, navigation parsing, problem extraction, and offline HTML rewriting
- Local search index building, ranking, and scope filtering
- Bookmark, note, and history disk persistence
- Bookmark search, full-text offline HTML search, and `AppState` offline fallback
- Appearance & Dark Mode resolution

Run the unit test suite in Xcode with `⌘U` (or target `CPAlgoReaderTests` on an iOS Simulator).
