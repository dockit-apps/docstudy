import EventKit
import SwiftUI

struct ModuleView: View {
    @Environment(AppModel.self) private var app
    let module: Module

    var body: some View {
        @Bindable var app = app
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 24)
                .padding(.top, 18)
                .padding(.bottom, 12)
            Divider().opacity(0.5)
            switch app.moduleTab {
            case .files: FilesView(module: module, browser: app.browser(for: module))
            case .tasks: ModuleTasksView(module: module)
            case .blocks: ModuleBlocksView(module: module)
            case .grades: GradesView(module: module)
            }
        }
        .navigationTitle(module.name)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $app.moduleTab) {
                    ForEach(AppModel.ModuleTab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 420)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button { app.newStudyBlock(module: module) } label: { Label("New Study Block", systemImage: "brain.head.profile") }
                    .help("New Study Block (⌘B)")
                Button { app.newReminder(module: module) } label: { Label("New Task", systemImage: "checklist") }
                    .help("New Task (⌘R)")
                Button { app.sheet = .editModule(module.id) } label: { Label("Edit Module", systemImage: "slider.horizontal.3") }
                    .help("Edit Module")
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            ModuleBadge(module: module, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(module.name).font(.app(size: 24, weight: .bold))
                HStack(spacing: 6) {
                    if !module.code.isEmpty { Chip(text: module.code, tint: module.color.color) }
                    Chip(text: "\(module.folders.count) folder\(module.folders.count == 1 ? "" : "s")", systemImage: "folder", tint: .secondary)
                }
            }
            Spacer()
        }
    }
}

// MARK: - Tasks

struct ModuleTasksView: View {
    @Environment(AppModel.self) private var app
    let module: Module
    @ViewState private var open: [EKReminder] = []
    @ViewState private var done: [EKReminder] = []
    @ViewState private var showDone = false
    @ViewState private var quickTitle = ""
    @ViewState private var quickDue: QuickDue = .none
    @FocusState private var quickFocused: Bool

    enum QuickDue: String, CaseIterable { case none = "No date", today = "Today", tomorrow = "Tomorrow", nextWeek = "Next week" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                AccessBanner(reminders: true)
                quickAdd
                if open.isEmpty && done.isEmpty {
                    EmptyState(symbol: "checkmark.circle", title: "No tasks yet",
                               detail: "Tasks live in the Reminders list “\(CalendarService.listTitle(for: module))”, so they sync to your iPhone too.")
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(open, id: \.calendarItemIdentifier) { TaskRow(reminder: $0, module: module) }
                    }
                    if !done.isEmpty {
                        Button { withAnimation(.snappy) { showDone.toggle() } } label: {
                            Label("\(done.count) completed", systemImage: showDone ? "chevron.down" : "chevron.right")
                                .font(.app(.callout)).foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        if showDone {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(done.prefix(50), id: \.calendarItemIdentifier) { TaskRow(reminder: $0, module: module) }
                            }
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .task(id: app.calendar.revision) { await reload() }
    }

    private var quickAdd: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus.circle.fill").foregroundStyle(module.color.color).font(.app(size: 17))
            TextField("Add a task to \(module.name)", text: $quickTitle)
                .textFieldStyle(.plain)
                .font(.app(size: 14))
                .focused($quickFocused)
                .onSubmit(addQuick)
            Picker("Due", selection: $quickDue) {
                ForEach(QuickDue.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            Button("Details…") { app.newReminder(module: module) }.buttonStyle(.plain).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .capsule)
        .disabled(app.calendar.reminderAccess != .granted)
    }

    private func addQuick() {
        let title = quickTitle.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, let list = app.calendar.reminderList(for: module, create: true, modules: app.modules) else { return }
        let reminder = app.calendar.newReminder(in: list)
        reminder.title = title
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        switch quickDue {
        case .none: break
        case .today: reminder.setDue(today, withTime: false)
        case .tomorrow: reminder.setDue(cal.date(byAdding: .day, value: 1, to: today), withTime: false)
        case .nextWeek: reminder.setDue(cal.date(byAdding: .day, value: 7, to: today), withTime: false)
        }
        app.calendar.save(reminder)
        quickTitle = ""
        quickFocused = true
    }

    private func reload() async {
        guard let list = app.calendar.reminderList(for: module, create: false, modules: app.modules) else {
            open = []; done = []; return
        }
        let all = await app.calendar.reminders(in: [list], includeCompleted: true)
        open = all.filter { !$0.isCompleted }
        done = all.filter(\.isCompleted).sorted { ($0.completionDate ?? .distantPast) > ($1.completionDate ?? .distantPast) }
    }
}

// MARK: - Study blocks and events

struct ModuleBlocksView: View {
    @Environment(AppModel.self) private var app
    let module: Module
    @ViewState private var upcoming: [EKEvent] = []
    @ViewState private var past: [EKEvent] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                AccessBanner(reminders: false)
                SectionHeader("Upcoming", count: upcoming.count) {
                    Button { app.newStudyBlock(module: module) } label: { Label("Study Block", systemImage: "plus") }.neutralButton()
                    Button { app.newEvent(module: module) } label: { Label("Event", systemImage: "plus") }.neutralButton()
                }
                if upcoming.isEmpty {
                    EmptyState(symbol: "brain.head.profile", title: "No study blocks planned",
                               detail: "Study blocks are saved to your calendar. During a block DocStudy shows the tasks that are up next for this module.")
                } else {
                    groupedByDay(upcoming)
                }
                if !past.isEmpty {
                    SectionHeader("Past 30 days", count: past.count)
                    let minutes = past.filter(\.isStudyBlock).reduce(0) { $0 + $1.plannedMinutes }
                    Text("\(Int(minutes / 60)) h \(Int(minutes) % 60) min studied in blocks")
                        .font(.app(.callout)).foregroundStyle(.secondary)
                    VStack(spacing: 2) { ForEach(past.reversed(), id: \.eventIdentifier) { EventRow(event: $0, showDate: true) } }
                        .opacity(0.75)
                }
            }
            .padding(24)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .task(id: app.calendar.revision) { reload() }
    }

    private func groupedByDay(_ events: [EKEvent]) -> some View {
        let days = Dictionary(grouping: events) { Calendar.current.startOfDay(for: $0.startDate) }
        return VStack(alignment: .leading, spacing: 14) {
            ForEach(days.keys.sorted(), id: \.self) { day in
                VStack(alignment: .leading, spacing: 4) {
                    Text(Format.due(day, hasTime: false)).font(.app(.callout).weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(days[day]!, id: \.eventIdentifier) { EventRow(event: $0) }
                }
            }
        }
    }

    private func reload() {
        let now = Date()
        let cal = Calendar.current
        upcoming = app.calendar.events(for: module, from: now, to: cal.date(byAdding: .day, value: 120, to: now)!)
        past = app.calendar.events(for: module, from: cal.date(byAdding: .day, value: -30, to: now)!, to: now)
            .filter { $0.endDate <= now }
    }
}
