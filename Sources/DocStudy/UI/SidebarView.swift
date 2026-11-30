import EventKit
import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var app
    @ViewState private var openCounts: [UUID: Int] = [:]
    @ViewState private var activeBlock: EKEvent?
    @ViewState private var moduleToDelete: Module?

    var body: some View {
        let selection = Binding<AppModel.Route?>(
            get: { app.route },
            set: { if let route = $0 { app.route = route } }
        )
        List(selection: selection) {
            Section {
                Label("Dashboard", systemImage: "rectangle.3.group").tag(AppModel.Route.dashboard)
                Label("Calendar", systemImage: "calendar").tag(AppModel.Route.calendar)
                Label("Task Board", systemImage: "square.grid.3x1.below.line.grid.1x2").tag(AppModel.Route.board)
                Label("Study Blocks", systemImage: "brain.head.profile").tag(AppModel.Route.blocks)
                Label("Grades", systemImage: "graduationcap").tag(AppModel.Route.grades)
            }

            if let block = activeBlock {
                Section(block.isAllDay ? "Study Day" : block.isNow ? "Studying Now" : "Next Study Block") {
                    BlockSidebarRow(event: block).tag(AppModel.Route.block(BlockRef(block)))
                }
            }

            Section {
                ForEach(app.activeModules) { module in
                    ModuleSidebarRow(module: module, openTasks: openCounts[module.id] ?? 0)
                        .tag(AppModel.Route.module(module.id))
                        .contextMenu {
                            Button("New Study Block…") { app.newStudyBlock(module: module) }
                            Button("New Task…") { app.newReminder(module: module) }
                            Divider()
                            Button("Edit Module…") { app.sheet = .editModule(module.id) }
                            ModuleSemesterMenu(module: module)
                            Divider()
                            Button("Delete Module…", role: .destructive) { moduleToDelete = module }
                        }
                        .dropDestination(for: URL.self) { urls, _ in
                            let folders = urls.filter(\.hasDirectoryPath)
                            app.modules.addFolders(folders, to: module.id)
                            return !folders.isEmpty
                        }
                }
                .onMove { app.moveActiveModules(from: $0, to: $1) }
            } header: {
                HStack {
                    Text("Modules")
                    Spacer()
                        Menu {
                        Button("New Module…") { app.sheet = .newModule }
                        Button("Set Up from Calendar…") { app.sheet = .importCalendar }
                    } label: { Image(systemName: "plus") }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("New Module (⌘N)")
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { SemesterSwitcher().padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 4) }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(ThemeColors.deep.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if app.activeModules.isEmpty {
                VStack(spacing: 8) {
                Button { app.sheet = .newModule } label: {
                    Label("Create your first module", systemImage: "plus.circle.fill")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .neutralButton(prominent: true)
                .padding(.horizontal, 12)
                .padding(.top, 12)
                Button { app.sheet = .importCalendar } label: {
                    Label("Set up from calendar", systemImage: "calendar.badge.checkmark")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .neutralButton()
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
                }
            }
        }
        .task(id: app.calendar.revision) { await reload() }
        .task {
            // Re-check the running block every minute so "Now" moves on by itself.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                activeBlock = app.calendar.currentOrNextBlock()
            }
        }
        .confirmationDialog(
            "Delete \(moduleToDelete?.name ?? "module")?",
            isPresented: Binding(get: { moduleToDelete != nil }, set: { if !$0 { moduleToDelete = nil } }),
            presenting: moduleToDelete
        ) { module in
            Button("Delete Module", role: .destructive) { app.deleteModule(id: module.id) }
        } message: { _ in
            Text("Your folders, its Reminders list and its calendar events are kept.")
        }
    }

    private func reload() async {
        activeBlock = app.calendar.currentOrNextBlock()
        let tasks = await app.calendar.openTasks(modules: app.activeModules)
        openCounts = Dictionary(grouping: tasks, by: \.module.id).mapValues(\.count)
    }
}

private struct ModuleSidebarRow: View {
    let module: Module
    let openTasks: Int

    var body: some View {
        HStack(spacing: 9) {
            ModuleBadge(module: module, size: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text(module.name).lineLimit(1)
                if !module.code.isEmpty {
                    Text(module.code).font(.app(.caption)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if openTasks > 0 {
                Text("\(openTasks)").font(.app(.caption)).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct BlockSidebarRow: View {
    @Environment(AppModel.self) private var app
    let event: EKEvent

    var body: some View {
        let module = app.module(for: event)
        HStack(spacing: 9) {
            if let module { ModuleBadge(module: module, size: 22) }
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title ?? "Study Block").lineLimit(1)
                Text(Format.timeRange(event.startDate, event.endDate, allDay: event.isAllDay))
                    .font(.app(.caption)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            // Running Pomodoro of this block.
            if app.pomodoro.isRunning(for: BlockRef(event)) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let s = Int(app.pomodoro.timeLeft(at: context.date).rounded(.up))
                    Text(String(format: "%d:%02d", s / 60, s % 60))
                        .font(.app(.caption).monospacedDigit())
                        .foregroundStyle(app.pomodoro.phase.isBreak ? ThemeColors.swatch(.green) : ThemeColors.swatch(.red))
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// Picks which semester the app shows; also leads to semester management and the archive.
private struct SemesterSwitcher: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Menu {
            ForEach(app.semesters.active) { semester in
                Button {
                    app.selectedSemesterID = semester.id
                } label: {
                    if app.selectedSemesterID == semester.id {
                        Label(semester.name + (semester.isCurrent ? " (current)" : ""), systemImage: "checkmark")
                    } else {
                        Text(semester.name + (semester.isCurrent ? " (current)" : ""))
                    }
                }
            }
            Button {
                app.selectedSemesterID = nil
            } label: {
                if app.selectedSemesterID == nil { Label("All Semesters", systemImage: "checkmark") } else { Text("All Semesters") }
            }
            Divider()
            Button("New Semester…") { app.sheet = .newSemester }
            Button("Semesters & Archive") { app.route = .semesters }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "calendar.badge.clock").foregroundStyle(ThemeColors.accent)
                VStack(alignment: .leading, spacing: 0) {
                    Text(app.selectedSemester?.name ?? (app.semesters.active.isEmpty ? "No semester" : "All semesters"))
                        .font(.app(.headline))
                    if let semester = app.selectedSemester {
                        Text(semester.dateRange).font(.app(.caption2)).foregroundStyle(.secondary)
                    } else if app.semesters.active.isEmpty {
                        Text("Add one to group modules").font(.app(.caption2)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.app(.caption)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 10))
    }
}
