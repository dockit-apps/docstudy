import EventKit
import SwiftUI

/// Overview with four views: Today, Week, Tasks and Modules.
struct DashboardView: View {
    @Environment(AppModel.self) private var app
    @ViewState private var tasks: [ModuleTask] = []
    @ViewState private var weekStart = Calendar.current.dateInterval(of: .weekOfYear, for: .now)!.start
    @ViewState private var weekEvents: [EKEvent] = []
    @ViewState private var todayEvents: [EKEvent] = []
    @ViewState private var activeBlock: EKEvent?
    @ViewState private var upcomingBlocks: [EKEvent] = []

    private let cal = Calendar.current

    var body: some View {
        @Bindable var app = app
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                AccessBanner(reminders: false)
                AccessBanner(reminders: true)
                switch app.dashboardTab {
                case .today: today
                case .week: week
                case .tasks: TaskOverview(tasks: tasks)
                case .modules: modulesGrid
                }
            }
            .padding(28)
            .frame(maxWidth: 1300, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Dashboard")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $app.dashboardTab) {
                    ForEach(AppModel.DashboardTab.allCases) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 380)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button { app.newStudyBlock() } label: { Label("New Study Block", systemImage: "brain.head.profile") }
                Button { app.newReminder() } label: { Label("New Task", systemImage: "checklist") }
            }
        }
        .task(id: "\(app.calendar.revision)-\(weekStart.timeIntervalSince1970)-\(app.activeModules.count)") { await reload() }
    }

    // MARK: Header

    private var header: some View {
        let overdue = tasks.filter(\.reminder.isOverdue).count
        let dueToday = tasks.filter { $0.reminder.dueDate.map(cal.isDateInToday) ?? false }.count
        let blockMinutes = todayEvents.filter(\.isStudyBlock).reduce(0) { $0 + $1.plannedMinutes }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable().interpolation(.high).frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(greeting).font(.app(size: 32, weight: .bold))
                    Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(.app(.title3)).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 8) {
                Chip(text: "\(tasks.count) open tasks", systemImage: "checklist", tint: ThemeColors.swatch(.blue))
                if overdue > 0 { Chip(text: "\(overdue) overdue", systemImage: "exclamationmark.circle", tint: ThemeColors.swatch(.red)) }
                Chip(text: "\(dueToday) due today", systemImage: "calendar", tint: ThemeColors.swatch(.orange))
                Chip(text: "\(Int(blockMinutes / 60)) h \(Int(blockMinutes) % 60) min study planned today",
                     systemImage: "brain.head.profile", tint: ThemeColors.swatch(.green))
            }
        }
    }

    private var greeting: String {
        switch cal.component(.hour, from: .now) {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }

    // MARK: Today

    private var today: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let block = activeBlock {
                BlockHeroCard(event: block, tasks: tasks.filter { block.moduleIDs.contains($0.module.id) })
            } else if !app.activeModules.isEmpty {
                HStack(spacing: 14) {
                    Image(systemName: "brain.head.profile").font(.app(size: 24)).foregroundStyle(ThemeColors.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("No study block left today").font(.app(.headline))
                        if let next = upcomingBlocks.first {
                            Text("Next: \(next.title ?? "") · \(Format.due(next.startDate, hasTime: true))").font(.app(.callout)).foregroundStyle(.secondary)
                        } else {
                            Text("Plan one and it lands in your calendar.").font(.app(.callout)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button { app.newStudyBlock() } label: { Label("Plan Study Block", systemImage: "plus") }.neutralButton(prominent: true)
                }
                .padding(16)
                .cardSurface(cornerRadius: 16)
            }

            HStack(alignment: .top, spacing: 18) {
                card {
                    SectionHeader("Schedule", count: todayEvents.count) {
                        Button { app.route = .calendar } label: { Text("Calendar") }.buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                    if todayEvents.isEmpty {
                        Text("Nothing in your calendar today.").foregroundStyle(.secondary).padding(.vertical, 10)
                    } else {
                        VStack(spacing: 2) { ForEach(todayEvents, id: \.eventIdentifier) { EventRow(event: $0) } }
                    }
                }
                card {
                    let focus = tasks.filter { task in
                        task.reminder.isOverdue || (task.reminder.dueDate.map { $0 < cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: .now))! } ?? false)
                    }
                    SectionHeader("Due now", count: focus.count) {
                        Button { app.dashboardTab = .tasks } label: { Text("All tasks") }.buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                    if focus.isEmpty {
                        Text("Nothing overdue or due by tomorrow.").foregroundStyle(.secondary).padding(.vertical, 10)
                    } else {
                        VStack(spacing: 0) { ForEach(focus.prefix(12)) { TaskRow(reminder: $0.reminder, module: $0.module, showModule: true) } }
                    }
                }
            }

            if !upcomingBlocks.isEmpty {
                card {
                    SectionHeader("Upcoming study blocks", count: upcomingBlocks.count)
                    VStack(spacing: 2) { ForEach(upcomingBlocks.prefix(8), id: \.eventIdentifier) { EventRow(event: $0, showDate: true) } }
                }
            }
        }
    }

    // MARK: Week

    private var week: some View {
        let days = (0..<7).map { cal.date(byAdding: .day, value: $0, to: weekStart)! }
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Week of \(weekStart.formatted(.dateTime.day().month(.wide)))").font(.app(.title2).weight(.semibold))
                Spacer()
                HStack(spacing: 6) {
                    Button { weekStart = cal.date(byAdding: .day, value: -7, to: weekStart)! } label: { Image(systemName: "chevron.left") }
                    Button("This Week") { weekStart = cal.dateInterval(of: .weekOfYear, for: .now)!.start }
                    Button { weekStart = cal.date(byAdding: .day, value: 7, to: weekStart)! } label: { Image(systemName: "chevron.right") }
                }
                .neutralButton()
            }
            HStack(alignment: .top, spacing: 8) {
                ForEach(days, id: \.self) { day in
                    WeekColumn(
                        day: day,
                        events: weekEvents.filter { cal.isDate($0.startDate, inSameDayAs: day) },
                        tasks: tasks.filter { $0.reminder.dueDate.map { cal.isDate($0, inSameDayAs: day) } ?? false }
                    )
                }
            }
            studyTimeSummary
        }
    }

    /// Planned study time this week, per module.
    private var studyTimeSummary: some View {
        let blocks = weekEvents.filter(\.isStudyBlock)
        // A block shared by several modules counts for each in equal parts.
        var minutes: [UUID: Double] = [:]
        for block in blocks where !block.moduleIDs.isEmpty {
            let share = block.plannedMinutes / Double(block.moduleIDs.count)
            for id in block.moduleIDs { minutes[id, default: 0] += share }
        }
        let maxMinutes = minutes.values.max() ?? 1
        return card {
            SectionHeader("Study time this week")
            if minutes.isEmpty {
                Text("No study blocks this week.").foregroundStyle(.secondary)
            }
            ForEach(app.activeModules.filter { minutes[$0.id] != nil }) { module in
                let value = minutes[module.id] ?? 0
                HStack(spacing: 10) {
                    ModuleBadge(module: module, size: 20)
                    Text(module.name).frame(width: 180, alignment: .leading).lineLimit(1)
                    GeometryReader { geo in
                        RoundedRectangle(cornerRadius: 4).fill(module.color.color.opacity(0.8))
                            .frame(width: max(4, geo.size.width * value / maxMinutes))
                    }
                    .frame(height: 10)
                    Text("\(Int(value / 60)) h \(Int(value) % 60) min").font(.app(.callout)).foregroundStyle(.secondary).frame(width: 90, alignment: .trailing)
                }
            }
        }
    }

    // MARK: Modules

    private var modulesGrid: some View {
        Group {
            if app.activeModules.isEmpty {
                EmptyState(symbol: "square.grid.2x2", title: "No modules yet",
                           detail: "A module groups the folders, tasks and study blocks of one course.") {
                    Button { app.sheet = .newModule } label: { Label("New Module", systemImage: "plus") }.neutralButton(prominent: true)
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 14)], spacing: 14) {
                    ForEach(app.activeModules) { module in
                        ModuleTile(
                            module: module,
                            openTasks: tasks.filter { $0.module.id == module.id },
                            nextBlock: upcomingBlocks.first { $0.moduleIDs.contains(module.id) }
                        )
                    }
                }
            }
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) { content() }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface(cornerRadius: 16)
    }

    private func reload() async {
        let now = Date()
        let startOfToday = cal.startOfDay(for: now)
        todayEvents = merge(app.calendar.events(on: now), app.calendar.studyBlocks(from: startOfToday, to: cal.date(byAdding: .day, value: 1, to: startOfToday)!))
        let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart)!
        weekEvents = merge(app.calendar.events(from: weekStart, to: weekEnd), app.calendar.studyBlocks(from: weekStart, to: weekEnd))
        activeBlock = app.calendar.currentOrNextBlock()
        upcomingBlocks = app.calendar.studyBlocks(from: now, to: cal.date(byAdding: .day, value: 30, to: now)!)
            .filter { $0.eventIdentifier != activeBlock?.eventIdentifier }
        tasks = await app.calendar.openTasks(modules: app.activeModules)
    }

    private func merge(_ a: [EKEvent], _ b: [EKEvent]) -> [EKEvent] {
        let ids = Set(a.map(\.eventIdentifier))
        return (a + b.filter { !ids.contains($0.eventIdentifier) }).sorted { $0.startDate < $1.startDate }
    }
}

// MARK: - Pieces

/// The running (or next) study block with the module's next tasks.
private struct BlockHeroCard: View {
    @Environment(AppModel.self) private var app
    let event: EKEvent
    let tasks: [ModuleTask]

    var body: some View {
        let module = app.module(for: event)
        let color = module?.color.color ?? ThemeColors.accent
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                Text(event.isAllDay ? "STUDY DAY" : event.isNow ? "STUDYING NOW" : "NEXT STUDY BLOCK")
                    .font(.app(.caption).weight(.bold)).foregroundStyle(color)
                HStack(spacing: 10) {
                    ForEach(app.modules(for: event)) { ModuleBadge(module: $0, size: 36) }
                    Text(event.title ?? "Study Block").font(.app(size: 22, weight: .bold)).lineLimit(2)
                }
                Text(Format.timeRange(event.startDate, event.endDate, allDay: event.isAllDay)).foregroundStyle(.secondary)
                BlockProgress(event: event, color: color)
                Button { app.openBlock(event) } label: { Label("Open Study Block", systemImage: "arrow.right.circle.fill") }
                    .neutralButton(prominent: true)
            }
            .frame(width: 320, alignment: .leading)

            VStack(alignment: .leading, spacing: 4) {
                let multi = event.moduleIDs.count > 1
                Text(multi ? "Up next in these modules" : "Up next for this module").font(.app(.callout).weight(.semibold)).foregroundStyle(.secondary)
                if tasks.isEmpty {
                    Text("No open tasks. Add what you want to get done in this block.").foregroundStyle(.secondary).padding(.vertical, 6)
                } else {
                    ForEach(tasks.prefix(5)) { TaskRow(reminder: $0.reminder, module: $0.module, showModule: multi) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [color.opacity(0.18), ThemeColors.base], startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(color.opacity(0.35), lineWidth: 1))
    }
}

/// Progress bar for a running block, countdown for a coming one. Updates every second.
struct BlockProgress: View {
    let event: EKEvent
    let color: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let now = context.date
            let total = event.endDate.timeIntervalSince(event.startDate)
            let elapsed = min(max(now.timeIntervalSince(event.startDate), 0), total)
            VStack(alignment: .leading, spacing: 5) {
                ProgressView(value: total > 0 ? elapsed / total : 0).tint(color)
                Text(label(now: now))
                    .font(.app(.callout).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func label(now: Date) -> String {
        if event.isAllDay { return now < event.startDate ? "All day · \(Format.due(event.startDate, hasTime: false))" : (now >= event.endDate ? "Finished" : "All day today") }
        if now < event.startDate { return "Starts in \(duration(event.startDate.timeIntervalSince(now)))" }
        if now >= event.endDate { return "Finished" }
        return "\(duration(event.endDate.timeIntervalSince(now))) left"
    }

    private func duration(_ seconds: TimeInterval) -> String {
        let s = Int(seconds)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct WeekColumn: View {
    @Environment(AppModel.self) private var app
    let day: Date
    let events: [EKEvent]
    let tasks: [ModuleTask]

    var body: some View {
        let isToday = Calendar.current.isDateInToday(day)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.app(.callout)).foregroundStyle(.secondary)
                Text(day.formatted(.dateTime.day())).font(.app(.title3).weight(.bold))
                    .foregroundStyle(isToday ? ThemeColors.accent : .primary)
                Spacer()
                Button { app.newStudyBlock(day: day) } label: { Image(systemName: "plus") }
                    .buttonStyle(.plain).foregroundStyle(.tertiary)
                    .help("Plan a study block")
            }
            ForEach(events, id: \.eventIdentifier) { event in
                let module = app.module(for: event)
                let color = event.isStudyBlock ? (module?.color.color ?? ThemeColors.accent) : event.calendarColor
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.isAllDay ? "All day" : event.startDate.formatted(date: .omitted, time: .shortened))
                        .font(.app(.caption2)).foregroundStyle(.secondary)
                    Text(event.title ?? "").font(.app(.caption).weight(.medium)).lineLimit(3)
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(color.opacity(event.isStudyBlock ? 0.2 : 0.1), in: RoundedRectangle(cornerRadius: 7))
                .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 3).padding(.vertical, 4) }
                .contentShape(Rectangle())
                .onTapGesture { event.isStudyBlock ? app.openBlock(event) : app.edit(event) }
            }
            if !tasks.isEmpty {
                Divider().padding(.vertical, 2)
                ForEach(tasks) { task in
                    HStack(alignment: .top, spacing: 5) {
                        TaskCheckbox(isDone: false, color: task.module.color.color) { app.toggle(task.reminder, module: task.module) }
                            .scaleEffect(0.8)
                        Text(task.reminder.title ?? "").font(.app(.caption)).lineLimit(3)
                    }
                    .onTapGesture(count: 2) { app.edit(task.reminder, module: task.module) }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 280, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(isToday ? ThemeColors.raised : ThemeColors.base.opacity(0.7)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(isToday ? ThemeColors.accent.opacity(0.6) : ThemeColors.border.opacity(0.6), lineWidth: isToday ? 1.5 : 0.5))
    }
}

/// All open tasks grouped by when they're due, optionally limited to one module.
private struct TaskOverview: View {
    @Environment(AppModel.self) private var app
    let tasks: [ModuleTask]
    @ViewState private var moduleFilter: UUID?

    enum Bucket: String, CaseIterable { case overdue = "Overdue", today = "Today", tomorrow = "Tomorrow", week = "Next 7 days", later = "Later", undated = "No date" }

    var body: some View {
        let filtered = moduleFilter.map { id in tasks.filter { $0.module.id == id } } ?? tasks
        let grouped = Dictionary(grouping: filtered, by: bucket)
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Picker("Module", selection: $moduleFilter) {
                    Text("All modules").tag(UUID?.none)
                    ForEach(app.activeModules) { Text($0.displayName).tag(Optional($0.id)) }
                }
                .fixedSize()
                Spacer()
                Button { app.newReminder(module: moduleFilter.flatMap(app.modules.module(id:))) } label: { Label("New Task", systemImage: "plus") }
                    .neutralButton()
                    .disabled(app.activeModules.isEmpty)
            }
            if filtered.isEmpty {
                EmptyState(symbol: "checkmark.seal", title: "All done", detail: "No open tasks.")
            }
            ForEach(Bucket.allCases, id: \.self) { bucket in
                if let items = grouped[bucket], !items.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(bucket.rawValue).font(.app(.title3).weight(.semibold))
                                .foregroundStyle(bucket == .overdue ? ThemeColors.swatch(.red) : .primary)
                            Text("\(items.count)").foregroundStyle(.secondary)
                        }
                        VStack(spacing: 0) {
                            ForEach(items) { TaskRow(reminder: $0.reminder, module: $0.module, showModule: moduleFilter == nil) }
                        }
                        .padding(6)
                        .cardSurface(cornerRadius: 14)
                    }
                }
            }
        }
    }

    private func bucket(_ task: ModuleTask) -> Bucket {
        guard let due = task.reminder.dueDate else { return .undated }
        let cal = Calendar.current
        if task.reminder.isOverdue { return .overdue }
        if cal.isDateInToday(due) { return .today }
        if cal.isDateInTomorrow(due) { return .tomorrow }
        if due < cal.date(byAdding: .day, value: 8, to: cal.startOfDay(for: .now))! { return .week }
        return .later
    }
}

private struct ModuleTile: View {
    @Environment(AppModel.self) private var app
    let module: Module
    let openTasks: [ModuleTask]
    let nextBlock: EKEvent?
    @ViewState private var hovering = false

    var body: some View {
        Button { app.open(module) } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    ModuleBadge(module: module, size: 44)
                    Spacer()
                    if openTasks.contains(where: \.reminder.isOverdue) {
                        Chip(text: "Overdue", tint: ThemeColors.swatch(.red))
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(module.name).font(.app(.headline)).lineLimit(1)
                    if !module.code.isEmpty { Text(module.code).font(.app(.caption)).foregroundStyle(.secondary) }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Label("\(openTasks.count) open task\(openTasks.count == 1 ? "" : "s")", systemImage: "checklist")
                    if module.isPassFail {
                        Label("Pass/fail" + (module.hasPassed(.current).map { $0 ? " · passed" : " · failed" } ?? "")
                              + (module.currentAverage.map { " · Ø \(GradeFormat.grade($0))" } ?? "")
                              + (module.credits.map { " · \(GradeFormat.grade($0)) ECTS" } ?? ""), systemImage: "graduationcap")
                    } else if let average = module.currentAverage {
                        Label("Ø \(GradeFormat.grade(average))\(module.finalGrade == nil ? " so far" : " final")"
                              + (module.credits.map { " · \(GradeFormat.grade($0)) ECTS" } ?? ""), systemImage: "graduationcap")
                    } else if let credits = module.credits {
                        Label("\(GradeFormat.grade(credits)) ECTS", systemImage: "graduationcap")
                    }
                    Label(nextBlock.map { "Next block " + Format.due($0.startDate, hasTime: true) } ?? "No study block planned", systemImage: "brain.head.profile")
                    Label("\(module.folders.count) folder\(module.folders.count == 1 ? "" : "s")", systemImage: "folder")
                }
                .font(.app(.caption))
                .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface(cornerRadius: 16, hovering: hovering)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("New Study Block…") { app.newStudyBlock(module: module) }
            Button("New Task…") { app.newReminder(module: module) }
            Button("Edit Module…") { app.sheet = .editModule(module.id) }
        }
    }
}
