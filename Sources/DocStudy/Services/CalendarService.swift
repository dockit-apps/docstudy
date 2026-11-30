import EventKit
import Foundation
import Observation
import SwiftUI

/// Wraps EventKit: calendar events, study blocks and one Reminders list per module.
///
/// Study blocks are ordinary calendar events carrying an `EventLink`
/// (`docstudy://link?kind=block&modules=<id>,<id>`), so they sync like any other event and
/// DocStudy recognises them on every device. Other events linked to modules use `kind=event`.
@Observable
@MainActor
final class CalendarService {
    enum Access: Equatable { case unknown, granted, denied }

    @ObservationIgnored let store = EKEventStore()
    private(set) var eventAccess: Access = .unknown
    private(set) var reminderAccess: Access = .unknown
    /// Bumped whenever the calendar database changes; views reload with `.task(id:)`.
    private(set) var revision = 0
    private(set) var lastError: String?

    /// Calendar for everything DocStudy creates (identifier); falls back to the system default calendar.
    var defaultCalendarID: String? {
        didSet { UserDefaults.standard.set(defaultCalendarID, forKey: "defaultCalendarID") }
    }

    /// Event calendars the user hides in DocStudy.
    var hiddenCalendarIDs: Set<String> {
        didSet { UserDefaults.standard.set(Array(hiddenCalendarIDs), forKey: "hiddenCalendarIDs"); revision += 1 }
    }

    @ObservationIgnored private var observer: NSObjectProtocol?
    /// Decides whether a study block counts (inside its modules' semester). Set by AppModel.
    @ObservationIgnored var blockFilter: (EKEvent) -> Bool = { _ in true }

    /// Hides study blocks that fall outside their semester; other events always pass.
    private func keep(_ event: EKEvent) -> Bool { !event.isStudyBlock || blockFilter(event) }

    init() {
        defaultCalendarID = UserDefaults.standard.string(forKey: "defaultCalendarID") ?? UserDefaults.standard.string(forKey: "studyCalendarID")
        hiddenCalendarIDs = Set(UserDefaults.standard.stringArray(forKey: "hiddenCalendarIDs") ?? [])
        refreshStatus()
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.revision += 1 }
        }
    }

    // MARK: Access

    func refreshStatus() {
        eventAccess = Self.access(EKEventStore.authorizationStatus(for: .event))
        reminderAccess = Self.access(EKEventStore.authorizationStatus(for: .reminder))
    }

    private static func access(_ status: EKAuthorizationStatus) -> Access {
        switch status {
        case .fullAccess: .granted
        case .notDetermined: .unknown
        default: .denied
        }
    }

    func requestAccess() async {
        if eventAccess == .unknown { _ = try? await store.requestFullAccessToEvents() }
        if reminderAccess == .unknown { _ = try? await store.requestFullAccessToReminders() }
        refreshStatus()
        store.refreshSourcesIfNecessary()
        revision += 1
    }

    static func openPrivacySettings(reminders: Bool) {
        let anchor = reminders ? "Privacy_Reminders" : "Privacy_Calendars"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Calendars

    var eventCalendars: [EKCalendar] {
        guard eventAccess == .granted else { return [] }
        return store.calendars(for: .event).sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    var writableCalendars: [EKCalendar] { eventCalendars.filter(\.allowsContentModifications) }

    /// The calendar from Settings; used for every study block and event created in DocStudy.
    var defaultCalendar: EKCalendar? {
        if let id = defaultCalendarID, let calendar = store.calendar(withIdentifier: id), calendar.allowsContentModifications {
            return calendar
        }
        return store.defaultCalendarForNewEvents
    }

    private var visibleCalendars: [EKCalendar] { eventCalendars.filter { !hiddenCalendarIDs.contains($0.calendarIdentifier) } }

    // MARK: Events

    func events(from start: Date, to end: Date) -> [EKEvent] {
        guard eventAccess == .granted else { return [] }
        let calendars = visibleCalendars
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        return store.events(matching: predicate).filter(keep).sorted { $0.startDate < $1.startDate }
    }

    func events(on day: Date) -> [EKEvent] {
        let start = Calendar.current.startOfDay(for: day)
        return events(from: start, to: Calendar.current.date(byAdding: .day, value: 1, to: start)!)
    }

    /// Events and study blocks tagged with a module, searched in all calendars (hidden ones too).
    func events(for module: Module, from start: Date, to end: Date) -> [EKEvent] {
        guard eventAccess == .granted else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate)
            .filter { $0.moduleIDs.contains(module.id) && keep($0) }
            .sorted { $0.startDate < $1.startDate }
    }

    func studyBlocks(from start: Date, to end: Date) -> [EKEvent] {
        guard eventAccess == .granted else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate).filter { $0.isStudyBlock && blockFilter($0) }.sorted { $0.startDate < $1.startDate }
    }

    /// The timed study block running now, else the next timed one today, else today's all-day block.
    func currentOrNextBlock() -> EKEvent? {
        let now = Date()
        let endOfDay = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))!
        let blocks = studyBlocks(from: now.addingTimeInterval(-12 * 3600), to: endOfDay).filter { $0.endDate > now }
        return blocks.first { !$0.isAllDay } ?? blocks.first
    }

    func event(withIdentifier id: String) -> EKEvent? { store.event(withIdentifier: id) }

    /// The exact occurrence a `BlockRef` points at. `event(withIdentifier:)` alone returns the
    /// first occurrence of a repeating event, which is the wrong date for every later one.
    func event(_ ref: BlockRef) -> EKEvent? {
        guard eventAccess == .granted else { return nil }
        let cal = Calendar.current
        let predicate = store.predicateForEvents(withStart: cal.date(byAdding: .day, value: -14, to: ref.occurrence)!,
                                                 end: cal.date(byAdding: .day, value: 14, to: ref.occurrence)!, calendars: nil)
        if let match = store.events(matching: predicate).first(where: { $0.eventIdentifier == ref.id && ($0.occurrenceDate ?? $0.startDate) == ref.occurrence }) {
            return match
        }
        // A single event that was moved has a new occurrence date; its identifier is enough.
        guard let event = store.event(withIdentifier: ref.id), !event.hasRecurrenceRules else { return nil }
        return event
    }

    func save(_ event: EKEvent, span: EKSpan = .thisEvent) -> Bool {
        do {
            try store.save(event, span: span, commit: true)
            revision += 1
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// Links an existing event without touching its times. A repeating event is linked as a
    /// whole series, from its first occurrence, so the series isn't split.
    @discardableResult
    func link(_ event: EKEvent, as link: EventLink) -> Bool {
        let repeating = event.hasRecurrenceRules
        let target = repeating ? (store.calendarItem(withIdentifier: event.calendarItemIdentifier) as? EKEvent ?? event) : event
        target.setLink(link)
        return save(target, span: repeating ? .futureEvents : .thisEvent)
    }

    func delete(_ event: EKEvent, span: EKSpan = .thisEvent) {
        do {
            try store.remove(event, span: span, commit: true)
            revision += 1
        } catch {
            lastError = error.localizedDescription
        }
    }

    func newEvent() -> EKEvent { EKEvent(eventStore: store) }

    func clearError() { lastError = nil }

    // MARK: Reminders

    /// The module's Reminders list, created ("DocStudy · <name>") the first time it's needed.
    func reminderList(for module: Module, create: Bool, modules: ModuleStore) -> EKCalendar? {
        guard reminderAccess == .granted else { return nil }
        if let id = module.reminderListID, let list = store.calendar(withIdentifier: id) { return list }
        guard create else { return nil }
        let list = EKCalendar(for: .reminder, eventStore: store)
        list.title = Self.listTitle(for: module)
        list.cgColor = NSColor(ThemeColors.swatch(module.color.swatch)).cgColor
        list.source = store.defaultCalendarForNewReminders()?.source
            ?? store.sources.first { $0.sourceType == .calDAV || $0.sourceType == .local }
        do {
            try store.saveCalendar(list, commit: true)
        } catch {
            lastError = "Could not create a Reminders list: \(error.localizedDescription)"
            return nil
        }
        var updated = module
        updated.reminderListID = list.calendarIdentifier
        modules.update(updated)
        return list
    }

    /// Keeps the Reminders list title and color in step with the module.
    func syncList(for module: Module) {
        guard let id = module.reminderListID, let list = store.calendar(withIdentifier: id) else { return }
        let title = Self.listTitle(for: module)
        guard list.title != title else { return }
        list.title = title
        try? store.saveCalendar(list, commit: true)
    }

    static func listTitle(for module: Module) -> String { "DocStudy · \(module.name)" }

    func reminders(in lists: [EKCalendar], includeCompleted: Bool) async -> [EKReminder] {
        guard reminderAccess == .granted, !lists.isEmpty else { return [] }
        let predicate = includeCompleted
            ? store.predicateForReminders(in: lists)
            : store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: lists)
        let box: ReminderBox = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { continuation.resume(returning: ReminderBox(items: $0 ?? [])) }
        }
        return box.items.sorted(by: Self.taskOrder)
    }

    /// Open reminders of every module, each paired with its module.
    func openTasks(modules: [Module]) async -> [ModuleTask] {
        guard reminderAccess == .granted else { return [] }
        var listToModule: [String: Module] = [:]
        var lists: [EKCalendar] = []
        for module in modules {
            if let id = module.reminderListID, let list = store.calendar(withIdentifier: id) {
                lists.append(list)
                listToModule[id] = module
            }
        }
        return await reminders(in: lists, includeCompleted: false).compactMap { reminder in
            listToModule[reminder.calendar.calendarIdentifier].map { ModuleTask(reminder: reminder, module: $0) }
        }
    }

    func newReminder(in list: EKCalendar) -> EKReminder {
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = list
        return reminder
    }

    func save(_ reminder: EKReminder) {
        do {
            try store.save(reminder, commit: true)
            revision += 1
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Prefer `AppModel.toggle(_:module:)`, which also records the task in the running study block.
    func toggle(_ reminder: EKReminder) {
        reminder.isCompleted.toggle()
        save(reminder)
    }

    func delete(_ reminder: EKReminder) {
        do {
            try store.remove(reminder, commit: true)
            revision += 1
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Overdue and dated first (earliest due), then by priority, then undated by creation.
    nonisolated static func taskOrder(_ a: EKReminder, _ b: EKReminder) -> Bool {
        let da = a.dueDate, db = b.dueDate
        switch (da, db) {
        case let (x?, y?) where x != y: return x < y
        case (_?, nil): return true
        case (nil, _?): return false
        default: break
        }
        let pa = a.priority == 0 ? 10 : a.priority, pb = b.priority == 0 ? 10 : b.priority
        if pa != pb { return pa < pb }
        return (a.creationDate ?? .distantPast) < (b.creationDate ?? .distantPast)
    }
}

/// EKReminder isn't Sendable; this carries the fetch result across the callback.
private struct ReminderBox: @unchecked Sendable { let items: [EKReminder] }

struct ModuleTask: Identifiable {
    let reminder: EKReminder
    let module: Module
    var id: String { reminder.calendarItemIdentifier }
}

extension EKReminder {
    var dueDate: Date? { dueDateComponents.flatMap { Calendar.current.date(from: $0) } }
    var dueHasTime: Bool { dueDateComponents?.hour != nil }

    var isOverdue: Bool {
        guard !isCompleted, let due = dueDate else { return false }
        return dueHasTime ? due < .now : due < Calendar.current.startOfDay(for: .now)
    }

    func setDue(_ date: Date?, withTime: Bool) {
        guard let date else {
            dueDateComponents = nil
            alarms?.forEach(removeAlarm)
            return
        }
        let units: Set<Calendar.Component> = withTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day]
        dueDateComponents = Calendar.current.dateComponents(units, from: date)
        alarms?.forEach(removeAlarm)
        if withTime { addAlarm(EKAlarm(absoluteDate: date)) }
    }
}

/// Which modules an event belongs to and whether it is a study block.
///
/// Written as the last line of the event's notes (`DocStudy: docstudy://link?...`), which every
/// server keeps, and also to the URL field. The notes line is read first.
struct EventLink: Equatable {
    var moduleIDs: [UUID]
    var isBlock: Bool

    static let notesPrefix = "DocStudy: "

    var url: URL {
        var components = URLComponents()
        components.scheme = "docstudy"
        components.host = "link"
        components.queryItems = [
            URLQueryItem(name: "kind", value: isBlock ? "block" : "event"),
            // "_" rather than ",": Google keeps only the part before the first comma in the URL field.
            URLQueryItem(name: "modules", value: moduleIDs.map(\.uuidString).joined(separator: "_")),
        ]
        return components.url!
    }

    init(moduleIDs: [UUID], isBlock: Bool) {
        self.moduleIDs = moduleIDs
        self.isBlock = isBlock
    }

    init?(url: URL?) {
        guard let url, url.scheme == "docstudy", url.host == "link",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        let ids = (items.first { $0.name == "modules" }?.value ?? "")
            .split(whereSeparator: { $0 == "," || $0 == "_" }).compactMap { UUID(uuidString: String($0)) }
        guard !ids.isEmpty else { return nil }
        moduleIDs = ids
        isBlock = items.first { $0.name == "kind" }?.value == "block"
    }

    init?(notes: String?) {
        guard let line = notes?.components(separatedBy: .newlines).last(where: { $0.hasPrefix(Self.notesPrefix) }) else { return nil }
        self.init(url: URL(string: String(line.dropFirst(Self.notesPrefix.count)).trimmingCharacters(in: .whitespaces)))
    }
}

extension EKEvent {
    /// The notes line wins: Google calendars keep notes intact but may cut the URL field short.
    var link: EventLink? { EventLink(notes: notes) ?? EventLink(url: url) }
    var isStudyBlock: Bool { link?.isBlock ?? false }
    var moduleIDs: [UUID] { link?.moduleIDs ?? [] }
    var moduleID: UUID? { moduleIDs.first }

    /// The notes without DocStudy's link line.
    var userNotes: String {
        (notes ?? "").components(separatedBy: "\n")
            .filter { !$0.hasPrefix(EventLink.notesPrefix) }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Sets or removes the link in both the URL field and the notes, keeping the user's notes.
    func setLink(_ link: EventLink?, userNotes: String? = nil) {
        let text = (userNotes ?? self.userNotes).trimmingCharacters(in: .whitespacesAndNewlines)
        if let link {
            // Keep a foreign link (e.g. a Zoom URL) in the notes before the URL field is reused.
            var body = text
            if let old = url, old.scheme != "docstudy", !body.contains(old.absoluteString) {
                body += (body.isEmpty ? "" : "\n\n") + "Link: \(old.absoluteString)"
            }
            url = link.url
            notes = body + (body.isEmpty ? "" : "\n\n") + EventLink.notesPrefix + link.url.absoluteString
        } else {
            if url?.scheme == "docstudy" { url = nil }
            notes = text.isEmpty ? nil : text
        }
    }

    var calendarColor: Color { calendar.map { Color(cgColor: $0.cgColor) } ?? .gray }

    var isNow: Bool { startDate <= .now && endDate > .now }

    /// Planned minutes; an all-day block has no fixed length and counts as 0.
    var plannedMinutes: Double { isAllDay ? 0 : endDate.timeIntervalSince(startDate) / 60 }
}
