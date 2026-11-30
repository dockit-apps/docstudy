import EventKit
import Foundation

/// The tools Claude can use through `docstudy-mcp`. Each takes JSON arguments and answers with
/// JSON text. They work on the same stores as the app, so changes show up in the window at once.
@MainActor
final class AgentAPI {
    private unowned let app: AppModel

    init(app: AppModel) { self.app = app }

    func handle(_ tool: String, _ args: [String: Any]) async -> (ok: Bool, text: String) {
        do {
            let result: Any
            switch tool {
            case "get_overview": result = try await overview()
            case "list_semesters": result = semesters()
            case "list_modules": result = await modules(includeArchived: bool(args, "include_archived") ?? false)
            case "list_tasks": result = try await tasks(args)
            case "add_task": result = try addTask(args)
            case "complete_task": result = try completeTask(args)
            case "list_study_blocks": result = try studyBlocks(args)
            case "get_study_block": result = try await studyBlock(args)
            case "create_study_block": result = try createStudyBlock(args)
            case "list_events": result = try events(args)
            case "list_grades": result = try grades(args)
            case "add_grade": result = try addGrade(args)
            case "update_grade": result = try updateGrade(args)
            default: throw AgentError("Unknown tool \(tool)")
            }
            return (true, json(result))
        } catch let error as AgentError {
            return (false, error.message)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    // MARK: Overview

    private func overview() async throws -> [String: Any] {
        let cal = Calendar.current
        let now = Date()
        let tasks = await app.calendar.openTasks(modules: app.activeModules)
        let endOfToday = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!
        let inAWeek = cal.date(byAdding: .day, value: 7, to: endOfToday)!
        var result: [String: Any] = [
            "now": stamp(now),
            "semester": app.selectedSemester.map(semesterInfo) ?? "all semesters",
            "today": app.calendar.events(on: now).map(eventInfo),
            "overdue_tasks": tasks.filter(\.reminder.isOverdue).map(taskInfo),
            "due_today": tasks.filter { !$0.reminder.isOverdue && ($0.reminder.dueDate.map { $0 < endOfToday } ?? false) }.map(taskInfo),
            "due_next_7_days": tasks.filter { ($0.reminder.dueDate.map { $0 >= endOfToday && $0 < inAWeek } ?? false) }.map(taskInfo),
            "open_tasks_total": tasks.count,
        ]
        if let block = app.calendar.currentOrNextBlock() {
            var info = eventInfo(block)
            info["running_now"] = block.isNow
            info["up_next"] = tasks.filter { block.moduleIDs.contains($0.module.id) }.prefix(5).map(taskInfo)
            result["current_or_next_study_block"] = info
        }
        return result
    }

    // MARK: Semesters & modules

    private func semesters() -> [[String: Any]] {
        app.semesters.sorted.map { semester in
            var info = semesterInfo(semester)
            info["modules"] = app.modules.modules.filter { $0.semesterID == semester.id }.map(\.name)
            return info
        }
    }

    private func semesterInfo(_ s: Semester) -> [String: Any] {
        ["id": s.id.uuidString, "name": s.name, "first_day": day(s.start), "last_day": day(s.end),
         "current": s.isCurrent, "archived": s.isArchived, "shown_in_app": app.selectedSemesterID == s.id]
    }

    private func modules(includeArchived: Bool) async -> [[String: Any]] {
        let list = includeArchived ? app.modules.modules : app.activeModules
        let open = await app.calendar.openTasks(modules: list)
        return list.map { module in
            var info = moduleInfo(module)
            info["open_tasks"] = open.filter { $0.module.id == module.id }.count
            info["folders"] = module.folders
            if let average = module.currentAverage { info["average_so_far"] = round2(average) }
            if let final = module.finalGrade { info["final_grade"] = round2(final) }
            return info
        }
    }

    private func moduleInfo(_ m: Module) -> [String: Any] {
        var info: [String: Any] = ["id": m.id.uuidString, "name": m.name, "pass_fail": m.isPassFail, "archived": m.isArchived]
        if !m.code.isEmpty { info["code"] = m.code }
        if let credits = m.credits { info["ects"] = credits }
        if let semester = app.semesters.semester(id: m.semesterID) { info["semester"] = semester.name }
        return info
    }

    /// Finds a module by id, name or code (case-insensitive), then by a unique partial name.
    private func module(_ query: String) throws -> Module {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let candidates = app.modules.modules.filter { !$0.isArchived }
        if let exact = candidates.first(where: { $0.id.uuidString.lowercased() == q || $0.name.lowercased() == q || (!$0.code.isEmpty && $0.code.lowercased() == q) }) {
            return exact
        }
        let partial = candidates.filter { $0.name.lowercased().contains(q) || $0.code.lowercased().contains(q) }
        if partial.count == 1 { return partial[0] }
        let names = candidates.map(\.name).joined(separator: ", ")
        throw AgentError(partial.isEmpty ? "No module \"\(query)\". Modules: \(names)" : "\"\(query)\" matches several modules: \(partial.map(\.name).joined(separator: ", "))")
    }

    // MARK: Tasks

    private func tasks(_ args: [String: Any]) async throws -> [[String: Any]] {
        let list = try string(args, "module").map { [try module($0)] } ?? app.activeModules
        let includeCompleted = bool(args, "include_completed") ?? false
        let limit = Int(double(args, "limit") ?? 100)
        var result: [ModuleTask] = []
        for module in list {
            guard let reminderList = app.calendar.reminderList(for: module, create: false, modules: app.modules) else { continue }
            let reminders = await app.calendar.reminders(in: [reminderList], includeCompleted: includeCompleted)
            result += reminders.map { ModuleTask(reminder: $0, module: module) }
        }
        result.sort { CalendarService.taskOrder($0.reminder, $1.reminder) }
        return result.prefix(limit).map(taskInfo)
    }

    private func taskInfo(_ task: ModuleTask) -> [String: Any] {
        let r = task.reminder
        var info: [String: Any] = ["id": r.calendarItemIdentifier, "title": r.title ?? "", "module": task.module.name, "done": r.isCompleted]
        if let due = r.dueDate { info["due"] = r.dueHasTime ? stamp(due) : day(due) }
        if r.isOverdue { info["overdue"] = true }
        if r.priority > 0 { info["priority"] = r.priority < 5 ? "high" : r.priority == 5 ? "medium" : "low" }
        if let notes = r.notes, !notes.isEmpty { info["notes"] = notes }
        return info
    }

    private func addTask(_ args: [String: Any]) throws -> [String: Any] {
        let module = try module(try required(args, "module"))
        let title = try required(args, "title")
        guard let list = app.calendar.reminderList(for: module, create: true, modules: app.modules) else {
            throw AgentError("No access to Reminders")
        }
        let reminder = app.calendar.newReminder(in: list)
        reminder.title = title
        reminder.notes = string(args, "notes")
        if let due = string(args, "due") {
            let (date, hasTime) = try parseDate(due)
            reminder.setDue(date, withTime: hasTime)
        }
        switch string(args, "priority")?.lowercased() {
        case "high": reminder.priority = 1
        case "medium": reminder.priority = 5
        case "low": reminder.priority = 9
        default: break
        }
        app.calendar.save(reminder)
        return taskInfo(ModuleTask(reminder: reminder, module: module))
    }

    private func completeTask(_ args: [String: Any]) throws -> [String: Any] {
        let id = try required(args, "task_id")
        guard let reminder = app.calendar.store.calendarItem(withIdentifier: id) as? EKReminder else {
            throw AgentError("No task with id \(id)")
        }
        guard let module = app.modules.modules.first(where: { $0.reminderListID == reminder.calendar.calendarIdentifier }) else {
            throw AgentError("That task isn't in a DocStudy module")
        }
        let done = bool(args, "done") ?? true
        // Through the app, so a task checked off during a study block is logged there.
        if reminder.isCompleted != done { app.toggle(reminder, module: module) }
        return taskInfo(ModuleTask(reminder: reminder, module: module))
    }

    // MARK: Study blocks & events

    private func studyBlocks(_ args: [String: Any]) throws -> [[String: Any]] {
        let cal = Calendar.current
        let from = try string(args, "from").map { try parseDate($0).date } ?? cal.startOfDay(for: .now)
        let to = try string(args, "to").map { try parseDate($0).date } ?? cal.date(byAdding: .day, value: 14, to: from)!
        let filter = try string(args, "module").map { try module($0) }
        return app.calendar.studyBlocks(from: from, to: max(to, from))
            .filter { filter == nil || $0.moduleIDs.contains(filter!.id) }
            .map(eventInfo)
    }

    private func events(_ args: [String: Any]) throws -> [[String: Any]] {
        let cal = Calendar.current
        let from = try string(args, "from").map { try parseDate($0).date } ?? cal.startOfDay(for: .now)
        let to = try string(args, "to").map { try parseDate($0).date } ?? cal.date(byAdding: .day, value: 7, to: from)!
        return app.calendar.events(from: from, to: max(to, from)).map(eventInfo)
    }

    private func eventInfo(_ e: EKEvent) -> [String: Any] {
        var info: [String: Any] = [
            "title": e.title ?? "", "start": e.isAllDay ? day(e.startDate) : stamp(e.startDate), "end": e.isAllDay ? day(e.endDate) : stamp(e.endDate),
            "all_day": e.isAllDay, "study_block": e.isStudyBlock, "calendar": e.calendar?.title ?? "",
        ]
        let modules = app.modules(for: e)
        if !modules.isEmpty { info["modules"] = modules.map(\.name) }
        if e.isStudyBlock {
            info["id"] = BlockRef(e).key
            if let session = app.studyLog.session(for: e) {
                if !session.completed.isEmpty { info["tasks_done"] = session.completed.map(\.title) }
                if session.pomodoros > 0 { info["pomodoros"] = session.pomodoros }
            }
        }
        if !e.userNotes.isEmpty { info["notes"] = e.userNotes }
        if let location = e.location, !location.isEmpty { info["location"] = location }
        if e.hasRecurrenceRules { info["repeats"] = true }
        return info
    }

    private func studyBlock(_ args: [String: Any]) async throws -> [String: Any] {
        let key = try required(args, "block_id")
        guard let separator = key.lastIndex(of: "|"), let seconds = Double(key[key.index(after: separator)...]),
              let event = app.calendar.event(BlockRef(id: String(key[..<separator]), occurrence: Date(timeIntervalSince1970: seconds))) else {
            throw AgentError("No study block with id \(key). Use list_study_blocks to get ids.")
        }
        var info = eventInfo(event)
        let modules = app.modules(for: event)
        let open = await app.calendar.openTasks(modules: modules)
        info["up_next"] = open.prefix(15).map(taskInfo)
        if let session = app.studyLog.session(for: event) {
            if let reflection = session.reflection { info["reflection"] = reflection }
            if let rating = session.rating { info["rating"] = rating }
            info["focus_minutes"] = Int(session.focusSeconds / 60)
        }
        info["finished"] = event.endDate <= .now
        return info
    }

    private func createStudyBlock(_ args: [String: Any]) throws -> [String: Any] {
        let names = strings(args, "modules")
        guard !names.isEmpty else { throw AgentError("Give at least one module") }
        let modules = try names.map(module)
        let (start, startHasTime) = try parseDate(try required(args, "start"))
        let allDay = bool(args, "all_day") ?? !startHasTime
        var end: Date
        if let endText = string(args, "end") {
            end = try parseDate(endText).date
        } else if let minutes = double(args, "duration_minutes") {
            end = start.addingTimeInterval(minutes * 60)
        } else {
            end = allDay ? start : start.addingTimeInterval(90 * 60)
        }
        if end < start { throw AgentError("The end is before the start") }
        guard let calendar = app.calendar.defaultCalendar else { throw AgentError("No calendar to save into") }

        let event = app.calendar.newEvent()
        event.title = string(args, "title") ?? "Study: " + modules.map(\.name).joined(separator: " + ")
        event.isAllDay = allDay
        event.startDate = start
        event.endDate = end
        event.calendar = calendar
        event.location = string(args, "location")
        event.setLink(EventLink(moduleIDs: modules.map(\.id), isBlock: true), userNotes: string(args, "notes") ?? "")
        if !allDay { event.addAlarm(EKAlarm(relativeOffset: -5 * 60)) }
        if let until = string(args, "repeat_weekly_until") {
            let last = try parseDate(until).date
            let endOfLast = Calendar.current.date(bySettingHour: 23, minute: 59, second: 0, of: last) ?? last
            event.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: EKRecurrenceEnd(end: endOfLast)))
        }
        guard app.calendar.save(event) else { throw AgentError(app.calendar.lastError ?? "Could not save the study block") }

        var info = eventInfo(event)
        info["saved_to_calendar"] = calendar.title
        if !app.isInSemester(event) {
            info["warning"] = "This date is outside the semester of these modules, so DocStudy won't show the block."
        }
        return info
    }

    // MARK: Grades

    private func grades(_ args: [String: Any]) throws -> Any {
        let scale = GradeScale.current
        if let name = string(args, "module") {
            let m = try module(name)
            var info = moduleInfo(m)
            info["parts"] = m.grades.map { part -> [String: Any] in
                var p: [String: Any] = ["id": part.id.uuidString, "title": part.title, "weight_percent": round2(part.weight), "counts": part.counts]
                if let grade = part.grade { p["grade"] = round2(grade) }
                if let date = part.date { p["date"] = day(date) }
                return p
            }
            if let average = m.currentAverage { info["average_so_far"] = round2(average) }
            if let final = m.finalGrade { info["final_grade"] = round2(final) }
            info["graded_percent"] = round2(m.gradedWeight)
            info["counted_weight_total_percent"] = round2(m.totalWeight)
            if let needed = m.neededAverage(for: scale.passing) { info["average_needed_in_open_parts_to_pass"] = round2(needed) }
            if let passed = m.hasPassed(scale) { info["passed"] = passed }
            info["scale"] = ["worst": scale.lowest, "best": scale.highest, "passing": scale.passing]
            return info
        }
        // Every semester: ECTS-weighted average of final grades (pass/fail left out) and ECTS earned.
        var groups: [(String, [Module])] = app.semesters.sorted.map { s in (s.name, app.modules.modules.filter { $0.semesterID == s.id }) }
        let loose = app.modules.modules.filter { app.semesters.semester(id: $0.semesterID) == nil }
        if !loose.isEmpty { groups.append(("Without semester", loose)) }
        return groups.filter { !$0.1.isEmpty }.map { name, modules -> [String: Any] in
            let graded = modules.filter { !$0.isPassFail }.compactMap { m in m.finalGrade.map { ($0, m.credits ?? 1) } }
            let weight = graded.reduce(0) { $0 + $1.1 }
            var info: [String: Any] = [
                "semester": name,
                "ects_planned": modules.reduce(0) { $0 + ($1.credits ?? 0) },
                "ects_earned": modules.filter { $0.hasPassed(scale) == true }.reduce(0) { $0 + ($1.credits ?? 0) },
                "modules": modules.map { m -> [String: Any] in
                    var i = moduleInfo(m)
                    if let a = m.currentAverage { i["average_so_far"] = round2(a) }
                    if let f = m.finalGrade { i["final_grade"] = round2(f) }
                    if let p = m.hasPassed(scale) { i["passed"] = p }
                    return i
                },
            ]
            if weight > 0 { info["average"] = round2(graded.reduce(0) { $0 + $1.0 * $1.1 } / weight) }
            return info
        }
    }

    private func addGrade(_ args: [String: Any]) throws -> Any {
        var m = try module(try required(args, "module"))
        guard let weight = double(args, "weight_percent") else { throw AgentError("weight_percent is required") }
        var part = GradeEntry(title: try required(args, "title"), weight: weight, grade: double(args, "grade"))
        part.counts = bool(args, "counts") ?? true
        if let date = string(args, "date") { part.date = try parseDate(date).date }
        m.grades.append(part)
        app.modules.update(m)
        return try grades(["module": m.name])
    }

    private func updateGrade(_ args: [String: Any]) throws -> Any {
        var m = try module(try required(args, "module"))
        let query = try required(args, "part").lowercased()
        guard let index = m.grades.firstIndex(where: { $0.id.uuidString.lowercased() == query || $0.title.lowercased() == query })
            ?? m.grades.firstIndex(where: { $0.title.lowercased().contains(query) }) else {
            throw AgentError("No part \"\(query)\" in \(m.name). Parts: \(m.grades.map(\.title).joined(separator: ", "))")
        }
        if args["grade"] is NSNull { m.grades[index].grade = nil } else if let grade = double(args, "grade") { m.grades[index].grade = grade }
        if let weight = double(args, "weight_percent") { m.grades[index].weight = weight }
        if let counts = bool(args, "counts") { m.grades[index].counts = counts }
        if let title = string(args, "new_title") { m.grades[index].title = title }
        app.modules.update(m)
        return try grades(["module": m.name])
    }

    // MARK: Helpers

    private struct AgentError: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }

    private func string(_ args: [String: Any], _ key: String) -> String? {
        guard let value = args[key] as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func required(_ args: [String: Any], _ key: String) throws -> String {
        guard let value = string(args, key) else { throw AgentError("\(key) is required") }
        return value
    }

    private func bool(_ args: [String: Any], _ key: String) -> Bool? {
        if let b = args[key] as? Bool { return b }
        if let s = args[key] as? String { return ["true", "yes", "1"].contains(s.lowercased()) }
        return nil
    }

    private func double(_ args: [String: Any], _ key: String) -> Double? {
        if let n = args[key] as? NSNumber { return n.doubleValue }
        if let s = args[key] as? String { return Double(s.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }

    /// An array of strings, or one comma-separated string.
    private func strings(_ args: [String: Any], _ key: String) -> [String] {
        if let list = args[key] as? [String] { return list }
        if let text = args[key] as? String { return text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        return []
    }

    /// Accepts "2026-12-01", "2026-12-01T18:00", "2026-12-01 18:00" (local time) or full ISO 8601.
    private func parseDate(_ text: String) throws -> (date: Date, hasTime: Bool) {
        let formats = [("yyyy-MM-dd'T'HH:mm:ss", true), ("yyyy-MM-dd'T'HH:mm", true), ("yyyy-MM-dd HH:mm", true), ("yyyy-MM-dd", false)]
        for (format, hasTime) in formats {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = .current
            f.dateFormat = format
            if let date = f.date(from: text) { return (date, hasTime) }
        }
        if let date = ISO8601DateFormatter().date(from: text) { return (date, true) }
        throw AgentError("Can't read the date \"\(text)\". Use 2026-12-01 or 2026-12-01T18:00.")
    }

    private func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm (EEE)"
        return f.string(from: date)
    }

    private func day(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd (EEE)"
        return f.string(from: date)
    }

    /// Two decimals that also print as such in JSON (a plain Double would show 5.0999999…).
    private func round2(_ value: Double) -> NSDecimalNumber { NSDecimalNumber(string: String(format: "%.2f", value)) }

    private func json(_ value: Any) -> String {
        guard JSONSerialization.isValidJSONObject(value) || value is String,
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed]) else {
            return String(describing: value)
        }
        return String(data: data, encoding: .utf8) ?? ""
    }
}
