import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// The built-in Finder: the module's connected folders as tabs, a breadcrumb and a sortable table.
struct FilesView: View {
    @Environment(AppModel.self) private var app
    let module: Module
    @Bindable var browser: FileBrowser
    @ViewState private var selection = Set<URL>()
    @ViewState private var previewURL: URL?
    @ViewState private var renaming: FileItem?
    @ViewState private var newName = ""
    @ViewState private var dropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            if module.folders.isEmpty {
                EmptyState(symbol: "folder.badge.plus", title: "Connect a folder",
                           detail: "Pick the folders that belong to \(module.name): lecture slides, exercises, notes. You can connect as many as you like.") {
                    Button { addFolders() } label: { Label("Connect Folders…", systemImage: "folder.badge.plus") }
                        .neutralButton(prominent: true)
                }
                .frame(maxHeight: .infinity)
            } else {
                rootBar
                pathBar
                Divider().opacity(0.4)
                content
            }
        }
        .onAppear { browser.sync(with: module.folderURLs) }
        .onChange(of: module.folders) { browser.sync(with: module.folderURLs) }
        .onChange(of: browser.current) { selection = [] }
        .quickLookPreview($previewURL, in: browser.visibleItems.filter { !$0.browsable }.map(\.url))
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") { if let item = renaming { browser.rename(item, to: newName) }; renaming = nil }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
    }

    // MARK: Bars

    /// One pill per connected folder.
    private var rootBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(module.folderURLs, id: \.path) { url in
                    let selected = browser.root?.path == url.path
                    Button { browser.openRoot(url) } label: {
                        HStack(spacing: 6) {
                            Image(nsImage: FileBrowser.icon(for: url)).resizable().frame(width: 16, height: 16)
                            Text(url.lastPathComponent).lineLimit(1)
                        }
                        .font(.app(.callout).weight(selected ? .semibold : .regular))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(selected ? module.color.color.opacity(0.18) : ThemeColors.raised.opacity(0.5), in: Capsule())
                        .overlay(Capsule().strokeBorder(selected ? module.color.color.opacity(0.5) : ThemeColors.border, lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .help(url.abbreviatedPath)
                    .contextMenu {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                        Button("Open in Terminal") { openInTerminal(url) }
                        Divider()
                        Button("Disconnect from Module", role: .destructive) { app.modules.removeFolder(url.path, from: module.id) }
                    }
                }
                Button { addFolders() } label: { Image(systemName: "plus").padding(6) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Connect more folders")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
    }

    private var pathBar: some View {
        HStack(spacing: 8) {
            Button { browser.goBack() } label: { Image(systemName: "chevron.left") }
                .disabled(browser.backStack.isEmpty)
            Button { browser.goForward() } label: { Image(systemName: "chevron.right") }
                .disabled(browser.forwardStack.isEmpty)
            Button { browser.goUp() } label: { Image(systemName: "arrow.turn.left.up") }
                .disabled(!browser.canGoUp)
                .help("Enclosing Folder (⌘↑)")

            // Breadcrumb
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(browser.breadcrumbs.enumerated()), id: \.element) { index, url in
                        if index > 0 { Image(systemName: "chevron.compact.right").foregroundStyle(.tertiary) }
                        Button(url.lastPathComponent) { browser.navigate(to: url) }
                            .buttonStyle(.plain)
                            .font(.app(.callout).weight(index == browser.breadcrumbs.count - 1 ? .semibold : .regular))
                            .foregroundStyle(index == browser.breadcrumbs.count - 1 ? .primary : .secondary)
                    }
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal.decrease").foregroundStyle(.secondary)
                TextField("Filter", text: $browser.filter).textFieldStyle(.plain).frame(width: 140)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .glassEffect(.regular, in: .capsule)

            Menu {
                Button("New Folder") {
                    if let url = browser.newFolder(), let item = browser.items.first(where: { $0.url == url }) {
                        newName = item.name; renaming = item
                    }
                }
                Toggle("Show Hidden Files", isOn: $browser.showHidden)
                Divider()
                if let current = browser.current {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([current]) }
                    Button("Open in Terminal") { openInTerminal(current) }
                }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    // MARK: Table

    @ViewBuilder
    private var content: some View {
        if let error = browser.error {
            EmptyState(symbol: "exclamationmark.triangle", title: "Folder unavailable", detail: error) {
                if let root = browser.root, !FileManager.default.fileExists(atPath: root.path) {
                    Button("Disconnect Folder") { app.modules.removeFolder(root.path, from: module.id) }.neutralButton()
                }
            }
            .frame(maxHeight: .infinity)
        } else {
            Table(of: FileItem.self, selection: $selection, sortOrder: $browser.sortOrder) {
                TableColumn("Name", value: \.name, comparator: .localizedStandard) { item in
                    HStack(spacing: 8) {
                        Image(nsImage: FileBrowser.icon(for: item.url)).resizable().frame(width: 18, height: 18)
                        Text(item.name).lineLimit(1)
                    }
                }
                .width(min: 220, ideal: 420)
                TableColumn("Date Modified", value: \.modified) { item in
                    Text(item.modified.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                }
                .width(min: 120, ideal: 170)
                TableColumn("Size", value: \.size) { item in
                    Text(item.sizeLabel).foregroundStyle(.secondary)
                }
                .width(min: 60, ideal: 80)
                TableColumn("Kind", value: \.kind) { item in
                    Text(item.kind).foregroundStyle(.secondary).lineLimit(1)
                }
                .width(min: 80, ideal: 140)
            } rows: {
                ForEach(browser.visibleItems) { item in
                    TableRow(item).draggable(item.url)
                }
            }
            .scrollContentBackground(.hidden)
            .contextMenu(forSelectionType: URL.self) { urls in
                contextMenu(for: urls)
            } primaryAction: { urls in
                for url in urls { if let item = item(url) { browser.open(item) } }
            }
            .onKeyPress(.space) {
                guard let url = selection.first, let item = item(url), !item.browsable else { return .ignored }
                previewURL = previewURL == nil ? url : nil
                return .handled
            }
            .onKeyPress(keys: [.downArrow], phases: .down) { press in
                // ⌘↓ opens, like Finder.
                guard press.modifiers.contains(.command), let url = selection.first, let item = item(url) else { return .ignored }
                browser.open(item)
                return .handled
            }
            .overlay {
                if browser.visibleItems.isEmpty {
                    Text(browser.filter.isEmpty ? "This folder is empty" : "No matches")
                        .foregroundStyle(.secondary)
                }
            }
            .overlay {
                if dropTargeted {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(ThemeColors.accent, lineWidth: 2).padding(6)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                browser.copyIn(urls)
                return true
            } isTargeted: { dropTargeted = $0 }
        }
    }

    @ViewBuilder
    private func contextMenu(for urls: Set<URL>) -> some View {
        let items = urls.compactMap(item)
        if items.isEmpty {
            Button("New Folder") { _ = browser.newFolder() }
            if let current = browser.current {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([current]) }
            }
        } else {
            Button("Open") { items.forEach(browser.open) }
            if items.count == 1, let item = items.first, !item.browsable {
                openWithMenu(item.url)
                Button("Quick Look") { previewURL = item.url }
            }
            Divider()
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(items.map(\.url)) }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(items.map(\.url.path).joined(separator: "\n"), forType: .string)
            }
            if items.count == 1, let item = items.first {
                Button("Rename…") { newName = item.name; renaming = item }
                if item.browsable {
                    Button("Connect as Module Folder") { app.modules.addFolders([item.url], to: module.id) }
                }
            }
            Divider()
            Button("Move to Trash", role: .destructive) { browser.trash(items.map(\.url)) }
        }
    }

    private func openWithMenu(_ url: URL) -> some View {
        let apps = NSWorkspace.shared.urlsForApplications(toOpen: url)
        return Menu("Open With") {
            ForEach(apps.prefix(12), id: \.self) { appURL in
                Button {
                    NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: NSWorkspace.OpenConfiguration())
                } label: {
                    Label {
                        Text(FileManager.default.displayName(atPath: appURL.path).replacingOccurrences(of: ".app", with: ""))
                    } icon: {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                    }
                }
            }
        }
    }

    private func item(_ url: URL) -> FileItem? { browser.items.first { $0.url == url } }

    private func addFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Connect"
        panel.message = "Choose folders for \(module.name)"
        if panel.runModal() == .OK {
            app.modules.addFolders(panel.urls, to: module.id)
            if let first = panel.urls.first { browser.openRoot(first.standardizedFileURL) }
        }
    }

    private func openInTerminal(_ url: URL) {
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return }
        NSWorkspace.shared.open([url], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }
}
