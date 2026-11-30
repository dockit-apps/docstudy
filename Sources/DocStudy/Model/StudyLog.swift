import EventKit
import Foundation
import Observation

/// Points at one occurrence of a study block. Occurrences of a repeating event share their
/// `eventIdentifier`; the original occurrence date tells them apart and survives moving the block.
struct BlockRef: Hashable, Codable {
    let id: String
    let occurrence: Date

    init(id: String, occurrence: Date) {
        self.id = id
        self.occurrence = occurrence
    }

    init(_ event: EKEvent) {
        id = event.eventIdentifier
        occurrence = event.occurrenceDate ?? event.startDate
    }

    var key: String { "\(id)|\(Int(occurrence.timeIntervalSince1970))" }
}

/// What happened in one study block: tasks checked off and Pomodoros finished.
struct StudySession: Codable, Identifiable {
    struct CompletedTask: Codable, Hashable, Identifiable {
        var reminderID: String
        var title: String
        var moduleID: UUID
        var completedAt: Date
        var id: String { reminderID }
    }

    var ref: BlockRef
    var title: String
    var start: Date
    var end: Date
    var moduleIDs: [UUID]
    var completed: [CompletedTask] = []
    var pomodoros = 0
    var focusSeconds: Double = 0
    /// "How did it go?", written after the block. Optional so older logs still load.
    var reflection: String?
    /// 1–5, how well the block went.
    var rating: Int?

    var id: String { ref.key }
}

/// Saved study sessions, as JSON in Application Support (`sessions.json`).
@Observable
@MainActor
final class StudyLog {
    private(set) var sessions: [String: StudySession] = [:]
    @ObservationIgnored private let file: URL

    init(file: URL = Paths.sessionsFile) {
        self.file = file
        if let data = try? Data(contentsOf: file),
           let list = try? JSONDecoder.store.decode([StudySession].self, from: data) {
            sessions = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        }
    }

    func session(for event: EKEvent) -> StudySession? { sessions[BlockRef(event).key] }

    /// Records a checked-off task in the block. Returns false if it was already recorded.
    @discardableResult
    func recordCompleted(_ reminder: EKReminder, module: Module, in event: EKEvent, at date: Date = .now) -> Bool {
        var session = sessionFor(event)
        guard !session.completed.contains(where: { $0.reminderID == reminder.calendarItemIdentifier }) else { return false }
        session.completed.append(.init(reminderID: reminder.calendarItemIdentifier, title: reminder.title ?? "Untitled",
                                       moduleID: module.id, completedAt: date))
        session.completed.sort { $0.completedAt < $1.completedAt }
        store(session)
        return true
    }

    /// A task was reopened: it no longer counts for any block.
    func removeCompleted(reminderID: String) {
        for (key, var session) in sessions where session.completed.contains(where: { $0.reminderID == reminderID }) {
            session.completed.removeAll { $0.reminderID == reminderID }
            sessions[key] = session
        }
        save()
    }

    func setReflection(_ text: String, for event: EKEvent) {
        var session = sessionFor(event)
        guard session.reflection ?? "" != text else { return }
        session.reflection = text.isEmpty ? nil : text
        store(session)
    }

    func setRating(_ rating: Int?, for event: EKEvent) {
        var session = sessionFor(event)
        session.rating = rating
        store(session)
    }

    func recordPomodoro(in event: EKEvent, seconds: Double) {
        var session = sessionFor(event)
        session.pomodoros += 1
        session.focusSeconds += seconds
        store(session)
    }

    /// The session, created with the block's current details; title and times are refreshed.
    private func sessionFor(_ event: EKEvent) -> StudySession {
        let ref = BlockRef(event)
        var session = sessions[ref.key] ?? StudySession(ref: ref, title: "", start: event.startDate, end: event.endDate, moduleIDs: [])
        session.title = event.title ?? "Study Block"
        session.start = event.startDate
        session.end = event.endDate
        session.moduleIDs = event.moduleIDs
        return session
    }

    private func store(_ session: StudySession) {
        sessions[session.id] = session
        save()
    }

    private func save() {
        do {
            let list = sessions.values.sorted { $0.start < $1.start }
            try JSONEncoder.store.encode(list).write(to: file, options: .atomic)
        } catch {
            NSLog("DocStudy: could not save sessions: \(error)")
        }
    }
}
