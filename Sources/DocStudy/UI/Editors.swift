import EventKit
import SwiftUI

// MARK: - Module

struct ModuleEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let original: Module?
    @ViewState private var module: Module
    private let isNewModule: Bool

    init(module: Module?) {
        original = module
        _module = ViewState(wrappedValue: module ?? Module(name: ""))
        isNewModule = module == nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                ModuleBadge(module: module, size: 40)
                Text(original == nil ? "New Module" : "Edit Module").font(.app(.title2).weight(.bold))
            }

            Form {
                TextField("Name", text: $module.name, prompt: Text("Linear Algebra"))
                TextField("Code", text: $module.code, prompt: Text("MAT-201 (optional)"))
                TextField("ECTS", value: $module.credits, format: .number, prompt: Text("e.g. 6"))
                Toggle("Pass / fail (no grade)", isOn: $module.isPassFail)
                Picker("Semester", selection: $module.semesterID) {
                    Text("None (show in every semester)").tag(UUID?.none)
                    ForEach(app.semesters.active) { Text("\($0.name)  ·  \($0.dateRange)").tag(Optional($0.id)) }
                }
            }
            .formStyle(.columns)

            VStack(alignment: .leading, spacing: 8) {
                Text("Color").font(.app(.callout)).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    ForEach(ModuleColor.allCases) { color in
                        Button { module.color = color } label: {
                            Circle().fill(color.color).frame(width: 22, height: 22)
                                .overlay(Circle().strokeBorder(ThemeColors.text, lineWidth: module.color == color ? 2 : 0).padding(-3))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Symbol").font(.app(.callout)).foregroundStyle(.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 6), count: 12), spacing: 6) {
                    ForEach(ModuleSymbols.all, id: \.self) { symbol in
                        Button { module.symbol = symbol } label: {
                            Image(systemName: symbol)
                                .frame(width: 34, height: 30)
                                .background(module.symbol == symbol ? module.color.color.opacity(0.25) : ThemeColors.raised.opacity(0.5),
                                            in: RoundedRectangle(cornerRadius: 7))
                                .foregroundStyle(module.symbol == symbol ? module.color.color : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Folders").font(.app(.callout)).foregroundStyle(.secondary)
                    Spacer()
                    Button { pickFolders() } label: { Label("Add…", systemImage: "plus") }.neutralButton()
                }
                if module.folders.isEmpty {
                    Text("No folders yet. Add them now or later, or drop folders here.")
                        .font(.app(.caption)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .cardSurface(cornerRadius: 10)
                } else {
                    VStack(spacing: 0) {
                        ForEach(module.folders, id: \.self) { path in
                            HStack(spacing: 8) {
                                Image(nsImage: FileBrowser.icon(for: URL(fileURLWithPath: path))).resizable().frame(width: 16, height: 16)
                                Text((path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Button { module.folders.removeAll { $0 == path } } label: { Image(systemName: "minus.circle") }
                                    .buttonStyle(.plain).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 7)
                        }
                    }
                    .cardSurface(cornerRadius: 10)
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                add(urls.filter(\.hasDirectoryPath))
                return true
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).neutralButton()
                Button(original == nil ? "Create Module" : "Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .neutralButton(prominent: true)
                    .disabled(module.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 520)
        .background(ThemeColors.base)
        .onAppear { if isNewModule && module.semesterID == nil { module.semesterID = app.defaultSemester?.id } }
    }

    private func pickFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        if panel.runModal() == .OK { add(panel.urls) }
    }

    private func add(_ urls: [URL]) {
        for url in urls where !module.folders.contains(url.standardizedFileURL.path) {
            module.folders.append(url.standardizedFileURL.path)
        }
    }

    private func save() {
        module.name = module.name.trimmingCharacters(in: .whitespaces)
        module.code = module.code.trimmingCharacters(in: .whitespaces)
        if original == nil {
            app.modules.add(module)
            app.open(module, tab: .files)
        } else {
            app.modules.update(module)
            app.calendar.syncList(for: module)
        }
        dismiss()
    }
}

// MARK: - Event / study block

struct EventEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @ViewState private var draft: EventDraft
    @ViewState private var confirmDelete = false
    /// Apply the changes to every later block with the same title and modules too.
    @ViewState private var applyToFollowing = false
    /// The values before editing, to work out what changed.
    @ViewState private var original: Snapshot?
    /// Later occurrences with the same title and modules, and one event per other series among them.
    @ViewState private var followingCount = 0
    @ViewState private var otherSeries: [EKEvent] = []
    @FocusState private var titleFocused: Bool
    /// Once the title is typed in (or the block already exists) it no longer follows the modules.
    @ViewState private var titleEdited = false

    fileprivate struct Snapshot {
        var title: String, start: Date, end: Date, location: String, notes: String
        var moduleIDs: [UUID], isBlock: Bool, calendarID: String?
    }

    init(draft: EventDraft) { _draft = ViewState(wrappedValue: draft) }

    private var selectedModules: [Module] { draft.moduleIDs.compactMap(app.modules.module(id:)) }
    private var selectedModule: Module? { selectedModules.first }

    /// "Study: LAG + ALGD"
    private var defaultTitle: String {
        selectedModules.isEmpty ? "Study" : "Study: " + selectedModules.map(\.name).joined(separator: " + ")
    }

    private var isNew: Bool { draft.existingID == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: draft.isStudyBlock ? "brain.head.profile" : "calendar")
                    .font(.app(size: 20, weight: .semibold))
                    .foregroundStyle(selectedModule?.color.color ?? ThemeColors.accent)
                Text(isNew ? (draft.isStudyBlock ? "New Study Block" : "New Event") : (draft.isStudyBlock ? "Study Block" : "Event"))
                    .font(.app(.title2).weight(.bold))
                Spacer()
                Picker("", selection: $draft.isStudyBlock) {
                    Text("Study Block").tag(true)
                    Text("Event").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }

            AccessBanner(reminders: false)

            Form {
                // Label above the chips: as a LabeledContent value they could wrap past their row.
                VStack(alignment: .leading, spacing: 8) {
                    Text(draft.isStudyBlock ? "Modules" : "Module")
                    ModuleChooser(selection: $draft.moduleIDs, allowsMultiple: draft.isStudyBlock)
                }
                TextField("Title", text: Binding(
                    get: { draft.title },
                    set: { draft.title = $0; titleEdited = true }
                ), prompt: Text(draft.isStudyBlock ? "Study" : "Lecture, exam, meeting…"))
                    .focused($titleFocused)
                Picker("Calendar", selection: $draft.calendarID) {
                    ForEach(app.calendar.writableCalendars, id: \.calendarIdentifier) { calendar in
                        Label {
                            Text("\(calendar.title)  ·  \(calendar.source.title)")
                        } icon: {
                            Image(systemName: "circle.fill").foregroundStyle(Color(cgColor: calendar.cgColor))
                        }
                        .tag(Optional(calendar.calendarIdentifier))
                    }
                }
                Toggle(draft.isStudyBlock ? "All day (no fixed time)" : "All day", isOn: $draft.isAllDay)
                    .onChange(of: draft.isAllDay) { _, allDay in
                        let cal = Calendar.current
                        if allDay {
                            draft.start = cal.startOfDay(for: draft.start)
                            draft.end = max(cal.startOfDay(for: draft.end), draft.start)
                        } else if draft.end <= draft.start {
                            draft.start = cal.date(bySettingHour: 9, minute: 0, second: 0, of: draft.start) ?? draft.start
                            draft.end = draft.start.addingTimeInterval(90 * 60)
                        }
                    }
                DatePicker("Starts", selection: $draft.start, displayedComponents: draft.isAllDay ? [.date] : [.date, .hourAndMinute])
                    .onChange(of: draft.start) { old, new in
                        // Keep the duration when the start moves.
                        draft.end = new.addingTimeInterval(draft.end.timeIntervalSince(old))
                    }
                DatePicker("Ends", selection: $draft.end, in: draft.start..., displayedComponents: draft.isAllDay ? [.date] : [.date, .hourAndMinute])
                if draft.isStudyBlock && !draft.isAllDay {
                    HStack {
                        Text("Length")
                        Spacer()
                        ForEach([45, 60, 90, 120], id: \.self) { minutes in
                            Button("\(minutes) min") { draft.end = draft.start.addingTimeInterval(Double(minutes) * 60) }
                                .neutralButton()
                        }
                    }
                }
                if isNew {
                    Toggle("Repeat every week", isOn: $draft.repeatWeekly)
                    if draft.repeatWeekly {
                        DatePicker("Until", selection: $draft.repeatUntil, in: draft.start..., displayedComponents: [.date])
                    }
                }
                if !isNew && followingCount > 0 {
                    Picker("Apply changes to", selection: $applyToFollowing) {
                        Text(draft.isStudyBlock ? "Only this block" : "Only this event").tag(false)
                        Text("This and all \(followingCount) following “\(original?.title ?? "")”").tag(true)
                    }
                    .pickerStyle(.radioGroup)
                }
                TextField("Location", text: $draft.location, prompt: Text("Library, room…"))
                TextField("Notes", text: $draft.notes, prompt: Text(draft.isStudyBlock ? "Goal for this block" : "Notes"), axis: .vertical)
                    .lineLimit(3...6)
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .frame(height: (draft.isStudyBlock ? 520 : 470) + (!isNew && followingCount > 0 ? 60 : 0))

            HStack {
                if !isNew {
                    Button("Delete", role: .destructive) { confirmDelete = true }.neutralButton()
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).neutralButton()
                Button(isNew ? "Add to Calendar" : "Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .neutralButton(prominent: true)
                    .disabled(!canSave)
            }
        }
        .padding(24)
        .frame(width: 560)
        .background(ThemeColors.base)
        .onAppear {
            if draft.calendarID == nil { draft.calendarID = app.calendar.defaultCalendar?.calendarIdentifier ?? app.calendar.writableCalendars.first?.calendarIdentifier }
            if draft.isStudyBlock && draft.moduleIDs.isEmpty, let first = app.activeModules.first { draft.moduleIDs = [first.id] }
            loadFollowing()
            // A new study block starts with a real, editable title ("Study: LAG + ALGD").
            titleEdited = !isNew || !draft.title.isEmpty
            if !titleEdited && draft.isStudyBlock { draft.title = defaultTitle }
            if isNew { titleFocused = true }
        }
        .onChange(of: draft.moduleIDs) {
            if !titleEdited && draft.isStudyBlock { draft.title = defaultTitle }
        }
        .onChange(of: draft.isStudyBlock) { _, isBlock in
            if !titleEdited { draft.title = isBlock ? defaultTitle : "" }
            if isBlock {
                if draft.moduleIDs.isEmpty, let first = app.activeModules.first { draft.moduleIDs = [first.id] }
            } else if draft.moduleIDs.count > 1 {
                draft.moduleIDs = Array(draft.moduleIDs.prefix(1))
            }
        }
        .confirmationDialog("Delete this \(draft.isStudyBlock ? "study block" : "event")?", isPresented: $confirmDelete) {
            if followingCount > 0 {
                Button("Delete Only This", role: .destructive) { delete(span: .thisEvent) }
                Button("Delete This and \(followingCount) Following", role: .destructive) { delete(span: .futureEvents) }
            } else {
                Button("Delete", role: .destructive) { delete(span: .thisEvent) }
            }
        } message: {
            Text("It's removed from your calendar.")
        }
    }

    private var canSave: Bool {
        guard app.calendar.eventAccess == .granted, draft.calendarID != nil, draft.end >= draft.start else { return false }
        if draft.isStudyBlock { return selectedModule != nil }
        return !draft.title.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func save() {
        let cal = app.calendar
        let event = existingEvent ?? cal.newEvent()
        let title = draft.title.trimmingCharacters(in: .whitespaces)
        event.title = title.isEmpty ? defaultTitle : title
        event.isAllDay = draft.isAllDay
        event.startDate = draft.start
        event.endDate = draft.end
        event.location = draft.location.isEmpty ? nil : draft.location
        if let id = draft.calendarID, let calendar = cal.store.calendar(withIdentifier: id) { event.calendar = calendar }
        let ids = selectedModules.map(\.id)
        event.setLink(ids.isEmpty ? nil : EventLink(moduleIDs: ids, isBlock: draft.isStudyBlock), userNotes: draft.notes)
        if draft.isStudyBlock && !draft.isAllDay && event.alarms?.isEmpty ?? true {
            event.addAlarm(EKAlarm(relativeOffset: -5 * 60))
        }
        if draft.existingID == nil && draft.repeatWeekly {
            event.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .weekly, interval: 1,
                                                     end: EKRecurrenceEnd(end: endOfDay(draft.repeatUntil))))
        }
        // A repeating block changes from here on only when asked; EventKit shifts the later
        // occurrences by the same amount.
        let following = applyToFollowing && !isNew
        guard cal.save(event, span: following && event.hasRecurrenceRules ? .futureEvents : .thisEvent) else { return }
        if following, let original {
            for other in otherSeries { applyChanges(from: original, to: other) }
        }
        dismiss()
    }

    /// Copies what was changed in this editor onto another block: time shift and length,
    /// title, location, notes, modules and calendar. Unchanged fields keep the other block's value.
    private func applyChanges(from original: Snapshot, to other: EKEvent) {
        let shift = draft.start.timeIntervalSince(original.start)
        if shift != 0 || draft.end.timeIntervalSince(draft.start) != original.end.timeIntervalSince(original.start) {
            let start = other.startDate.addingTimeInterval(shift)
            other.startDate = start
            other.endDate = start.addingTimeInterval(draft.end.timeIntervalSince(draft.start))
        }
        let title = draft.title.trimmingCharacters(in: .whitespaces)
        if title != original.title { other.title = title.isEmpty ? defaultTitle : title }
        if draft.location != original.location { other.location = draft.location.isEmpty ? nil : draft.location }
        if draft.calendarID != original.calendarID, let id = draft.calendarID, let calendar = app.calendar.store.calendar(withIdentifier: id) {
            other.calendar = calendar
        }
        let notes = draft.notes != original.notes ? draft.notes : other.userNotes
        let ids = Set(draft.moduleIDs) != Set(original.moduleIDs) || draft.isStudyBlock != original.isBlock ? selectedModules.map(\.id) : other.moduleIDs
        other.setLink(ids.isEmpty ? nil : EventLink(moduleIDs: ids, isBlock: draft.isStudyBlock), userNotes: notes)
        _ = app.calendar.save(other, span: other.hasRecurrenceRules ? .futureEvents : .thisEvent)
    }

    /// Finds later blocks with the same title and modules (next 12 months): the rest of this
    /// series plus other series or single events, e.g. a second weekly "LAG" slot.
    private func loadFollowing() {
        guard let event = existingEvent else { return }
        original = Snapshot(title: event.title ?? "", start: event.startDate, end: event.endDate, location: event.location ?? "",
                            notes: event.userNotes, moduleIDs: event.moduleIDs, isBlock: event.isStudyBlock,
                            calendarID: event.calendar?.calendarIdentifier)
        let start: Date = event.startDate
        let later = app.calendar.store.events(matching: app.calendar.store.predicateForEvents(
            withStart: start.addingTimeInterval(60), end: Calendar.current.date(byAdding: .year, value: 1, to: start)!, calendars: nil))
            .filter { $0.title == event.title && Set($0.moduleIDs) == Set(event.moduleIDs) && $0.calendar.allowsContentModifications }
            .sorted { $0.startDate < $1.startDate }
        followingCount = later.count
        var seen: Set<String> = [event.eventIdentifier]
        otherSeries = later.filter { seen.insert($0.eventIdentifier).inserted }
    }

    private func delete(span: EKSpan) {
        if let event = existingEvent {
            if case .block(let ref) = app.route, ref.id == event.eventIdentifier { app.route = .dashboard }
            let others = span == .futureEvents ? otherSeries : []
            app.calendar.delete(event, span: event.hasRecurrenceRules ? span : .thisEvent)
            for other in others { app.calendar.delete(other, span: other.hasRecurrenceRules ? .futureEvents : .thisEvent) }
        }
        dismiss()
    }

    /// The edited occurrence (not the first one of a repeating series).
    private var existingEvent: EKEvent? {
        guard let id = draft.existingID else { return nil }
        if let occurrence = draft.occurrence { return app.calendar.event(BlockRef(id: id, occurrence: occurrence)) }
        return app.calendar.event(withIdentifier: id)
    }

    private func endOfDay(_ date: Date) -> Date {
        Calendar.current.date(bySettingHour: 23, minute: 59, second: 0, of: date) ?? date
    }
}

/// Module chips to toggle; several at once for study blocks.
struct ModuleChooser: View {
    @Environment(AppModel.self) private var app
    @Binding var selection: [UUID]
    let allowsMultiple: Bool

    var body: some View {
        FlowLayout(spacing: 6) {
            if !allowsMultiple {
                chip(title: "None", color: .secondary, symbol: nil, selected: selection.isEmpty) { selection = [] }
            }
            ForEach(app.activeModules) { module in
                chip(title: module.name, color: module.color.color, symbol: module.symbol, selected: selection.contains(module.id)) {
                    if allowsMultiple {
                        if let index = selection.firstIndex(of: module.id) {
                            if selection.count > 1 { selection.remove(at: index) }
                        } else {
                            selection.append(module.id)
                        }
                    } else {
                        selection = [module.id]
                    }
                }
            }
        }
    }

    private func chip(title: String, color: Color, symbol: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.app(.callout).weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? color : .secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(selected ? color.opacity(0.18) : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? color.opacity(0.6) : ThemeColors.border, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Lays children out in rows, wrapping to the next row when full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    /// Width used when the parent doesn't propose one, so measuring and placing wrap the same way.
    var fallbackWidth: CGFloat = 460

    private func width(for proposal: ProposedViewSize) -> CGFloat {
        guard let width = proposal.width, width.isFinite, width > 0 else { return fallbackWidth }
        return width
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let available = width(for: proposal)
        let rows = arrange(width: available, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: available, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let last = rows[rows.count - 1]
            if !last.indices.isEmpty, last.width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}

// MARK: - Reminder

struct ReminderEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @ViewState private var draft: ReminderDraft

    init(draft: ReminderDraft) { _draft = ViewState(wrappedValue: draft) }

    private var module: Module? { app.modules.module(id: draft.moduleID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                if let module { ModuleBadge(module: module, size: 34) }
                Text(draft.existingID == nil ? "New Task" : "Task").font(.app(.title2).weight(.bold))
            }
            AccessBanner(reminders: true)
            Form {
                Picker("Module", selection: $draft.moduleID) {
                    ForEach(app.activeModules) { Text($0.displayName).tag($0.id) }
                }
                TextField("Title", text: $draft.title, prompt: Text("Exercise sheet 4"))
                TextField("Notes", text: $draft.notes, axis: .vertical).lineLimit(2...5)
                Toggle("Due date", isOn: $draft.hasDue)
                if draft.hasDue {
                    Toggle("At a time", isOn: $draft.dueHasTime)
                    DatePicker("Due", selection: $draft.due, displayedComponents: draft.dueHasTime ? [.date, .hourAndMinute] : [.date])
                }
                Picker("Priority", selection: $draft.priority) {
                    Text("None").tag(0)
                    Text("Low").tag(9)
                    Text("Medium").tag(5)
                    Text("High").tag(1)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .frame(height: draft.hasDue ? 330 : 260)

            HStack {
                if let reminder = existing {
                    Button("Delete", role: .destructive) { app.calendar.delete(reminder); dismiss() }.neutralButton()
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).neutralButton()
                Button(draft.existingID == nil ? "Add Task" : "Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .neutralButton(prominent: true)
                    .disabled(draft.title.trimmingCharacters(in: .whitespaces).isEmpty || app.calendar.reminderAccess != .granted)
            }
        }
        .padding(24)
        .frame(width: 480)
        .background(ThemeColors.base)
    }

    private var existing: EKReminder? {
        draft.existingID.flatMap { app.calendar.store.calendarItem(withIdentifier: $0) as? EKReminder }
    }

    private func save() {
        guard let module, let list = app.calendar.reminderList(for: module, create: true, modules: app.modules) else { return }
        let reminder = existing ?? app.calendar.newReminder(in: list)
        reminder.calendar = list
        reminder.title = draft.title.trimmingCharacters(in: .whitespaces)
        reminder.notes = draft.notes.isEmpty ? nil : draft.notes
        reminder.priority = draft.priority
        reminder.setDue(draft.hasDue ? draft.due : nil, withTime: draft.dueHasTime)
        app.calendar.save(reminder)
        dismiss()
    }
}
