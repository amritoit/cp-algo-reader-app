import SwiftUI
import WebKit

struct ExternalBrowserSheet: View {
    let initialURL: URL
    @Bindable var appState: AppState

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openInSystemBrowser

    @State private var externalPage: WebPage
    @State private var currentURL: URL
    @State private var navigationObserverTask: Task<Void, Never>?
    @State private var isExternalDarkModeEnabled: Bool
    private let userContentController: WKUserContentController

    init(initialURL: URL, appState: AppState) {
        self.initialURL = initialURL
        self.appState = appState

        let darkEnabled = appState.isDarkModeActive
        _isExternalDarkModeEnabled = State(initialValue: darkEnabled)

        var config = WebPage.Configuration()
        config.defaultNavigationPreferences.allowsContentJavaScript = true
        let controller = config.userContentController
        self.userContentController = controller
        let initialScript = Self.externalThemeJavaScript(darkMode: darkEnabled)
        controller.addUserScript(WKUserScript(source: initialScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: initialScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))

        let decider = ExternalBrowserNavigationDecider()
        _externalPage = State(initialValue: WebPage(configuration: config, navigationDecider: decider))
        _currentURL = State(initialValue: initialURL)
    }

    private var browserBackgroundColor: Color {
        #if os(macOS)
        Color(nsColor: .windowBackgroundColor)
        #else
        Color(uiColor: .systemBackground)
        #endif
    }

    private var activeTitle: String {
        let trimmed = externalPage.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? URLClassifier.platformName(for: currentURL) : trimmed
    }

    private var isBookmarked: Bool {
        appState.libraryService.isBookmarked(url: currentURL)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if externalPage.isLoading {
                    ProgressView(value: max(0.05, externalPage.estimatedProgress))
                        .progressViewStyle(.linear)
                        .tint(.accentColor)
                }

                WebView(externalPage)
                    .webViewContentBackground(.hidden)
                    .background(browserBackgroundColor)
                    .webViewBackForwardNavigationGestures(.enabled)
                    .webViewTextSelection(.enabled)
                    .webViewMagnificationGestures(.enabled)
                    .webViewLinkPreviews(.enabled)
            }
            .navigationTitle(activeTitle)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .principal) {
                    HStack(spacing: 4) {
                        Image(systemName: currentURL.scheme == "https" ? "lock.fill" : "globe")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(URLClassifier.platformName(for: currentURL))
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.quaternary.opacity(0.6), in: Capsule())
                }

                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        if let backItem = externalPage.backForwardList.backList.last {
                            externalPage.load(backItem)
                        }
                    } label: {
                        Label("Back", systemImage: "chevron.backward")
                    }
                    .disabled(externalPage.backForwardList.backList.isEmpty)

                    Button {
                        if let forwardItem = externalPage.backForwardList.forwardList.first {
                            externalPage.load(forwardItem)
                        }
                    } label: {
                        Label("Forward", systemImage: "chevron.forward")
                    }
                    .disabled(externalPage.backForwardList.forwardList.isEmpty)

                    Button {
                        if externalPage.isLoading {
                            externalPage.stopLoading()
                        } else {
                            externalPage.reload()
                        }
                    } label: {
                        Label(
                            externalPage.isLoading ? "Stop" : "Reload",
                            systemImage: externalPage.isLoading ? "xmark" : "arrow.clockwise"
                        )
                    }

                    Button {
                        appState.libraryService.toggleBookmark(
                            url: currentURL,
                            title: activeTitle,
                            categoryBreadcrumb: URLClassifier.platformName(for: currentURL)
                        )
                    } label: {
                        Label(
                            isBookmarked ? "Bookmarked" : "Bookmark",
                            systemImage: isBookmarked ? "bookmark.fill" : "bookmark"
                        )
                        .foregroundStyle(isBookmarked ? .orange : .primary)
                    }

                    Menu {
                        Toggle(isOn: $isExternalDarkModeEnabled) {
                            Label("Dark Page Mode", systemImage: "moon.fill")
                        }

                        Divider()

                        ShareLink(item: currentURL) {
                            Label("Share Link", systemImage: "square.and.arrow.up")
                        }

                        Button {
                            openInSystemBrowser(currentURL)
                        } label: {
                            Label("Open in Default Browser", systemImage: "safari")
                        }
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                }
            }
        }
        .task(id: initialURL) {
            observeNavigations()
            do {
                for try await _ in externalPage.load(initialURL) { }
            } catch {
                // Handled gracefully by WebView/navigation state
            }
        }
        .onChange(of: appState.isDarkModeActive) { _, newValue in
            isExternalDarkModeEnabled = newValue
        }
        .onChange(of: isExternalDarkModeEnabled) { _, newValue in
            rebuildUserScripts(darkMode: newValue)
            Task {
                await applyExternalTheme()
            }
        }
        .onDisappear {
            navigationObserverTask?.cancel()
        }
        #if os(macOS)
        .frame(minWidth: 880, minHeight: 620)
        #endif
    }

    private func observeNavigations() {
        navigationObserverTask?.cancel()
        navigationObserverTask = Task {
            while !Task.isCancelled {
                do {
                    for try await event in externalPage.navigations {
                        switch event {
                        case .committed:
                            await applyExternalTheme()
                        case .finished:
                            if let url = externalPage.url {
                                currentURL = url
                            }
                            await applyExternalTheme()
                        default:
                            break
                        }
                    }
                } catch is CancellationError {
                    break
                } catch {
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
        }
    }

    private func rebuildUserScripts(darkMode: Bool) {
        userContentController.removeAllUserScripts()
        let script = Self.externalThemeJavaScript(darkMode: darkMode)
        userContentController.addUserScript(
            WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
        userContentController.addUserScript(
            WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        )
    }

    private func applyExternalTheme() async {
        _ = try? await externalPage.callJavaScript(
            Self.externalThemeJavaScript(darkMode: isExternalDarkModeEnabled)
        )
    }

    private static func externalThemeJavaScript(darkMode: Bool) -> String {
        let darkEnabled = darkMode ? "true" : "false"
        let smartDarkCSS = """
        html.cpalgo-smart-dark {
            filter: invert(0.92) hue-rotate(180deg) !important;
            background-color: #121318 !important;
        }
        html.cpalgo-smart-dark img,
        html.cpalgo-smart-dark video,
        html.cpalgo-smart-dark canvas,
        html.cpalgo-smart-dark iframe {
            filter: invert(1) hue-rotate(180deg) !important;
        }
        """

        guard let encodedData = try? JSONEncoder().encode(smartDarkCSS),
              let quotedCSS = String(data: encodedData, encoding: .utf8) else {
            return ""
        }

        return """
        (function() {
            const darkEnabled = \(darkEnabled);
            const smartCSS = \(quotedCSS);

            function parseLuminance(bg) {
                if (!bg || bg === 'transparent') return null;
                const match = bg.match(/rgba?\\((\\d+),\\s*(\\d+),\\s*(\\d+)(?:,\\s*([\\d.]+))?\\)/);
                if (!match) return null;
                const alpha = match[4] !== undefined ? parseFloat(match[4]) : 1;
                if (alpha === 0) return null;
                const r = parseInt(match[1], 10);
                const g = parseInt(match[2], 10);
                const b = parseInt(match[3], 10);
                return 0.2126 * r + 0.7152 * g + 0.0722 * b;
            }

            function pageIsAlreadyDark() {
                if (document.body) {
                    const bodyLum = parseLuminance(getComputedStyle(document.body).backgroundColor);
                    if (bodyLum !== null) return bodyLum < 128;
                }
                if (document.documentElement) {
                    const htmlLum = parseLuminance(getComputedStyle(document.documentElement).backgroundColor);
                    if (htmlLum !== null) return htmlLum < 128;
                }
                return false;
            }

            function applyExternalTheme() {
                const root = document.documentElement;
                if (!root) return;
                const container = document.head || root;
                let style = document.getElementById('cpalgo-external-dark-style');

                if (!darkEnabled) {
                    root.style.colorScheme = 'light';
                    root.classList.remove('cpalgo-smart-dark');
                    if (style) style.remove();
                    return;
                }

                root.style.colorScheme = 'dark';
                if (!style) {
                    style = document.createElement('style');
                    style.id = 'cpalgo-external-dark-style';
                    container.appendChild(style);
                }
                if (style.textContent !== smartCSS) {
                    style.textContent = smartCSS;
                }

                if (pageIsAlreadyDark()) {
                    root.classList.remove('cpalgo-smart-dark');
                } else {
                    root.classList.add('cpalgo-smart-dark');
                }
            }

            applyExternalTheme();
            if (!window.__cpalgoExternalThemeListeners) {
                window.__cpalgoExternalThemeListeners = true;
                document.addEventListener('DOMContentLoaded', applyExternalTheme);
                window.addEventListener('load', applyExternalTheme);
            }
        })();
        """
    }
}
