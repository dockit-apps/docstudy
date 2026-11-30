import EventKit
import SwiftUI

/// Semesters and the archive: create, edit and archive semesters, assign modules, restore archived ones.
struct SemestersView: View {
    @Environment(AppModel.self) private var app
    @ViewState private var semesterToDelete: Semester?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Text("Semesters").font(.app(size: 30, weight: .bold))
                    Spacer()
                    Button { app.sheet = .newSemester } label: { Label("New Semester", systemImage: "plus") }
                        .neutralButton(prominent: true)
                }

                if app.semesters.active.isEmpty {
                    EmptyState(symbol: "calendar.badge.clock", title: "No semesters yet",
                               detail: "Add a semester with its dates. Its modules' study blocks then only count between those dates.") {
                        Button { app.sheet = .newSemester } label: { Label("New Semester", systemImage: "plus") }.neutralButton(prominent: true)
                    }
                }
                ForEach(app.semesters.active) { semester in
                    SemesterCard(semester: semester)
                }

                let unassigned = app.modules.modules.filter { $0.semesterID == nil && !$0.isArchived }
                if !unassigned.isEmpty && !app.semesters.active.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader("Without semester", count: unassigned.count)
                        Text("These modules show in every semester. Assign them with the menu.")
                            .font(.app(.callout)).foregroundStyle(.secondary)
                        ForEach(unassigned) { ModuleArchiveRow(module: $0) }
                    }
                }

                archive
            }
            .padding(28)
            .frame(maxWidth: 1000, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Semesters & Archive")
        .confirmationDialog("Delete \(semesterToDelete?.name ?? "")?",
                            isPresented: Binding(get: { semesterToDelete != nil }, set: { if !$0 { semesterToDelete = nil } }),
                            presenting: semesterToDelete) { semester in
            Button("Delete Semester", role: .destructive) { deleteSemester(semester) }
        } message: { _ in
            Text("Its modules stay and show in every semester. Calendar entries aren't touched.")
        }
    }

    private var archive: some View {
        let archivedSemesters = app.semesters.sorted.filter(\.isArchived)
        let archivedModules = app.archivedModules
        return VStack(alignment: .leading, spacing: 12) {
            Divider().padding(.vertical, 6)
            Label("Archive", systemImage: "archivebox").font(.app(.title2).weight(.bold))
            if archivedSemesters.isEmpty && archivedModules.isEmpty {
                Text("Nothing archived. Archive a semester when it's over: its modules leave the sidebar, dashboard and board, but their files, tasks, study blocks and logs stay.")
                    .font(.app(.callout)).foregroundStyle(.secondary)
            }
            ForEach(archivedSemesters) { semester in
                let modules = app.modules.modules.filter { $0.semesterID == semester.id }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(semester.name).font(.app(.headline))
                            Text("\(semester.dateRange) · \(modules.count) modules").font(.app(.caption)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Restore") { app.setArchived(false, semester: semester.id) }.neutralButton()
                        Button(role: .destructive) { semesterToDelete = semester } label: { Image(systemName: "trash") }.neutralButton()
                    }
                    ForEach(modules) { ModuleArchiveRow(module: $0, insideArchivedSemester: true) }
                }
                .padding(14)
                .cardSurface(cornerRadius: 14)
            }
            let loose = archivedModules.filter { app.semesters.semester(id: $0.semesterID)?.isArchived != true }
            if !loose.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Archived modules").font(.app(.headline))
                    ForEach(loose) { ModuleArchiveRow(module: $0) }
                }
                .padding(14)
                .cardSurface(cornerRadius: 14)
            }
        }
    }

    private func deleteSemester(_ semester: Semester) {
        for var module in app.modules.modules where module.semesterID == semester.id {
            module.semesterID = nil
            app.modules.update(module)
        }
        if app.selectedSemesterID == semester.id { app.selectedSemesterID = nil }
        app.semesters.delete(id: semester.id)
    }
}

private struct SemesterCard: View {
    @Environment(AppModel.self) private var app
    let semester: Semester

    var body: some View {
        let modules = app.modules.modules.filter { $0.semesterID == semester.id && !$0.isArchived }
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(semester.name).font(.app(.title3).weight(.bold))
                        if semester.isCurrent { Chip(text: "Current", tint: ThemeColors.swatch(.green)) }
                        if app.selectedSemesterID == semester.id { Chip(text: "Shown", systemImage: "eye", tint: ThemeColors.accent) }
                        let ects = modules.reduce(0) { $0 + ($1.credits ?? 0) }
                        if ects > 0 { Chip(text: "\(GradeFormat.grade(ects)) ECTS", systemImage: "checkmark.seal", tint: ThemeColors.swatch(.green)) }
                    }
                    Text(semester.dateRange).font(.app(.callout)).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Show") { app.selectedSemesterID = semester.id; app.route = .dashboard }
                    .neutralButton()
                    .disabled(app.selectedSemesterID == semester.id)
                Button { app.sheet = .editSemester(semester.id) } label: { Label("Edit", systemImage: "pencil") }.neutralButton()
                Button { app.setArchived(true, semester: semester.id) } label: { Label("Archive", systemImage: "archivebox") }.neutralButton()
            }
            ProgressView(value: semester.progress).tint(ThemeColors.accent)
            if modules.isEmpty {
                Text("No modules yet. Create one with ⌘N while this semester is shown, or assign existing ones.")
                    .font(.app(.callout)).foregroundStyle(.secondary)
            } else {
                FlowLayout(spacing: 6) {
                    ForEach(modules) { module in
                        Button { app.open(module) } label: {
                            Chip(text: module.name, systemImage: module.symbol, tint: module.color.color)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { ModuleSemesterMenu(module: module) }
                    }
                }
            }
        }
        .padding(16)
        .cardSurface(cornerRadius: 16)
    }
}

private struct ModuleArchiveRow: View {
    @Environment(AppModel.self) private var app
    let module: Module
    var insideArchivedSemester = false

    var body: some View {
        HStack(spacing: 10) {
            ModuleBadge(module: module, size: 24)
            Text(module.name)
            if module.isArchived { Chip(text: "Archived", systemImage: "archivebox", tint: .secondary) }
            Spacer()
            if module.isArchived {
                Button("Restore") { app.setArchived(false, module: module.id) }.neutralButton()
            } else if !insideArchivedSemester {
                Menu("Move…") { ModuleSemesterMenu(module: module) }.fixedSize()
            }
        }
        .padding(.vertical, 4)
    }
}

/// Menu items to assign a module to a semester or archive it.
struct ModuleSemesterMenu: View {
    @Environment(AppModel.self) private var app
    let module: Module

    var body: some View {
        Menu("Semester") {
            ForEach(app.semesters.active) { semester in
                Button {
                    var updated = module
                    updated.semesterID = semester.id
                    app.modules.update(updated)
                } label: {
                    if module.semesterID == semester.id { Label(semester.name, systemImage: "checkmark") } else { Text(semester.name) }
                }
            }
            Divider()
            Button("No Semester") {
                var updated = module
                updated.semesterID = nil
                app.modules.update(updated)
            }
        }
        Button(module.isArchived ? "Restore Module" : "Archive Module") { app.setArchived(!module.isArchived, module: module.id) }
    }
}

// MARK: - Editor

struct SemesterEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let original: Semester?
    @ViewState private var semester: Semester
    /// New semester: put the modules that have no semester into it.
    @ViewState private var adoptUnassigned = true
    /// End weekly study blocks of the semester's modules at the last day.
    @ViewState private var trimSeries = true
    @ViewState private var result: String?

    init(semester: Semester?) {
        original = semester
        let cal = Calendar.current
        let start = cal.startOfDay(for: .now)
        _semester = ViewState(wrappedValue: semester ?? Semester(name: "", start: start, end: cal.date(byAdding: .month, value: 4, to: start)!))
    }

    private var unassigned: [Module] { app.modules.modules.filter { $0.semesterID == nil && !$0.isArchived } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(original == nil ? "New Semester" : "Edit Semester").font(.app(.title2).weight(.bold))
            Form {
                TextField("Name", text: $semester.name, prompt: Text("HS 2026"))
                DatePicker("First day", selection: $semester.start, displayedComponents: .date)
                DatePicker("Last day", selection: $semester.end, in: semester.start..., displayedComponents: .date)
                if original == nil && !unassigned.isEmpty {
                    Toggle("Add the \(unassigned.count) modules without semester (\(unassigned.map(\.name).joined(separator: ", ")))", isOn: $adoptUnassigned)
                }
                Toggle("End repeating study blocks on the last day", isOn: $trimSeries)
                Text("Study blocks of this semester's modules only count between these dates. With the switch on, weekly series that run past the last day are ended in your calendar.")
                    .font(.app(.caption)).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .frame(height: 290)

            HStack {
                if let result { Text(result).font(.app(.callout)).foregroundStyle(.secondary) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).neutralButton()
                Button(original == nil ? "Create Semester" : "Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .neutralButton(prominent: true)
                    .disabled(semester.name.trimmingCharacters(in: .whitespaces).isEmpty || semester.end < semester.start)
            }
        }
        .padding(24)
        .frame(width: 520)
        .background(ThemeColors.base)
    }

    private func save() {
        semester.name = semester.name.trimmingCharacters(in: .whitespaces)
        if original == nil {
            app.semesters.add(semester)
            if adoptUnassigned {
                for var module in unassigned {
                    module.semesterID = semester.id
                    app.modules.update(module)
                }
            }
            app.selectedSemesterID = semester.id
        } else {
            app.semesters.update(semester)
        }
        if trimSeries { trimStudyBlocks() }
        dismiss()
    }

    /// Ends weekly study-block series of this semester's modules on the semester's last day.
    private func trimStudyBlocks() {
        let ids = Set(app.modules.modules.filter { $0.semesterID == semester.id }.map(\.id))
        guard !ids.isEmpty else { return }
        let store = app.calendar.store
        let cal = Calendar.current
        // Occurrences after the end, grouped by series.
        let after = store.events(matching: store.predicateForEvents(withStart: semester.endExclusive,
                                                                    end: cal.date(byAdding: .year, value: 1, to: semester.endExclusive)!,
                                                                    calendars: nil))
        var seen = Set<String>()
        for event in after where event.hasRecurrenceRules && event.isStudyBlock
            && !Set(event.moduleIDs).isDisjoint(with: ids) && event.calendar.allowsContentModifications
            && seen.insert(event.calendarItemIdentifier).inserted {
            guard let master = store.calendarItem(withIdentifier: event.calendarItemIdentifier) as? EKEvent,
                  let rule = master.recurrenceRules?.first, master.startDate < semester.endExclusive else { continue }
            let trimmed = EKRecurrenceRule(recurrenceWith: rule.frequency, interval: rule.interval,
                                           daysOfTheWeek: rule.daysOfTheWeek, daysOfTheMonth: rule.daysOfTheMonth,
                                           monthsOfTheYear: rule.monthsOfTheYear, weeksOfTheYear: rule.weeksOfTheYear,
                                           daysOfTheYear: rule.daysOfTheYear, setPositions: rule.setPositions,
                                           end: EKRecurrenceEnd(end: cal.date(bySettingHour: 23, minute: 59, second: 0, of: semester.end)!))
            master.recurrenceRules = [trimmed]
            _ = app.calendar.save(master, span: .futureEvents)
        }
    }
}
