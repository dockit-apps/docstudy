import EventKit
import SwiftUI

/// Management page for study blocks: recurring slots, the upcoming plan and the history.
struct BlocksView: View {
    @Environment(AppModel.self) private var app
    @ViewState private var tab: Tab = .slots
    @ViewState private var moduleFilter: UUID?
    @ViewState private var upcoming: [EKEvent] = []
    @ViewState private var past: [EKEvent] = []
    @ViewState private var slotToDelete: Slot?

    enum Tab: String, CaseIterable, Identifiable {
        case slots = "Slots", plan = "Plan", history = "History"
        var id: String { rawValue }
    }

    /// Blocks that repeat at the same weekday and time with the same title and modules,
    /// whether they're one repeating series or separate events.
    struct Slot: Identifiable {
        let id: String
        let title: String
        let moduleIDs: [UUID]
        let label: String
        let upcoming: [EKEvent]
        let past: [EKEvent]
        var next: EKEvent? { upcoming.first }
        var plannedMinutes: Double { upcoming.reduce(0) { $0 + $1.plannedMinutes } }
    }

    private var filteredUpcoming: [EKEvent] { filter(upcoming) }
    private var filteredPast: [EKEvent] { filter(past) }

    var body: some View {
        @Bindable var app = app
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                AccessBanner(reminders: false)
                switch tab {
                case .slots: slotsList
                case .plan: planList
                case .history: historyList
                }
            }
            .padding(28)
            .frame(maxWidth: 1200, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Study Blocks")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 280)
            }
            ToolbarItem(placement: .primaryAction) {
                Button { app.newStudyBlock(module: moduleFilter.flatMap(app.modules.module(id:))) } label: {
                    Label("New Study Block", systemImage: "plus")
                }
            }
        }
        .task(id: app.calendar.revision) { reload() }
        .confirmationDialog("Delete all upcoming “\(slotToDelete?.title ?? "")” blocks?",
                            isPresented: Binding(get: { slotToDelete != nil }, set: { if !$0 { slotToDelete = nil } }),
                            presenting: slotToDelete) { slot in
            Button("Delete \(slot.upcoming.count) Blocks", role: .destructive) { delete(slot) }
        } message: { slot in
            Text("\(slot.label). They're removed from your calendar. Past blocks and their log stay.")
        }
    }

    // MARK: Header

    private var header: some View {
        let cal = Calendar.current
        let weekEnd = cal.date(byAdding: .day, value: 7, to: cal.startOfDay(for: .now))!
        let thisWeek = filteredUpcoming.filter { $0.startDate < weekEnd }
        let weekMinutes = thisWeek.reduce(0) { $0 + $1.plannedMinutes }
        let sessions = filteredPast.compactMap(app.studyLog.session(for:))
        let doneTasks = sessions.reduce(0) { $0 + $1.completed.count }
        let pomodoros = sessions.reduce(0) { $0 + $1.pomodoros }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Study Blocks").font(.app(size: 30, weight: .bold))
            HStack(spacing: 8) {
                Chip(text: "\(thisWeek.count) blocks next 7 days", systemImage: "calendar", tint: ThemeColors.swatch(.blue))
                Chip(text: "\(Int(weekMinutes / 60)) h \(Int(weekMinutes) % 60) min planned", systemImage: "clock", tint: ThemeColors.swatch(.purple))
                Chip(text: "\(doneTasks) tasks done in blocks (30 days)", systemImage: "checkmark.circle", tint: ThemeColors.swatch(.green))
                Chip(text: "\(pomodoros) Pomodoros", systemImage: "timer", tint: ThemeColors.swatch(.red))
            }
            ModuleFilterBar(selection: $moduleFilter)
        }
    }

    // MARK: Slots

    private var slotsList: some View {
        let slots = makeSlots()
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeader("Recurring slots", count: slots.count)
            if slots.isEmpty {
                EmptyState(symbol: "brain.head.profile", title: "No study blocks planned", detail: "Plan one with ⌘B or link your calendar.")
            }
            ForEach(slots) { slot in
                SlotRow(slot: slot, onDelete: { slotToDelete = slot })
            }
        }
    }

    private func makeSlots() -> [Slot] {
        let cal = Calendar.current
        func key(_ e: EKEvent) -> String {
            let weekday = cal.component(.weekday, from: e.startDate)
            let time = e.isAllDay ? "allday" : e.startDate.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
            return "\(e.title ?? "")|\(e.moduleIDs.map(\.uuidString).sorted().joined(separator: ","))|\(weekday)|\(time)"
        }
        let up = Dictionary(grouping: filteredUpcoming, by: key)
        let old = Dictionary(grouping: filteredPast, by: key)
        return Set(up.keys).union(old.keys).compactMap { k -> Slot? in
            let u = (up[k] ?? []).sorted { $0.startDate < $1.startDate }
            let p = (old[k] ?? []).sorted { $0.startDate > $1.startDate }
            guard let sample = u.first ?? p.first else { return nil }
            let day = sample.startDate.formatted(.dateTime.weekday(.wide))
            let repeats = u.count + p.count > 1 ? "every \(day)" : Format.due(sample.startDate, hasTime: false)
            let label = "\(repeats) · \(Format.timeRange(sample.startDate, sample.endDate, allDay: sample.isAllDay))"
            return Slot(id: k, title: sample.title ?? "Study Block", moduleIDs: sample.moduleIDs, label: label, upcoming: u, past: p)
        }
        // Upcoming slots by weekday and time, finished ones last.
        .sorted { a, b in
            switch (a.next, b.next) {
            case let (x?, y?):
                let wx = (cal.component(.weekday, from: x.startDate) + 5) % 7, wy = (cal.component(.weekday, from: y.startDate) + 5) % 7
                if wx != wy { return wx < wy }
                return x.startDate.formatted(.dateTime.hour().minute()) < y.startDate.formatted(.dateTime.hour().minute())
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.title < b.title
            }
        }
    }

    // MARK: Plan

    private var planList: some View {
        let cal = Calendar.current
        let weeks = Dictionary(grouping: filteredUpcoming) { cal.dateInterval(of: .weekOfYear, for: $0.startDate)!.start }
        return VStack(alignment: .leading, spacing: 18) {
            if weeks.isEmpty {
                EmptyState(symbol: "calendar", title: "Nothing planned", detail: nil)
            }
            ForEach(weeks.keys.sorted().prefix(12), id: \.self) { week in
                let blocks = weeks[week]!
                let minutes = blocks.reduce(0) { $0 + $1.plannedMinutes }
                VStack(alignment: .leading, spacing: 6) {
                    SectionHeader("Week of \(week.formatted(.dateTime.day().month(.wide)))", count: blocks.count) {
                        Text("\(Int(minutes / 60)) h \(Int(minutes) % 60) min").font(.app(.callout)).foregroundStyle(.secondary)
                    }
                    VStack(spacing: 2) { ForEach(blocks, id: \.blockKey) { EventRow(event: $0, showDate: true) } }
                        .padding(6)
                        .cardSurface(cornerRadius: 14)
                }
            }
        }
    }

    // MARK: History

    private var historyList: some View {
        let blocks = filteredPast.sorted { $0.startDate > $1.startDate }
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeader("Last 30 days", count: blocks.count)
            if blocks.isEmpty {
                EmptyState(symbol: "clock.arrow.circlepath", title: "No past study blocks", detail: nil)
            } else {
                VStack(spacing: 2) {
                    ForEach(blocks, id: \.blockKey) { block in
                        HistoryRow(event: block, session: app.studyLog.session(for: block))
                    }
                }
                .padding(6)
                .cardSurface(cornerRadius: 14)
            }
        }
    }

    // MARK: Data

    private func filter(_ events: [EKEvent]) -> [EKEvent] {
        guard let id = moduleFilter else { return events }
        return events.filter { $0.moduleIDs.contains(id) }
    }

    private func reload() {
        let now = Date()
        let cal = Calendar.current
        upcoming = app.calendar.studyBlocks(from: now, to: cal.date(byAdding: .month, value: 6, to: now)!)
            .filter { $0.endDate > now }
        past = app.calendar.studyBlocks(from: cal.date(byAdding: .day, value: -30, to: now)!, to: now)
            .filter { $0.endDate <= now }
    }

    /// Deletes the slot's upcoming blocks: a repeating series once from its first upcoming occurrence.
    private func delete(_ slot: Slot) {
        var seen = Set<String>()
        for event in slot.upcoming where seen.insert(event.eventIdentifier).inserted || !event.hasRecurrenceRules {
            app.calendar.delete(event, span: event.hasRecurrenceRules ? .futureEvents : .thisEvent)
        }
    }
}

extension EKEvent {
    /// Unique per occurrence (repeating events share `eventIdentifier`).
    var blockKey: String { BlockRef(self).key }
}

/// Chips to limit the page to one module.
private struct ModuleFilterBar: View {
    @Environment(AppModel.self) private var app
    @Binding var selection: UUID?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                pill("All modules", color: ThemeColors.accent, symbol: nil, selected: selection == nil) { selection = nil }
                ForEach(app.activeModules) { module in
                    pill(module.name, color: module.color.color, symbol: module.symbol, selected: selection == module.id) {
                        selection = selection == module.id ? nil : module.id
                    }
                }
            }
        }
    }

    private func pill(_ title: String, color: Color, symbol: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.app(.callout).weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? color : .secondary)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(selected ? color.opacity(0.18) : .clear, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? color.opacity(0.6) : ThemeColors.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

private struct SlotRow: View {
    @Environment(AppModel.self) private var app
    let slot: BlocksView.Slot
    let onDelete: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        let modules = slot.moduleIDs.compactMap(app.modules.module(id:))
        let sessions = slot.past.compactMap(app.studyLog.session(for:))
        let done = sessions.reduce(0) { $0 + $1.completed.count }
        let pomodoros = sessions.reduce(0) { $0 + $1.pomodoros }
        HStack(alignment: .center, spacing: 14) {
            ZStack(alignment: .topLeading) {
                ForEach(Array(modules.prefix(3).enumerated().reversed()), id: \.element.id) { index, module in
                    ModuleBadge(module: module, size: 36).offset(x: CGFloat(index) * 8, y: CGFloat(index) * 8)
                }
            }
            .frame(width: 52, height: 52, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 4) {
                Text(slot.title).font(.app(.headline)).lineLimit(1)
                Text(slot.label).font(.app(.callout)).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach(modules) { Chip(text: $0.code.isEmpty ? $0.name : $0.code, tint: $0.color.color) }
                    if let next = slot.next {
                        Chip(text: "Next " + Format.due(next.startDate, hasTime: !next.isAllDay), systemImage: "arrow.right.circle", tint: ThemeColors.accent)
                    } else {
                        Chip(text: "No upcoming", tint: .secondary)
                    }
                    Chip(text: "\(slot.upcoming.count) upcoming", systemImage: "calendar", tint: .secondary)
                    if slot.plannedMinutes > 0 {
                        Chip(text: "\(Int(slot.plannedMinutes / 60)) h planned", systemImage: "clock", tint: .secondary)
                    }
                    if done > 0 { Chip(text: "\(done) done", systemImage: "checkmark", tint: ThemeColors.swatch(.green)) }
                    if pomodoros > 0 { Chip(text: "\(pomodoros)", systemImage: "timer", tint: ThemeColors.swatch(.red)) }
                }
            }
            Spacer()
            if let next = slot.next {
                Button { app.openBlock(next) } label: { Label("Open", systemImage: "arrow.right.circle") }.neutralButton()
                Button { app.edit(next) } label: { Label("Edit", systemImage: "pencil") }
                    .neutralButton()
                    .help("Edit the next block; choose “This and all following” to change the whole slot")
                Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                    .neutralButton()
                    .help("Delete all upcoming blocks of this slot")
            }
        }
        .padding(14)
        .cardSurface(cornerRadius: 14, hovering: hovering)
        .onHover { hovering = $0 }
    }
}

private struct HistoryRow: View {
    @Environment(AppModel.self) private var app
    let event: EKEvent
    let session: StudySession?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            EventRow(event: event, showDate: true)
            if let session, !session.completed.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(session.completed) { task in
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(app.modules.module(id: task.moduleID)?.color.color ?? ThemeColors.accent)
                            Text(task.title).font(.app(.callout))
                            Text(task.completedAt.formatted(date: .omitted, time: .shortened))
                                .font(.app(.caption)).foregroundStyle(.tertiary)
                        }
                    }
                }
                .padding(.leading, 26)
                .padding(.bottom, 6)
            }
        }
    }
}
