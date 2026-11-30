import Foundation
import Observation

/// The user's modules, saved as JSON in Application Support.
@Observable
@MainActor
final class ModuleStore {
    private(set) var modules: [Module] = []
    @ObservationIgnored private let file: URL

    init(file: URL = Paths.modulesFile) {
        self.file = file
        load()
    }

    func module(id: UUID) -> Module? { modules.first { $0.id == id } }

    func add(_ module: Module) {
        modules.append(module)
        save()
    }

    func update(_ module: Module) {
        guard let index = modules.firstIndex(where: { $0.id == module.id }) else { return }
        modules[index] = module
        save()
    }

    func delete(id: UUID) {
        modules.removeAll { $0.id == id }
        save()
    }

    func replaceAll(_ list: [Module]) {
        modules = list
        save()
    }

    func move(from source: IndexSet, to destination: Int) {
        modules.move(fromOffsets: source, toOffset: destination)
        save()
    }

    /// Adds folders to a module, skipping ones it already has.
    func addFolders(_ urls: [URL], to id: UUID) {
        guard var module = module(id: id) else { return }
        for url in urls where !module.folders.contains(url.standardizedFileURL.path) {
            module.folders.append(url.standardizedFileURL.path)
        }
        update(module)
    }

    func removeFolder(_ path: String, from id: UUID) {
        guard var module = module(id: id) else { return }
        module.folders.removeAll { $0 == path }
        update(module)
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: file) else { return }
        do {
            modules = try JSONDecoder.store.decode([Module].self, from: data)
        } catch {
            // Keep the unreadable file instead of overwriting it on the next save.
            let backup = file.deletingPathExtension().appendingPathExtension("broken-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: file, to: backup)
            NSLog("DocStudy: could not read \(file.path): \(error)")
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder.store.encode(modules)
            try data.write(to: file, options: .atomic)
        } catch {
            NSLog("DocStudy: could not save modules: \(error)")
        }
    }
}

extension JSONEncoder {
    static let store: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
}

extension JSONDecoder {
    static let store: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
