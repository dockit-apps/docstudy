import EventKit
import SwiftUI

/// One study block: timer, goal, the tasks that are up next in all its modules and their folders.
/// A block that has ended opens read-only as a review of what happened.
struct StudyBlockView: View {
    @Environment(AppModel.self) private var app
    let ref: BlockRef
    @ViewState private var open: [ModuleTask] = []
    /// Every task of the block's modules, to reopen logged ones.
    @ViewState private var allTasks: [String: ModuleTask] = [:]
    @ViewState private var quickTitle = ""
    @ViewState private var quickModuleID: UUID?
    @FocusState private var quickFocused: Bool

    var body: some View {
        let _ = app.calendar.revision
        if let event = app.calendar.event(ref), case let modules = app.modules(for: event), !modules.isEmpty {
            Group {
                if event.endDate <= .now {
                    BlockReview(event: event, modules: modules)
                } else {
                    content(event: event, modules: modules)
                }
            }
            .task(id: app.calendar.revision) { await reload(event: event, modules: modules) }
        } else {
            EmptyState(symbol: "calendar.badge.exclamationmark", title: "Study block not found",
                       detail: "It may have been deleted or moved in Calendar, or its modules were deleted.") {
                Button("Back to Dashboard") { app.route = .dashboard }.neutralButton()
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func content(event: EKEvent, modules: [Module]) -> some View {
        let color = modules[0].color.color
        let multi = modules.count > 1
        let buckets = split(open, by: event)
        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // Header
                HStack(alignment: .top, spacing: 16) {
                    ZStack(alignment: .topLeading) {
                        ForEach(Array(modules.prefix(3).enumerated().reversed()), id: \.element.id) { index, module in
                            ModuleBadge(module: module, size: 56).offset(x: CGFloat(index) * 12, y: CGFloat(index) * 12)
                        }
                    }
                    .frame(width: 56 + CGFloat(min(modules.count, 3) - 1) * 12, height: 56 + CGFloat(min(modules.count, 3) - 1) * 12, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(statusLabel(event)).font(.app(.caption).weight(.bold)).foregroundStyle(color)
                        Text(event.title ?? "Study Block").font(.app(size: 28, weight: .bold))
                        HStack(spacing: 8) {
                            ForEach(modules) { module in
                                Button { app.open(module, tab: .tasks) } label: {
                                    Chip(text: module.displayName, systemImage: module.symbol, tint: module.color.color)
                                }
                                .buttonStyle(.plain)
                            }
                            Chip(text: Format.due(event.startDate, hasTime: false) + " · " + Format.timeRange(event.startDate, event.endDate, allDay: event.isAllDay),
                                 systemImage: "clock", tint: .secondary)
                            if let location = event.location, !location.isEmpty { Chip(text: location, systemImage: "mappin", tint: .secondary) }
                        }
                    }
                    Spacer()
                    controls(event: event)
                }

                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 12) {
                        BlockProgress(event: event, color: color)
                        sessionStats(event: event)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface(cornerRadius: 14)

                    PomodoroCard(ref: ref, color: color)
                        .frame(width: 340)
                }

                if !event.userNotes.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Goal", systemImage: "target").font(.app(.callout).weight(.semibold)).foregroundStyle(.secondary)
                        Text(event.userNotes).textSelection(.enabled)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface(cornerRadius: 14)
                }

                HStack(alignment: .top, spacing: 18) {
                    // Tasks of every module in one list
                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeader("Up next", count: open.count) {
                            if multi {
                                HStack(spacing: 10) {
                                    ForEach(modules) { module in
                                        let count = open.filter { $0.module.id == module.id }.count
                                        Text("\(module.code.isEmpty ? module.name : module.code) \(count)")
                                            .font(.app(.caption)).foregroundStyle(module.color.color)
                                    }
                                }
                            }
                        }
                        quickAdd(modules: modules)
                        if open.isEmpty {
                            Text("No open tasks in \(modules.map(\.name).joined(separator: ", ")).")
                                .foregroundStyle(.secondary).padding(.vertical, 6)
                        }
                        taskGroup("Due by the end of this block", buckets.now, multi: multi, highlight: color)
                        taskGroup("Coming up", buckets.later, multi: multi)
                        taskGroup("No due date", buckets.undated, multi: multi)
                        loggedTasks(event: event, modules: modules)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface(cornerRadius: 16)

                    // Folders of every module
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader("Material")
                        ForEach(modules) { module in
                            VStack(alignment: .leading, spacing: 2) {
                                if multi {
                                    Label(module.name, systemImage: module.symbol)
                                        .font(.app(.callout).weight(.semibold))
                                        .foregroundStyle(module.color.color)
                                }
                                if module.folders.isEmpty {
                                    Text("No folders connected.").font(.app(.callout)).foregroundStyle(.secondary).padding(.leading, 8)
                                }
                                ForEach(module.folderURLs, id: \.path) { url in
                                    folderButton(url, module: module)
                                }
                            }
                        }
                    }
                    .padding(16)
                    .frame(width: 280, alignment: .leading)
                    .cardSurface(cornerRadius: 16)
                }
            }
            .padding(28)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(event.title ?? "Study Block")
    }

    /// Tasks checked off in this block, as saved in the session log (kept even if the task is
    /// later deleted from Reminders).
    @ViewBuilder
    private func loggedTasks(event: EKEvent, modules: [Module]) -> some View {
        if let session = app.studyLog.session(for: event), !session.completed.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("Done during this block")
                    .font(.app(.callout).weight(.semibold))
                    .foregroundStyle(ThemeColors.swatch(.green))
                    .padding(.leading, 12)
                ForEach(session.completed) { done in
                    let module = app.modules.module(id: done.moduleID)
                    let task = allTasks[done.reminderID]
                    HStack(spacing: 10) {
                        TaskCheckbox(isDone: true, color: module?.color.color ?? ThemeColors.accent) {
                            if let task { app.toggle(task.reminder, module: task.module) }
                        }
                        .disabled(task == nil)
                        .help(task == nil ? "This task no longer exists in Reminders" : "Reopen")
                        Text(done.title).strikethrough().foregroundStyle(.secondary)
                        if modules.count > 1, let module {
                            Chip(text: module.code.isEmpty ? module.name : module.code, tint: module.color.color)
                        }
                        Spacer()
                        Text(done.completedAt.formatted(date: .omitted, time: .shortened))
                            .font(.app(.caption)).foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 12)
                }
            }
        }
    }

    private func sessionStats(event: EKEvent) -> some View {
        let session = app.studyLog.session(for: event)
        let focus = Int((session?.focusSeconds ?? 0) / 60)
        return HStack(spacing: 8) {
            Chip(text: "\(session?.completed.count ?? 0) tasks done", systemImage: "checkmark.circle", tint: ThemeColors.swatch(.green))
            Chip(text: "\(session?.pomodoros ?? 0) Pomodoros", systemImage: "timer", tint: ThemeColors.swatch(.red))
            Chip(text: "\(focus / 60) h \(focus % 60) min focus", systemImage: "brain.head.profile", tint: ThemeColors.swatch(.purple))
        }
    }

    private func folderButton(_ url: URL, module: Module) -> some View {
        Button {
            app.browser(for: module).openRoot(url)
            app.open(module, tab: .files)
        } label: {
            HStack(spacing: 8) {
                Image(nsImage: FileBrowser.icon(for: url)).resizable().frame(width: 20, height: 20)
                Text(url.lastPathComponent).lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
    }

    private func controls(event: EKEvent) -> some View {
        HStack(spacing: 6) {
            if event.isAllDay {
                // No fixed time: nothing to extend, end or move.
            } else if event.isNow {
                Button { adjust(event, end: event.endDate.addingTimeInterval(15 * 60)) } label: { Label("+15 min", systemImage: "plus") }
                    .help("Extend the block by 15 minutes")
                Button { adjust(event, end: .now) } label: { Label("End Now", systemImage: "stop.fill") }
                    .help("Shorten the block in your calendar so it ends now")
            } else if event.startDate > .now {
                Button {
                    let length = event.endDate.timeIntervalSince(event.startDate)
                    event.startDate = .now
                    event.endDate = Date.now.addingTimeInterval(length)
                    _ = app.calendar.save(event)
                    app.pomodoro.start(for: BlockRef(event))
                } label: { Label("Start Now", systemImage: "play.fill") }
                    .help("Move the block so it starts now")
            }
            Button { app.edit(event) } label: { Label("Edit", systemImage: "pencil") }
        }
        .neutralButton()
    }

    private func adjust(_ event: EKEvent, end: Date) {
        event.endDate = max(end, event.startDate.addingTimeInterval(60))
        _ = app.calendar.save(event)
    }

    private func statusLabel(_ event: EKEvent) -> String {
        if event.isAllDay { return event.isNow ? "STUDY DAY · TODAY" : (event.startDate > .now ? "UPCOMING STUDY DAY" : "PAST STUDY DAY") }
        if event.isNow { return "STUDYING NOW" }
        return event.startDate > .now ? "UPCOMING STUDY BLOCK" : "PAST STUDY BLOCK"
    }

    @ViewBuilder
    private func taskGroup(_ title: String, _ items: [ModuleTask], multi: Bool, highlight: Color? = nil) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.app(.callout).weight(.semibold))
                    .foregroundStyle(highlight ?? .secondary)
                    .padding(.leading, 12)
                ForEach(items) { TaskRow(reminder: $0.reminder, module: $0.module, showModule: multi) }
            }
        }
    }

    private func quickAdd(modules: [Module]) -> some View {
        let target = modules.first { $0.id == quickModuleID } ?? modules[0]
        return HStack(spacing: 10) {
            Image(systemName: "plus.circle.fill").foregroundStyle(target.color.color)
            TextField("Add a task for this block", text: $quickTitle)
                .textFieldStyle(.plain)
                .focused($quickFocused)
                .onSubmit { addQuick(to: target) }
            if modules.count > 1 {
                Picker("Module", selection: Binding(get: { target.id }, set: { quickModuleID = $0 })) {
                    ForEach(modules) { Text($0.name).tag($0.id) }
                }
                .labelsHidden()
                .fixedSize()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
        .disabled(app.calendar.reminderAccess != .granted)
    }

    private func addQuick(to module: Module) {
        let title = quickTitle.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, let list = app.calendar.reminderList(for: module, create: true, modules: app.modules) else { return }
        let reminder = app.calendar.newReminder(in: list)
        reminder.title = title
        // Due at the end of the block, so it shows up as "up next" here.
        if let event = app.calendar.event(ref) { reminder.setDue(event.endDate, withTime: true) }
        app.calendar.save(reminder)
        quickTitle = ""
        quickFocused = true
    }

    /// Splits open tasks into: due before the block ends (incl. overdue), later, and undated.
    private func split(_ tasks: [ModuleTask], by event: EKEvent) -> (now: [ModuleTask], later: [ModuleTask], undated: [ModuleTask]) {
        var now: [ModuleTask] = [], later: [ModuleTask] = [], undated: [ModuleTask] = []
        let blockEnd: Date = event.endDate
        let blockDayEnd = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: blockEnd))!
        for task in tasks {
            guard let due = task.reminder.dueDate else { undated.append(task); continue }
            // A date-only task counts for the whole day of the block.
            let deadline: Date = task.reminder.dueHasTime ? blockEnd : blockDayEnd
            if due <= deadline { now.append(task) } else { later.append(task) }
        }
        return (now, later, undated)
    }

    private func reload(event: EKEvent, modules: [Module]) async {
        var all: [ModuleTask] = []
        for module in modules {
            guard let list = app.calendar.reminderList(for: module, create: false, modules: app.modules) else { continue }
            let reminders = await app.calendar.reminders(in: [list], includeCompleted: true)
            all += reminders.map { ModuleTask(reminder: $0, module: module) }
        }
        // One list across modules, in the usual task order.
        all.sort { CalendarService.taskOrder($0.reminder, $1.reminder) }
        let start: Date = event.startDate
        let end: Date = event.endDate
        open = all.filter { !$0.reminder.isCompleted }
        allTasks = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // Tasks checked off elsewhere (e.g. on the iPhone) while the block ran are saved too.
        for task in all where task.reminder.isCompleted {
            if let done = task.reminder.completionDate, done >= start, done <= end {
                app.studyLog.recordCompleted(task.reminder, module: task.module, in: event, at: done)
            }
        }
    }
}

/// Pomodoro timer for this block: focus and break phases, finished Pomodoros count for the block.
private struct PomodoroCard: View {
    @Environment(AppModel.self) private var app
    let ref: BlockRef
    let color: Color

    var body: some View {
        let timer = app.pomodoro
        let mine = timer.block == ref
        let elsewhere = timer.block != nil && !mine && timer.state != .idle
        let phase = mine ? timer.phase : .focus
        let phaseColor = phase.isBreak ? ThemeColors.swatch(.green) : ThemeColors.swatch(.red)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(phase.rawValue, systemImage: phase.isBreak ? "cup.and.saucer.fill" : "timer")
                    .font(.app(.callout).weight(.semibold))
                    .foregroundStyle(phaseColor)
                Spacer()
                // One dot per Pomodoro in the current round.
                let every = max(timer.longBreakEvery, 1)
                let done = mine ? timer.finishedFocus % every : 0
                HStack(spacing: 4) {
                    ForEach(0..<every, id: \.self) { i in
                        Circle().fill(i < done ? ThemeColors.swatch(.red) : ThemeColors.border).frame(width: 7, height: 7)
                    }
                }
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = mine ? timer.timeLeft(at: context.date) : timer.length(of: .focus)
                let total = timer.length(of: phase)
                VStack(alignment: .leading, spacing: 8) {
                    Text(clock(left))
                        .font(.app(size: 44, weight: .bold).monospacedDigit())
                        .contentTransition(.numericText())
                    ProgressView(value: total > 0 ? 1 - left / total : 0).tint(phaseColor)
                }
            }
            if elsewhere {
                Text("A Pomodoro is running in another study block.")
                    .font(.app(.caption)).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                if mine && timer.state == .running {
                    Button { timer.pause() } label: { Label("Pause", systemImage: "pause.fill") }.neutralButton(prominent: true)
                } else {
                    Button { timer.start(for: ref) } label: {
                        Label(mine && timer.state == .paused ? "Resume" : (phase.isBreak ? "Start Break" : "Start Focus"), systemImage: "play.fill")
                    }
                    .neutralButton(prominent: true)
                }
                Button { timer.skip() } label: { Label("Skip", systemImage: "forward.end.fill") }
                    .neutralButton()
                    .disabled(!mine)
                    .help(phase.isBreak ? "End the break" : "End this focus phase without counting it")
                Button { timer.reset() } label: { Image(systemName: "arrow.counterclockwise") }
                    .neutralButton()
                    .disabled(!mine)
                    .help("Reset")
            }
            Text("\(timer.focusMinutes) / \(timer.shortBreakMinutes) / \(timer.longBreakMinutes) min · change in Settings")
                .font(.app(.caption)).foregroundStyle(.tertiary)
        }
        .padding(16)
        .cardSurface(cornerRadius: 14)
    }

    private func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

/// Read-only review of a finished study block: what was planned, what got done, and a short
/// reflection. Editing the calendar entry is still possible from the "…" menu.
private struct BlockReview: View {
    @Environment(AppModel.self) private var app
    let event: EKEvent
    let modules: [Module]
    @ViewState private var reflection = ""
    @ViewState private var loaded = false

    var body: some View {
        let session = app.studyLog.session(for: event)
        let color = modules[0].color.color
        let focus = Int((session?.focusSeconds ?? 0) / 60)
        let planned = Int(event.plannedMinutes)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top, spacing: 16) {
                    ZStack(alignment: .topLeading) {
                        ForEach(Array(modules.prefix(3).enumerated().reversed()), id: \.element.id) { index, module in
                            ModuleBadge(module: module, size: 56).offset(x: CGFloat(index) * 12, y: CGFloat(index) * 12)
                        }
                    }
                    .frame(width: 56 + CGFloat(min(modules.count, 3) - 1) * 12, height: 56 + CGFloat(min(modules.count, 3) - 1) * 12, alignment: .topLeading)
                    .saturation(0.6)
                    VStack(alignment: .leading, spacing: 4) {
                        Label(event.isAllDay ? "PAST STUDY DAY · REVIEW" : "PAST STUDY BLOCK · REVIEW", systemImage: "lock.fill")
                            .font(.app(.caption).weight(.bold)).foregroundStyle(.secondary)
                        Text(event.title ?? "Study Block").font(.app(size: 28, weight: .bold))
                        HStack(spacing: 8) {
                            ForEach(modules) { Chip(text: $0.displayName, systemImage: $0.symbol, tint: $0.color.color) }
                            Chip(text: Format.due(event.startDate, hasTime: false) + " · " + Format.timeRange(event.startDate, event.endDate, allDay: event.isAllDay),
                                 systemImage: "clock", tint: .secondary)
                        }
                    }
                    Spacer()
                    Menu {
                        Button("Edit Anyway…") { app.edit(event) }
                        Divider()
                        ForEach(modules) { module in
                            Button("Open \(module.name)") { app.open(module) }
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("This block is over, so it's read-only. Use “Edit Anyway” to fix a mistake.")
                }

                // Numbers
                HStack(spacing: 12) {
                    stat(planned > 0 ? "\(planned / 60) h \(planned % 60) min" : "All day", "planned", "calendar", .secondary)
                    stat("\(session?.completed.count ?? 0)", "tasks done", "checkmark.circle.fill", ThemeColors.swatch(.green))
                    stat("\(session?.pomodoros ?? 0)", "Pomodoros", "timer", ThemeColors.swatch(.red))
                    stat("\(focus / 60) h \(focus % 60) min", "focus time", "brain.head.profile", ThemeColors.swatch(.purple))
                }

                if !event.userNotes.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Goal", systemImage: "target").font(.app(.callout).weight(.semibold)).foregroundStyle(.secondary)
                        Text(event.userNotes).textSelection(.enabled)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface(cornerRadius: 14)
                }

                HStack(alignment: .top, spacing: 18) {
                    // What got done
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader("Done in this block", count: session?.completed.count ?? 0)
                        if let completed = session?.completed, !completed.isEmpty {
                            ForEach(completed) { task in
                                let module = app.modules.module(id: task.moduleID)
                                HStack(spacing: 10) {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(module?.color.color ?? color)
                                    Text(task.title)
                                    if modules.count > 1, let module {
                                        Chip(text: module.code.isEmpty ? module.name : module.code, tint: module.color.color)
                                    }
                                    Spacer()
                                    Text(task.completedAt.formatted(date: .omitted, time: .shortened))
                                        .font(.app(.caption)).foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 4)
                            }
                        } else {
                            Text("No tasks were checked off during this block.").foregroundStyle(.secondary)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface(cornerRadius: 16)

                    // Reflection: the one thing that can still be written
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader("How did it go?")
                        HStack(spacing: 4) {
                            ForEach(1...5, id: \.self) { value in
                                Button {
                                    app.studyLog.setRating(session?.rating == value ? nil : value, for: event)
                                } label: {
                                    Image(systemName: value <= (session?.rating ?? 0) ? "star.fill" : "star")
                                        .font(.app(size: 18))
                                        .foregroundStyle(value <= (session?.rating ?? 0) ? ThemeColors.swatch(.yellow) : .secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        TextEditor(text: $reflection)
                            .font(.app(.body))
                            .scrollContentBackground(.hidden)
                            .padding(6)
                            .frame(minHeight: 120)
                            .background(ThemeColors.raised.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                            .onChange(of: reflection) { _, text in
                                if loaded { app.studyLog.setReflection(text, for: event) }
                            }
                        Text("Saved with this block. Only for you, not in the calendar.")
                            .font(.app(.caption)).foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .frame(width: 340, alignment: .leading)
                    .cardSurface(cornerRadius: 16)
                }
            }
            .padding(28)
            .frame(maxWidth: 1100, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(event.title ?? "Study Block")
        .onAppear {
            reflection = session?.reflection ?? ""
            loaded = true
        }
    }

    private func stat(_ value: String, _ label: String, _ symbol: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(label, systemImage: symbol).font(.app(.caption)).foregroundStyle(tint)
            Text(value).font(.app(size: 20, weight: .bold))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(cornerRadius: 12)
    }
}
