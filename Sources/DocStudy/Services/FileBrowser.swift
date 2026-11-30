import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers

struct FileItem: Identifiable, Hashable {
    let url: URL
    let name: String
    let isDirectory: Bool
    let isPackage: Bool
    let size: Int64
    let modified: Date
    let kind: String

    var id: URL { url }
    /// Folders open in the browser; packages (.app, .key …) open like files.
    var browsable: Bool { isDirectory && !isPackage }

    var sizeLabel: String { browsable ? "--" : Format.bytes(size) }
}

/// One module's file browser: which connected folder is open, where in it, and its listing.
/// Watches the open folder so changes made in Finder show up right away.
@Observable
@MainActor
final class FileBrowser {
    let moduleID: UUID
    private(set) var root: URL?
    private(set) var current: URL?
    private(set) var items: [FileItem] = []
    private(set) var error: String?
    var filter = ""
    var showHidden = false { didSet { reload() } }
    var sortOrder = [KeyPathComparator(\FileItem.name, comparator: .localizedStandard)]
    private(set) var backStack: [URL] = []
    private(set) var forwardStack: [URL] = []

    @ObservationIgnored private var watcher: FolderWatcher?

    init(moduleID: UUID) { self.moduleID = moduleID }

    var visibleItems: [FileItem] {
        let query = filter.trimmingCharacters(in: .whitespaces)
        let filtered = query.isEmpty ? items : items.filter { $0.name.localizedCaseInsensitiveContains(query) }
        // Folders first, then the chosen column order.
        let folders = filtered.filter(\.browsable).sorted(using: sortOrder)
        let files = filtered.filter { !$0.browsable }.sorted(using: sortOrder)
        return folders + files
    }

    /// Path components from the root to the current folder.
    var breadcrumbs: [URL] {
        guard let root, let current else { return [] }
        var trail: [URL] = []
        var url = current.standardizedFileURL
        let rootPath = root.standardizedFileURL.path
        while url.path.hasPrefix(rootPath) {
            trail.insert(url, at: 0)
            if url.path == rootPath { break }
            url = url.deletingLastPathComponent().standardizedFileURL
        }
        return trail
    }

    /// Keeps the browser on a folder the module still has.
    func sync(with roots: [URL]) {
        if let root, roots.contains(where: { $0.path == root.path }) { return }
        if let first = roots.first { openRoot(first) } else {
            root = nil; current = nil; items = []; watcher = nil
        }
    }

    func openRoot(_ url: URL) {
        root = url
        backStack = []
        forwardStack = []
        show(url)
    }

    func open(_ item: FileItem) {
        if item.browsable { navigate(to: item.url) } else { NSWorkspace.shared.open(item.url) }
    }

    func navigate(to url: URL) {
        guard url != current else { return }
        if let current { backStack.append(current) }
        forwardStack = []
        show(url)
    }

    func goBack() {
        guard let previous = backStack.popLast() else { return }
        if let current { forwardStack.append(current) }
        show(previous)
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        if let current { backStack.append(current) }
        show(next)
    }

    func goUp() {
        guard let current, let root, current.standardizedFileURL.path != root.standardizedFileURL.path else { return }
        navigate(to: current.deletingLastPathComponent())
    }

    var canGoUp: Bool {
        guard let current, let root else { return false }
        return current.standardizedFileURL.path != root.standardizedFileURL.path
    }

    private func show(_ url: URL) {
        current = url
        reload()
        watcher = FolderWatcher(url: url) { [weak self] in self?.reload() }
    }

    func reload() {
        guard let current else { items = []; return }
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey, .localizedTypeDescriptionKey, .isHiddenKey]
        do {
            let urls = try FileManager.default.contentsOfDirectory(
                at: current, includingPropertiesForKeys: keys,
                options: showHidden ? [] : [.skipsHiddenFiles]
            )
            items = urls.map { url in
                let values = try? url.resourceValues(forKeys: Set(keys))
                return FileItem(
                    url: url,
                    name: url.lastPathComponent,
                    isDirectory: values?.isDirectory ?? false,
                    isPackage: values?.isPackage ?? false,
                    size: Int64(values?.fileSize ?? 0),
                    modified: values?.contentModificationDate ?? .distantPast,
                    kind: values?.localizedTypeDescription ?? ""
                )
            }
            error = nil
        } catch {
            items = []
            self.error = FileManager.default.fileExists(atPath: current.path)
                ? "Can't read this folder. \(error.localizedDescription)"
                : "This folder no longer exists. It may have been moved or renamed."
        }
    }

    // MARK: File actions

    func newFolder() -> URL? {
        guard let current else { return nil }
        var url = current.appendingPathComponent("untitled folder")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = current.appendingPathComponent("untitled folder \(n)")
            n += 1
        }
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            reload()
            return url
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    func rename(_ item: FileItem, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != item.name, !trimmed.contains("/") else { return }
        do {
            try FileManager.default.moveItem(at: item.url, to: item.url.deletingLastPathComponent().appendingPathComponent(trimmed))
            reload()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Moves to the Trash (recoverable), never deletes outright.
    func trash(_ urls: [URL]) {
        NSWorkspace.shared.recycle(urls) { [weak self] _, error in
            Task { @MainActor in
                if let error { self?.error = error.localizedDescription }
                self?.reload()
            }
        }
    }

    /// Copies dropped files into the current folder.
    func copyIn(_ urls: [URL]) {
        guard let current else { return }
        for url in urls where url.deletingLastPathComponent().standardizedFileURL != current.standardizedFileURL {
            let target = current.appendingPathComponent(url.lastPathComponent)
            do {
                try FileManager.default.copyItem(at: url, to: target)
            } catch {
                self.error = error.localizedDescription
            }
        }
        reload()
    }

    static func icon(for url: URL) -> NSImage { NSWorkspace.shared.icon(forFile: url.path) }
}

/// Calls back on the main queue whenever the folder's entries change.
final class FolderWatcher {
    private let source: DispatchSourceFileSystemObject?

    init?(url: URL, onChange: @escaping @MainActor () -> Void) {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { onChange() } }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
    }

    deinit { source?.cancel() }
}
