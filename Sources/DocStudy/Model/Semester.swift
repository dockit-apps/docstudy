import Foundation
import Observation

/// A semester with fixed dates. Its modules' study blocks only count between `start` and `end`.
struct Semester: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var start: Date
    /// Last day of the semester (inclusive).
    var end: Date
    var isArchived = false

    /// Midnight after the last day.
    var endExclusive: Date {
        Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: end))!
    }

    func contains(_ date: Date) -> Bool { date >= Calendar.current.startOfDay(for: start) && date < endExclusive }

    var isCurrent: Bool { contains(.now) }

    /// 0…1 through the semester.
    var progress: Double {
        let total = endExclusive.timeIntervalSince(start)
        guard total > 0 else { return 0 }
        return min(max(Date.now.timeIntervalSince(start) / total, 0), 1)
    }

    var dateRange: String {
        "\(start.formatted(.dateTime.day().month(.abbreviated).year())) – \(end.formatted(.dateTime.day().month(.abbreviated).year()))"
    }
}

/// Semesters, saved as JSON in Application Support (`semesters.json`).
@Observable
@MainActor
final class SemesterStore {
    private(set) var semesters: [Semester] = []
    @ObservationIgnored private let file: URL

    init(file: URL = Paths.semestersFile) {
        self.file = file
        if let data = try? Data(contentsOf: file),
           let list = try? JSONDecoder.store.decode([Semester].self, from: data) {
            semesters = list
        }
    }

    /// Newest first.
    var sorted: [Semester] { semesters.sorted { $0.start > $1.start } }
    var active: [Semester] { sorted.filter { !$0.isArchived } }

    func semester(id: UUID?) -> Semester? { id.flatMap { id in semesters.first { $0.id == id } } }

    func add(_ semester: Semester) { semesters.append(semester); save() }

    func update(_ semester: Semester) {
        guard let index = semesters.firstIndex(where: { $0.id == semester.id }) else { return }
        semesters[index] = semester
        save()
    }

    func delete(id: UUID) { semesters.removeAll { $0.id == id }; save() }

    private func save() {
        do {
            try JSONEncoder.store.encode(semesters).write(to: file, options: .atomic)
        } catch {
            NSLog("DocStudy: could not save semesters: \(error)")
        }
    }
}
