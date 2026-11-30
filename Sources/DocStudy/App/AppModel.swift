import EventKit
import Foundation
import Observation
import SwiftUI

/// Root state: modules, calendar access, navigation and open sheets.
@Observable
@MainActor
final class AppModel {
    enum Route: Hashable {
        case dashboard
        case calendar
        case board
        case blocks
        case semesters
        case grades
        case module(UUID)
        case block(BlockRef)   // one occurrence of a study block
    }

    enum DashboardTab: String, CaseIterable, Identifiable {
        case today = "Today", week = "Week", tasks = "Tasks", modules = "Modules"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .today: "sun.max"
            case .week: "calendar.day.timeline.left"
            case .tasks: "checklist"
            case .modules: "square.grid.2x2"
            }
        }
    }

    enum ModuleTab: String, CaseIterable, Identifiable {
        case files = "Files", tasks = "Tasks", blocks = "Study Blocks", grades = "Grades"
        var id: String { rawValue }
    }

    /// What the module/event editors are showing.
    enum Sheet: Identifiable {
        case newModule
        case newSemester
        case editSemester(UUID)
        case importCalendar
        case editModule(UUID)
        case event(EventDraft)
        case reminder(ReminderDraft)

        var id: String {
            switch self {
            case .newModule: "newModule"
            case .importCalendar: "importCalendar"
            case .newSemester: "newSemester"
            case .editSemester(let id): "semester-\(id)"
            case .editModule(let id): "edit-\(id)"
            case .event(let draft): "event-\(draft.id)"
            case .reminder(let draft): "reminder-\(draft.id)"
            }
        }
    }

    let modules = ModuleStore()
    let semesters = SemesterStore()
    let calendar = CalendarService()
    let studyLog = StudyLog()
    let pomodoro = PomodoroTimer()
    /// Socket for Claude (via `docstudy-mcp`); started once.
    @ObservationIgnored private var agentServer: AgentServer?
    @ObservationIgnored private lazy var agentAPI = AgentAPI(app: self)
    var route: Route = .dashboard
    var dashboardTab: DashboardTab = .today
    var moduleTab: ModuleTab = .files
    var sheet: Sheet?
    @ObservationIgnored private var browsers: [UUID: FileBrowser] = [:]

    /// The semester the app shows; nil shows all active semesters.
    var selectedSemesterID: UUID? {
        didSet { UserDefaults.standard.set(selectedSemesterID?.uuidString, forKey: "selectedSemesterID") }
    }

    init() {
        selectedSemesterID = UserDefaults.standard.string(forKey: "selectedSemesterID").flatMap(UUID.init(uuidString:))
        if semesters.semester(id: selectedSemesterID)?.isArchived ?? (selectedSemesterID != nil) {
            selectedSemesterID = nil
        }
        // Study blocks only count while their modules' semester runs.
        calendar.blockFilter = { [weak self] event in self?.isInSemester(event) ?? true }
        // Claude can reach the app as soon as it's launched, before any window loads.
        let api = agentAPI
        let server = AgentServer { tool, args in await api.handle(tool, args) }
        server.start()
        agentServer = server
    }

    var selectedSemester: Semester? { semesters.semester(id: selectedSemesterID) }

    /// Modules shown in the app: not archived, in the selected semester (or without one),
    /// and not in an archived semester.
    var activeModules: [Module] {
        modules.modules.filter { module in
            guard !module.isArchived else { return false }
            guard let semesterID = module.semesterID else { return true }
            if semesters.semester(id: semesterID)?.isArchived == true { return false }
            return selectedSemesterID == nil || semesterID == selectedSemesterID
        }
    }

    var archivedModules: [Module] {
        modules.modules.filter { $0.isArchived || semesters.semester(id: $0.semesterID)?.isArchived == true }
    }

    /// A study block counts if it falls inside the semester of at least one of its modules
    /// (modules without a semester accept any date).
    func isInSemester(_ event: EKEvent) -> Bool {
        let blockModules = event.moduleIDs.compactMap(modules.module(id:))
        guard !blockModules.isEmpty else { return true }
        let start: Date = event.startDate
        return blockModules.contains { module in
            guard let semester = semesters.semester(id: module.semesterID) else { return true }
            return semester.contains(start)
        }
    }

    /// The semester new things go into: the selected one, else the one running today.
    var defaultSemester: Semester? {
        selectedSemester ?? semesters.active.first(where: \.isCurrent) ?? semesters.active.first
    }

    func setArchived(_ archived: Bool, module id: UUID) {
        guard var module = modules.module(id: id) else { return }
        module.isArchived = archived
        modules.update(module)
        if archived, case .module(id) = route { route = .dashboard }
    }

    func setArchived(_ archived: Bool, semester id: UUID) {
        guard var semester = semesters.semester(id: id) else { return }
        semester.isArchived = archived
        semesters.update(semester)
        if archived && selectedSemesterID == id { selectedSemesterID = nil }
        if archived, let current = currentModule, current.semesterID == id { route = .dashboard }
    }

    func start() async {
        pomodoro.onFocusFinished = { [weak self] ref, seconds in
            guard let self, let event = self.calendar.event(ref) else { return }
            self.studyLog.recordPomodoro(in: event, seconds: seconds)
        }
        await calendar.requestAccess()
        // First launch: offer to build modules from the study entries already in the calendar.
        // Debug aid: `DocStudy --dump-events <title> <out.txt>` lists every occurrence with its raw link fields.
        if let index = CommandLine.arguments.firstIndex(of: "--dump-events"), index + 2 < CommandLine.arguments.count {
            let title = CommandLine.arguments[index + 1]
            let cal = Calendar.current
            let events = calendar.store.events(matching: calendar.store.predicateForEvents(
                withStart: cal.date(byAdding: .day, value: -14, to: .now)!, end: cal.date(byAdding: .month, value: 2, to: .now)!, calendars: nil))
                .filter { $0.title == title }
            let names: (UUID) -> String = { self.modules.module(id: $0)?.name ?? $0.uuidString }
            let lines = events.map { e -> String in
                let urlLink = EventLink(url: e.url)?.moduleIDs.map(names).joined(separator: "+") ?? "-"
                let notesLink = EventLink(notes: e.notes)?.moduleIDs.map(names).joined(separator: "+") ?? "-"
                return "\(e.startDate.formatted()) id=\(e.eventIdentifier.suffix(12)) item=\(e.calendarItemIdentifier.suffix(8)) rec=\(e.hasRecurrenceRules) detached=\(e.isDetached) occ=\(e.occurrenceDate?.formatted() ?? "-") url=[\(urlLink)] notes=[\(notesLink)] rawURL=\(e.url?.absoluteString.prefix(40) ?? "nil")"
            }
            try? lines.joined(separator: "\n").write(toFile: CommandLine.arguments[index + 2], atomically: true, encoding: .utf8)
            NSApplication.shared.terminate(nil)
            return
        }
        if let index = CommandLine.arguments.firstIndex(of: "--dump-calendar"), index + 1 < CommandLine.arguments.count {
            dumpCalendar(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
            NSApplication.shared.terminate(nil)
            return
        }
        // Offer to link the calendar once: when there are no modules yet, or when existing
        // entries name a module but aren't linked.
        let key = "offeredCalendarImport-v2"
        guard calendar.eventAccess == .granted, !UserDefaults.standard.bool(forKey: key) else { return }
        let matches = ImportCandidate.scan(events: importWindowEvents(), modules: activeModules).filter(\.selected)
        if modules.modules.isEmpty || !matches.isEmpty {
            UserDefaults.standard.set(true, forKey: key)
            sheet = .importCalendar
        }
    }

    private func importWindowEvents() -> [EKEvent] {
        let cal = Calendar.current
        return calendar.events(from: cal.date(byAdding: .day, value: -28, to: .now)!, to: cal.date(byAdding: .month, value: 6, to: .now)!)
            .filter { !$0.isAllDay }
    }

    /// Debug aid: `DocStudy --dump-calendar out.txt` writes what the calendar setup would find.
    private func dumpCalendar(to url: URL) {
        var lines = ["event access: \(calendar.eventAccess), reminder access: \(calendar.reminderAccess)",
                     "default calendar: \(calendar.defaultCalendar?.title ?? "-")",
                     "modules: \(modules.modules.map(\.name).joined(separator: ", "))", ""]
        for c in calendar.eventCalendars {
            lines.append("calendar: \(c.title) | \(c.source.title) | writable: \(c.allowsContentModifications)")
        }
        lines.append("")
        let linked = importWindowEvents().filter { $0.moduleID != nil }
        lines.append("already linked: \(linked.count) (\(linked.filter(\.isStudyBlock).count) study blocks)")
        for candidate in ImportCandidate.scan(events: importWindowEvents(), modules: modules.modules).prefix(80) {
            lines.append("\(candidate.selected ? "[x]" : "[ ]") \(candidate.events.count)x \(candidate.title) -> \(candidate.moduleName)"
                         + " | \(candidate.calendar?.title ?? "") | \(candidate.pattern)")
        }
        try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    func browser(for module: Module) -> FileBrowser {
        if let browser = browsers[module.id] { return browser }
        let browser = FileBrowser(moduleID: module.id)
        browsers[module.id] = browser
        return browser
    }

    func open(_ module: Module, tab: ModuleTab? = nil) {
        if let tab { moduleTab = tab }
        route = .module(module.id)
    }

    func openBlock(_ event: EKEvent) { route = .block(BlockRef(event)) }

    /// The study block whose view is open, if any.
    var openBlockEvent: EKEvent? {
        if case .block(let ref) = route { return calendar.event(ref) }
        return nil
    }

    /// Checks a task off (or reopens it). A task checked off from an open study block, or while
    /// a study block of its module is running, is saved in that block's session.
    func toggle(_ reminder: EKReminder, module: Module) {
        let completing = !reminder.isCompleted
        calendar.toggle(reminder)
        if completing {
            if let block = blockForCompletion(of: module) { studyLog.recordCompleted(reminder, module: module, in: block) }
        } else {
            studyLog.removeCompleted(reminderID: reminder.calendarItemIdentifier)
        }
    }

    private func blockForCompletion(of module: Module) -> EKEvent? {
        // A finished block is read-only: nothing new is added to its log.
        if let open = openBlockEvent, open.endDate > .now, open.moduleIDs.contains(module.id) { return open }
        let now = Date()
        // A timed block wins over an all-day block of the same module.
        let running = calendar.studyBlocks(from: now.addingTimeInterval(-12 * 3600), to: now.addingTimeInterval(60))
            .filter { $0.isNow && $0.moduleIDs.contains(module.id) }
        return running.first { !$0.isAllDay } ?? running.first
    }

    /// The event's first module (its color and title in lists).
    func module(for event: EKEvent) -> Module? { modules(for: event).first }

    /// All modules a (multi-module) study block or event belongs to.
    func modules(for event: EKEvent) -> [Module] { event.moduleIDs.compactMap(modules.module(id:)) }

    /// Reorders the visible modules; hidden ones keep their place.
    func moveActiveModules(from source: IndexSet, to destination: Int) {
        var visible = activeModules
        visible.move(fromOffsets: source, toOffset: destination)
        let visibleIDs = Set(visible.map(\.id))
        var queue = visible[...]
        let reordered = modules.modules.map { module in
            visibleIDs.contains(module.id) ? queue.popFirst()! : module
        }
        modules.replaceAll(reordered)
    }

    func deleteModule(id: UUID) {
        if case .module(id) = route { route = .dashboard }
        browsers[id] = nil
        modules.delete(id: id)
    }

    // MARK: Sheets

    func newStudyBlock(module: Module? = nil, day: Date? = nil) {
        sheet = .event(EventDraft.studyBlock(module: module ?? currentModule, day: day, calendar: calendar))
    }

    func newEvent(module: Module? = nil, day: Date? = nil) {
        sheet = .event(EventDraft.event(module: module, day: day, calendar: calendar))
    }

    func edit(_ event: EKEvent) { sheet = .event(EventDraft(editing: event)) }

    func newReminder(module: Module? = nil) {
        guard let module = module ?? currentModule ?? activeModules.first else { sheet = .newModule; return }
        sheet = .reminder(ReminderDraft(moduleID: module.id))
    }

    func edit(_ reminder: EKReminder, module: Module) { sheet = .reminder(ReminderDraft(editing: reminder, moduleID: module.id)) }

    var currentModule: Module? {
        if case .module(let id) = route { return modules.module(id: id) }
        if let event = openBlockEvent { return module(for: event) }
        return nil
    }
}

/// Editable copy of an event or study block, applied to EventKit on save.
struct EventDraft: Identifiable {
    let id = UUID()
    var existingID: String?
    /// Which occurrence of a repeating event is being edited.
    var occurrence: Date?
    var title = ""
    var isStudyBlock = false
    /// Modules of the block or event; a study block can cover several.
    var moduleIDs: [UUID] = []
    var calendarID: String?
    var isAllDay = false
    var start: Date
    var end: Date
    var location = ""
    var notes = ""
    var isRecurring = false
    var repeatWeekly = false
    var repeatUntil: Date

    init(start: Date, end: Date) {
        self.start = start
        self.end = end
        repeatUntil = Calendar.current.date(byAdding: .month, value: 3, to: start) ?? start
    }

    init(editing event: EKEvent) {
        self.init(start: event.startDate, end: event.endDate)
        existingID = event.eventIdentifier
        occurrence = event.occurrenceDate ?? event.startDate
        title = event.title ?? ""
        isStudyBlock = event.isStudyBlock
        moduleIDs = event.moduleIDs
        calendarID = event.calendar?.calendarIdentifier
        isAllDay = event.isAllDay
        location = event.location ?? ""
        notes = event.userNotes
        isRecurring = event.hasRecurrenceRules
    }

    @MainActor
    static func studyBlock(module: Module?, day: Date?, calendar: CalendarService) -> EventDraft {
        let start = nextSlot(on: day)
        var draft = EventDraft(start: start, end: start.addingTimeInterval(90 * 60))
        draft.isStudyBlock = true
        draft.moduleIDs = module.map { [$0.id] } ?? []
        draft.calendarID = calendar.defaultCalendar?.calendarIdentifier
        return draft
    }

    @MainActor
    static func event(module: Module?, day: Date?, calendar: CalendarService) -> EventDraft {
        let start = nextSlot(on: day)
        var draft = EventDraft(start: start, end: start.addingTimeInterval(3600))
        draft.moduleIDs = module.map { [$0.id] } ?? []
        draft.calendarID = calendar.defaultCalendar?.calendarIdentifier
        return draft
    }

    /// The next full hour today, or 09:00 on another day.
    private static func nextSlot(on day: Date?) -> Date {
        let cal = Calendar.current
        if let day, !cal.isDateInToday(day) {
            return cal.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
        }
        let next = cal.date(byAdding: .hour, value: 1, to: .now)!
        return cal.date(bySetting: .minute, value: 0, of: next) ?? next
    }
}

/// Editable copy of a reminder.
struct ReminderDraft: Identifiable {
    let id = UUID()
    var existingID: String?
    var moduleID: UUID
    var title = ""
    var notes = ""
    var hasDue = false
    var dueHasTime = false
    var due = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: .now) ?? .now
    /// EventKit priority: 0 none, 1 high, 5 medium, 9 low.
    var priority = 0

    init(moduleID: UUID) { self.moduleID = moduleID }

    init(editing reminder: EKReminder, moduleID: UUID) {
        self.moduleID = moduleID
        existingID = reminder.calendarItemIdentifier
        title = reminder.title ?? ""
        notes = reminder.notes ?? ""
        if let date = reminder.dueDate {
            hasDue = true
            due = date
            dueHasTime = reminder.dueHasTime
        }
        priority = reminder.priority
    }
}
