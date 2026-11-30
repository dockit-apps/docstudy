import EventKit
import SwiftUI

/// Month grid on the left, the selected day's events, study blocks and due tasks on the right.
struct CalendarView: View {
    @Environment(AppModel.self) private var app
    @ViewState private var month = Calendar.current.dateInterval(of: .month, for: .now)!.start
    @ViewState private var selectedDay = Calendar.current.startOfDay(for: .now)
    @ViewState private var monthEvents: [EKEvent] = []
    @ViewState private var tasks: [ModuleTask] = []

    private let cal = Calendar.current

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 12) {
                monthHeader
                AccessBanner(reminders: false)
                weekdayHeader
                monthGrid
            }
            .padding(20)
            .frame(maxWidth: .infinity)

            Divider().opacity(0.5)

            dayAgenda
                .frame(width: 340)
                .background(ThemeColors.deep.opacity(0.4))
        }
        .navigationTitle("Calendar")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    ForEach(app.calendar.eventCalendars, id: \.calendarIdentifier) { calendar in
                        Toggle(isOn: Binding(
                            get: { !app.calendar.hiddenCalendarIDs.contains(calendar.calendarIdentifier) },
                            set: { visible in
                                if visible { app.calendar.hiddenCalendarIDs.remove(calendar.calendarIdentifier) }
                                else { app.calendar.hiddenCalendarIDs.insert(calendar.calendarIdentifier) }
                            }
                        )) { Text(calendar.title) }
                    }
                } label: { Label("Calendars", systemImage: "line.3.horizontal.decrease.circle") }
                Button { app.newStudyBlock(day: selectedDay) } label: { Label("New Study Block", systemImage: "brain.head.profile") }
                Button { app.newEvent(day: selectedDay) } label: { Label("New Event", systemImage: "calendar.badge.plus") }
            }
        }
        .task(id: "\(app.calendar.revision)-\(month.timeIntervalSince1970)") { await reload() }
    }

    // MARK: Month

    private var monthHeader: some View {
        HStack {
            Text(month.formatted(.dateTime.month(.wide).year())).font(.app(size: 24, weight: .bold))
            Spacer()
            HStack(spacing: 6) {
                Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left") }
                Button("Today") {
                    month = cal.dateInterval(of: .month, for: .now)!.start
                    selectedDay = cal.startOfDay(for: .now)
                }
                Button { shiftMonth(1) } label: { Image(systemName: "chevron.right") }
            }
            .neutralButton()
        }
    }

    private var weekdayHeader: some View {
        let symbols = cal.shortWeekdaySymbols
        let ordered = Array(symbols[(cal.firstWeekday - 1)...] + symbols[..<(cal.firstWeekday - 1)])
        return HStack(spacing: 0) {
            ForEach(ordered, id: \.self) { Text($0).font(.app(.caption).weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity) }
        }
    }

    private var monthGrid: some View {
        let days = gridDays
        let byDay = Dictionary(grouping: monthEvents) { cal.startOfDay(for: $0.startDate) }
        let tasksByDay = Dictionary(grouping: tasks.filter { $0.reminder.dueDate != nil }) { cal.startOfDay(for: $0.reminder.dueDate!) }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
            ForEach(days, id: \.self) { day in
                DayCell(
                    day: day,
                    inMonth: cal.isDate(day, equalTo: month, toGranularity: .month),
                    isSelected: cal.isDate(day, inSameDayAs: selectedDay),
                    events: byDay[day] ?? [],
                    taskCount: tasksByDay[day]?.count ?? 0
                )
                .onTapGesture(count: 2) { app.newStudyBlock(day: day) }
                .onTapGesture { selectedDay = day }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var gridDays: [Date] {
        let start = cal.dateInterval(of: .weekOfMonth, for: month)!.start
        return (0..<42).map { cal.date(byAdding: .day, value: $0, to: start)! }
    }

    private func shiftMonth(_ delta: Int) {
        month = cal.date(byAdding: .month, value: delta, to: month)!
        selectedDay = month
    }

    // MARK: Day

    private var dayAgenda: some View {
        let events = monthEvents.filter { event in
            let dayEnd = cal.date(byAdding: .day, value: 1, to: selectedDay)!
            return event.startDate < dayEnd && event.endDate > selectedDay
        }
        let dayTasks = tasks.filter { $0.reminder.dueDate.map { cal.isDate($0, inSameDayAs: selectedDay) } ?? false }
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(selectedDay.formatted(.dateTime.weekday(.wide))).font(.app(.callout)).foregroundStyle(.secondary)
                    Text(selectedDay.formatted(.dateTime.day().month(.wide))).font(.app(size: 22, weight: .bold))
                }
                if events.isEmpty && dayTasks.isEmpty {
                    EmptyState(symbol: "calendar", title: "Nothing planned", detail: "Double-click a day to plan a study block.") {
                        Button { app.newStudyBlock(day: selectedDay) } label: { Label("Study Block", systemImage: "plus") }.neutralButton()
                    }
                }
                if !events.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(events, id: \.eventIdentifier) { EventRow(event: $0) }
                    }
                }
                if !dayTasks.isEmpty {
                    Text("Due").font(.app(.callout).weight(.semibold)).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(dayTasks) { TaskRow(reminder: $0.reminder, module: $0.module, showModule: true) }
                    }
                }
            }
            .padding(18)
        }
    }

    private func reload() async {
        let days = gridDays
        monthEvents = app.calendar.events(from: days.first!, to: cal.date(byAdding: .day, value: 1, to: days.last!)!)
        // Study blocks live in the chosen study calendar, which might be hidden; show them anyway.
        let blocks = app.calendar.studyBlocks(from: days.first!, to: cal.date(byAdding: .day, value: 1, to: days.last!)!)
        let ids = Set(monthEvents.map(\.eventIdentifier))
        monthEvents += blocks.filter { !ids.contains($0.eventIdentifier) }
        monthEvents.sort { $0.startDate < $1.startDate }
        tasks = await app.calendar.openTasks(modules: app.activeModules)
    }
}

private struct DayCell: View {
    @Environment(AppModel.self) private var app
    let day: Date
    let inMonth: Bool
    let isSelected: Bool
    let events: [EKEvent]
    let taskCount: Int
    @ViewState private var hovering = false

    var body: some View {
        let isToday = Calendar.current.isDateInToday(day)
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(day.formatted(.dateTime.day()))
                    .font(.app(.callout).weight(isToday ? .bold : .regular))
                    .foregroundStyle(isToday ? ThemeColors.deep : (inMonth ? Color.primary : Color.secondary.opacity(0.5)))
                    .frame(width: 22, height: 22)
                    .background(isToday ? ThemeColors.accent : .clear, in: Circle())
                Spacer()
                if taskCount > 0 {
                    Text("\(taskCount)").font(.app(.caption2).weight(.bold))
                        .foregroundStyle(ThemeColors.swatch(.orange))
                }
            }
            ForEach(events.prefix(3), id: \.eventIdentifier) { event in
                let color = event.isStudyBlock ? (app.module(for: event)?.color.color ?? ThemeColors.accent) : event.calendarColor
                HStack(spacing: 4) {
                    if event.isStudyBlock {
                        Image(systemName: "brain.head.profile").font(.app(size: 8))
                    } else {
                        Circle().fill(color).frame(width: 5, height: 5)
                    }
                    Text(event.title ?? "").lineLimit(1)
                }
                .font(.app(.caption2))
                .foregroundStyle(event.isStudyBlock ? color : .secondary)
                .padding(.horizontal, 4).padding(.vertical, 1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(event.isStudyBlock ? color.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 4))
            }
            if events.count > 3 {
                Text("+\(events.count - 3) more").font(.app(.caption2)).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .frame(minHeight: 86, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? ThemeColors.raised : (hovering ? ThemeColors.base.opacity(0.9) : ThemeColors.base.opacity(inMonth ? 0.6 : 0.25)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? ThemeColors.accent.opacity(0.7) : ThemeColors.border.opacity(0.6), lineWidth: isSelected ? 1.5 : 0.5)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}
