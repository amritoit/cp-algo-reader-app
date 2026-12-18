import SwiftUI

struct IndexSettingsSheet: View {
    @Bindable var appState: AppState

    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingClearOffline = false

    private var formattedOfflineSize: String {
        ByteCountFormatter.string(fromByteCount: appState.libraryService.totalOfflineBytes, countStyle: .file)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $appState.appearance) {
                        ForEach(AppAppearance.allCases) { mode in
                            Label(mode.rawValue, systemImage: mode.symbolName)
                                .tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Local Search Index") {
                    LabeledContent("Indexed Articles", value: "\(appState.totalIndexedArticles)")
                    LabeledContent("Indexed Sections", value: "\(appState.totalIndexedSections)")

                    if let updatedAt = appState.indexUpdatedAt {
                        LabeledContent("Last Refreshed") {
                            Text("\(Text(updatedAt, style: .relative)) ago")
                        }
                    } else {
                        LabeledContent("Last Refreshed", value: "Never")
                    }

                    if let error = appState.indexRefreshError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    Picker("Background Refresh", selection: $appState.refreshSchedule) {
                        ForEach(IndexRefreshSchedule.allCases) { schedule in
                            Text(schedule.rawValue).tag(schedule)
                        }
                    }

                    Button {
                        Task {
                            await appState.refreshSearchIndex(force: true)
                        }
                    } label: {
                        HStack {
                            Label("Refresh Search Index Now", systemImage: "arrow.clockwise")
                            Spacer()
                            if appState.isRefreshingIndex {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                    }
                    .disabled(appState.isRefreshingIndex)
                }

                Section("Offline Library") {
                    LabeledContent("Downloaded Notes", value: "\(appState.libraryService.offlineArticles.count)")
                    LabeledContent("Storage Used", value: formattedOfflineSize)

                    Button("Clear All Offline Downloads", role: .destructive) {
                        isConfirmingClearOffline = true
                    }
                    .disabled(appState.libraryService.offlineArticles.isEmpty)
                }

                Section("History & Bookmarks") {
                    LabeledContent("Bookmarks", value: "\(appState.libraryService.bookmarks.count)")
                    LabeledContent("Recent Articles", value: "\(appState.libraryService.recentHistory.count)")

                    Button("Clear Recent History", role: .destructive) {
                        appState.libraryService.clearHistory()
                    }
                    .disabled(appState.libraryService.recentHistory.isEmpty)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Index & Offline Settings")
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
            .confirmationDialog(
                "Remove all downloaded offline articles?",
                isPresented: $isConfirmingClearOffline,
                titleVisibility: .visible
            ) {
                Button("Delete All Offline Notes", role: .destructive) {
                    appState.libraryService.clearAllOfflineArticles()
                    if appState.isViewingOfflineCopy {
                        appState.toggleOfflineVsLiveMode()
                    }
                }
                Button("Cancel", role: .cancel) { }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 420)
        #endif
    }
}
