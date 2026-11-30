import EventKit
import SwiftUI

/// All tasks on one canvas: a column per module, grouped by when they're due.
/// Drag a task onto another column to move it to that module.
struct BoardView: View {
    @Environment(AppModel.self) private var app
    @ViewState private var open: [ModuleTask] = []
    @ViewState private var recentlyDone: [ModuleTask] = []
    @ViewState private var showDone = false
    @ViewState private var search = ""
    @ViewState private var hiddenModules: Set<UUID> = []

    private var visibleModules: [Module] { app.activeModules.filter { !hiddenModules.contains($0.id) } }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
            AccessBanner(reminders: true).padding(.horizontal, 24)
            if app.activeModules.isEmpty {
                EmptyState(symbol: "square.grid.3x1.below.line.grid.1x2", title: "No modules yet", detail: "Each module gets a column here.") {
                    Button { app.sheet = .newModule } label: { Label("New Module", systemImage: "plus") }.neutralButton(prominent: true)
                }
                .frame(maxHeight: .infinity)
            } else {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(visibleModules) { module in
                            BoardColumn(
                                module: module,
                                open: filtered(open).filter { $0.module.id == module.id },
                                done: showDone ? filtered(recentlyDone).filter { $0.module.id == module.id } : []
                            )
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 20)
                    .frame(maxHeight: .infinity, alignment: .top)
                }
            }
        }
        .navigationTitle("Task Board")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { app.newReminder() } label: { Label("New Task", systemImage: "plus") }
                    .disabled(app.activeModules.isEmpty)
            }
        }
        .task(id: app.calendar.revision) { await reload() }
    }

    private var toolbar: some View {
        let overdue = open.filter(\.reminder.isOverdue).count
        return HStack(spacing: 10) {
            Text("Task Board").font(.app(size: 24, weight: .bold))
            Chip(text: "\(open.count) open", systemImage: "checklist", tint: ThemeColors.swatch(.blue))
            if overdue > 0 { Chip(text: "\(overdue) overdue", systemImage: "exclamationmark.circle", tint: ThemeColors.swatch(.red)) }
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Filter tasks", text: $search).textFieldStyle(.plain).frame(width: 160)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .glassEffect(.regular, in: .capsule)
            Toggle("Done this week", isOn: $showDone).toggleStyle(.checkbox)
            Menu {
                ForEach(app.activeModules) { module in
                    Toggle(module.name, isOn: Binding(
                        get: { !hiddenModules.contains(module.id) },
                        set: { if $0 { hiddenModules.remove(module.id) } else { hiddenModules.insert(module.id) } }
                    ))
                }
            } label: { Label("Modules", systemImage: "line.3.horizontal.decrease.circle") }
            .fixedSize()
        }
    }

    private func filtered(_ tasks: [ModuleTask]) -> [ModuleTask] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return tasks }
        return tasks.filter {
            ($0.reminder.title ?? "").localizedCaseInsensitiveContains(query) || ($0.reminder.notes ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    private func reload() async {
        open = await app.calendar.openTasks(modules: app.activeModules)
        // Done in the last 7 days, newest first.
        var done: [ModuleTask] = []
        let since = Calendar.current.date(byAdding: .day, value: -7, to: .now)!
        for module in app.activeModules {
            guard let list = app.calendar.reminderList(for: module, create: false, modules: app.modules) else { continue }
            let all = await app.calendar.reminders(in: [list], includeCompleted: true)
            done += all.filter { $0.isCompleted && ($0.completionDate ?? .distantPast) >= since }.map { ModuleTask(reminder: $0, module: module) }
        }
        recentlyDone = done.sorted { ($0.reminder.completionDate ?? .distantPast) > ($1.reminder.completionDate ?? .distantPast) }
    }
}

private struct BoardColumn: View {
    @Environment(AppModel.self) private var app
    let module: Module
    let open: [ModuleTask]
    let done: [ModuleTask]
    @ViewState private var quickTitle = ""
    @ViewState private var targeted = false

    enum Bucket: String, CaseIterable { case overdue = "Overdue", today = "Today", week = "This week", later = "Later", undated = "No date" }

    var body: some View {
        let color = module.color.color
        let groups = Dictionary(grouping: open) { bucket($0.reminder) }
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack(spacing: 8) {
                ModuleBadge(module: module, size: 26)
                Button { app.open(module, tab: .tasks) } label: {
                    Text(module.name).font(.app(.headline)).lineLimit(1)
                }
                .buttonStyle(.plain)
                Spacer()
                Text("\(open.count)").font(.app(.callout).weight(.semibold)).foregroundStyle(color)
            }
            Rectangle().fill(color.opacity(0.6)).frame(height: 2).clipShape(Capsule())

            // Quick add
            HStack(spacing: 6) {
                Image(systemName: "plus").foregroundStyle(color)
                TextField("Add task", text: $quickTitle)
                    .textFieldStyle(.plain)
                    .onSubmit(add)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(ThemeColors.raised.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            .disabled(app.calendar.reminderAccess != .granted)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Bucket.allCases, id: \.self) { bucket in
                        if let items = groups[bucket], !items.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(bucket.rawValue) · \(items.count)")
                                    .font(.app(.caption).weight(.semibold))
                                    .foregroundStyle(bucket == .overdue ? ThemeColors.swatch(.red) : .secondary)
                                ForEach(items) { BoardCard(task: $0) }
                            }
                        }
                    }
                    if open.isEmpty {
                        Text("Nothing open").font(.app(.callout)).foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity).padding(.vertical, 20)
                    }
                    if !done.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Done · \(done.count)").font(.app(.caption).weight(.semibold)).foregroundStyle(ThemeColors.swatch(.green))
                            ForEach(done) { BoardCard(task: $0) }
                        }
                    }
                }
                .padding(.bottom, 8)
            }
        }
        .padding(12)
        .frame(width: 300)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(targeted ? color.opacity(0.12) : ThemeColors.base.opacity(0.85)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(targeted ? color : ThemeColors.border, lineWidth: targeted ? 2 : 1))
        .dropDestination(for: String.self) { ids, _ in
            move(ids)
            return true
        } isTargeted: { targeted = $0 }
    }

    private func bucket(_ reminder: EKReminder) -> Bucket {
        guard let due = reminder.dueDate else { return .undated }
        let cal = Calendar.current
        if reminder.isOverdue { return .overdue }
        if cal.isDateInToday(due) { return .today }
        if due < cal.date(byAdding: .day, value: 7, to: cal.startOfDay(for: .now))! { return .week }
        return .later
    }

    private func add() {
        let title = quickTitle.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, let list = app.calendar.reminderList(for: module, create: true, modules: app.modules) else { return }
        let reminder = app.calendar.newReminder(in: list)
        reminder.title = title
        app.calendar.save(reminder)
        quickTitle = ""
    }

    /// Moves dropped tasks into this module's Reminders list.
    private func move(_ ids: [String]) {
        guard let list = app.calendar.reminderList(for: module, create: true, modules: app.modules) else { return }
        for id in ids {
            guard let reminder = app.calendar.store.calendarItem(withIdentifier: id) as? EKReminder,
                  reminder.calendar.calendarIdentifier != list.calendarIdentifier else { continue }
            reminder.calendar = list
            app.calendar.save(reminder)
        }
    }
}

/// A task as a card: checkbox, title, notes, due date and priority. Draggable to other columns.
private struct BoardCard: View {
    @Environment(AppModel.self) private var app
    let task: ModuleTask
    @ViewState private var hovering = false

    var body: some View {
        let reminder = task.reminder
        HStack(alignment: .top, spacing: 8) {
            TaskCheckbox(isDone: reminder.isCompleted, color: task.module.color.color) {
                withAnimation(.snappy) { app.toggle(reminder, module: task.module) }
            }
            .padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                Text(reminder.title ?? "Untitled")
                    .strikethrough(reminder.isCompleted)
                    .foregroundStyle(reminder.isCompleted ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)
                if let notes = reminder.notes, !notes.isEmpty {
                    Text(notes).font(.app(.caption)).foregroundStyle(.secondary).lineLimit(3)
                }
                HStack(spacing: 5) {
                    if let due = reminder.dueDate {
                        Chip(text: Format.due(due, hasTime: reminder.dueHasTime), systemImage: "calendar",
                             tint: reminder.isOverdue ? ThemeColors.swatch(.red) : .secondary)
                    }
                    if reminder.priority > 0 {
                        Chip(text: reminder.priority < 5 ? "High" : reminder.priority == 5 ? "Medium" : "Low",
                             systemImage: "exclamationmark", tint: reminder.priority <= 5 ? ThemeColors.swatch(.orange) : .secondary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hovering ? ThemeColors.raised : ThemeColors.raised.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(ThemeColors.border.opacity(0.7), lineWidth: 0.5))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { app.edit(reminder, module: task.module) }
        .draggable(reminder.calendarItemIdentifier)
        .contextMenu {
            Button(reminder.isCompleted ? "Mark as Not Done" : "Mark as Done") { app.toggle(reminder, module: task.module) }
            Button("Edit…") { app.edit(reminder, module: task.module) }
            Menu("Move to") {
                ForEach(app.activeModules.filter { $0.id != task.module.id }) { module in
                    Button(module.name) {
                        if let list = app.calendar.reminderList(for: module, create: true, modules: app.modules) {
                            reminder.calendar = list
                            app.calendar.save(reminder)
                        }
                    }
                }
            }
            Divider()
            Button("Delete", role: .destructive) { app.calendar.delete(reminder) }
        }
    }
}
