import SwiftData
import SwiftUI

struct HistoryView: View {
    @Query(sort: \HistoryEntry.lastRead, order: .reverse) private var entries: [HistoryEntry]
    @Environment(\.modelContext) private var modelContext
    @Environment(AppSettings.self) private var settings
    @State private var searchText = ""
    @State private var confirmClear = false
    @State private var storageError: String?
    @State private var clearing = false
    @State private var site: SiteKind? = AppSettings.shared.site(AppSettings.shared.historySite)
    /// Choosing entries to delete (Select, or Select in an entry's context menu).
    @State private var selection: GallerySelection?
    @State private var confirmDeleteChosen = false

    private var siteEntries: [HistoryEntry] {
        guard let site else { return entries }
        return entries.filter { $0.siteKind == site }
    }

    private var showsSites: Bool { site == nil && settings.enabledSites.count > 1 }

    /// The entries chosen (Select), as they show.
    private var chosenEntries: [HistoryEntry] {
        guard let selection else { return [] }
        let keys = Set(selection.keys)
        return filtered.filter { keys.contains($0.key) }
    }

    private var filtered: [HistoryEntry] {
        let text = searchText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return siteEntries }
        return siteEntries.filter {
            $0.title.localizedCaseInsensitiveContains(text) || "\($0.gid)" == text
        }
    }

    private struct DaySection: Identifiable {
        let day: Date
        let entries: [HistoryEntry]
        var id: Date { day }
    }

    private var sections: [DaySection] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: filtered) { calendar.startOfDay(for: $0.lastRead) }
        return grouped.keys.sorted(by: >).map { DaySection(day: $0, entries: grouped[$0] ?? []) }
    }

    var body: some View {
        Group {
            if settings.libraryStyle == .cards {
                cards
            } else {
                list
            }
        }
        .hidesBarsOnScroll()
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView("No History", systemImage: "clock",
                                       description: Text("Galleries you open appear here."))
            } else if filtered.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        }
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Search History")
        .barToolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(selection == nil ? "Select" : "Done") {
                    selection = selection == nil ? GallerySelection() : nil
                }
                .fontWeight(selection == nil ? .regular : .semibold)
                .disabled(selection == nil && entries.isEmpty)
            }
            ToolbarItem(placement: .topBarTrailing) {
                SiteFilterMenu(site: $site)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Clear", systemImage: "trash") { confirmClear = true }
                    .disabled(entries.isEmpty || clearing)
                    .confirmationDialog("Clear all history?", isPresented: $confirmClear, titleVisibility: .visible) {
                        Button("Clear History", role: .destructive) {
                            clearHistory()
                        }
                    }
            }
        }
        .environment(\.showsSiteBadge, showsSites)
        .environment(\.gallerySelection, selection)
        .environment(\.gallerySelect) { item in selection = GallerySelection(item) }
        // While choosing: the selection bar takes the tab bar's place.
        .toolbar(selection == nil ? .automatic : .hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom) {
            if let selection {
                GallerySelectionBar(selection: selection, items: filtered.map(\.item), action: "Delete") {
                    confirmDeleteChosen = true
                }
            }
        }
        .confirmationDialog("Delete \(chosenEntries.count) from history?", isPresented: $confirmDeleteChosen, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                for entry in chosenEntries { delete(entry) }
                selection = nil
            }
        }
        .onAppear {
            if settings.historySite == .follow { site = settings.site(.follow) }
        }
        .alert("Couldn't Save", isPresented: Binding(
            get: { storageError != nil }, set: { if !$0 { storageError = nil } }
        )) { Button("OK") { storageError = nil } } message: { Text(storageError ?? "") }
    }

    /// Cards like Favorites (in the list style), by day.
    private var cards: some View {
        let byID = Dictionary(filtered.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        var blocks: [GalleryBlock] = []
        for section in sections {
            let day = "\(section.day.timeIntervalSinceReferenceDate)"
            blocks.append(.view("title-\(day)") { SectionTitle(title: "\(title(for: section.day))") })
            blocks.append(.cards("day-\(day)", section.entries.map(\.item)))
        }
        blocks.append(.view("bottom") { Color.clear.frame(height: 16) })
        // History is on the device: a double tap just goes to the top.
        return GalleryList(blocks: blocks, tab: .history, hidesBars: false)
        .environment(\.galleryCoverBadge) { item in
            AnyView(ReadingProgressBar(entry: byID[item.uid]))
        }
        .environment(\.galleryMenuActions) { item in
            [GalleryMenuAction(title: String(localized: "Delete"), systemImage: "trash", destructive: true) {
                if let entry = byID[item.uid] { delete(entry) }
            }]
        }
    }

    /// Rows with the page read, by day.
    private var list: some View {
        List {
            ForEach(sections) { section in
                Section {
                    ForEach(section.entries) { entry in
                        GalleryRow(item: entry.item, subtitle: subtitle(entry))
                    }
                    .onDelete { offsets in
                        // The same deletion as the card's menu: it is synced too.
                        for entry in offsets.map({ section.entries[$0] }) { delete(entry) }
                    }
                } header: {
                    Text(title(for: section.day))
                }
            }
        }
        .listStyle(.plain)
        .tabTapScrolling(.history) {}
    }

    private func delete(_ entry: HistoryEntry) {
        let key = entry.key
        let readAt = entry.lastRead
        Task { @MainActor in
            var deleting = false
            do {
                try await HistorySync.shared.repository.delete(storageKey: key)
                try modelContext.save() // Keep unrelated pending progress out of deletion rollback.
                deleting = true
                if entry.modelContext != nil, entry.lastRead == readAt { modelContext.delete(entry) }
                try modelContext.save()
            } catch {
                if deleting { modelContext.rollback() }
                storageError = error.localizedDescription
            }
        }
    }

    private func clearHistory() {
        guard !clearing else { return }
        clearing = true
        let pending = entries.map { ($0, $0.lastRead) }
        Task { @MainActor in
            defer { clearing = false }
            var deleting = false
            do {
                try await HistorySync.shared.repository.clear()
                try modelContext.save()
                deleting = true
                for (entry, readAt) in pending where entry.modelContext != nil && entry.lastRead == readAt { modelContext.delete(entry) }
                try modelContext.save()
            } catch {
                if deleting { modelContext.rollback() }
                storageError = error.localizedDescription
            }
        }
    }

    private func subtitle(_ entry: HistoryEntry) -> String {
        let time = entry.lastRead.formatted(date: .omitted, time: .shortened)
        guard entry.numPages > 0 else { return time }
        return String(localized: "Page \(entry.lastPage + 1) of \(entry.numPages) · \(time)")
    }

    private func title(for day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return String(localized: "Today") }
        if calendar.isDateInYesterday(day) { return String(localized: "Yesterday") }
        return day.formatted(date: .complete, time: .omitted)
    }
}

/// How far a gallery has been read: a thin bar at the bottom of its cover.
private struct ReadingProgressBar: View {
    let entry: HistoryEntry?

    var body: some View {
        if let entry, entry.numPages > 1, entry.lastPage > 0 {
            let fraction = min(Double(entry.lastPage + 1) / Double(entry.numPages), 1)
            Capsule()
                .fill(.black.opacity(0.35))
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(.white)
                            .frame(width: max(proxy.size.width * fraction, 4))
                    }
                }
                .frame(height: 4)
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .accessibilityHidden(true)
        }
    }
}
