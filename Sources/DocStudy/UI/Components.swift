import EventKit
import SwiftUI

/// Small capsule label.
struct Chip: View {
    let text: String
    var systemImage: String?
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.app(.caption2).weight(.semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(tint.opacity(0.12), in: Capsule())
        .lineLimit(1)
    }
}

/// Module symbol on a tile in the module's color.
struct ModuleBadge: View {
    let module: Module
    var size: CGFloat = 28

    var body: some View {
        let color = module.color.color
        Image(systemName: module.symbol)
            .font(.app(size: size * 0.48, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .strokeBorder(color.opacity(0.3), lineWidth: 0.5)
            )
    }
}

/// Soft mesh gradient behind every screen. Static on purpose, so cards above it don't redraw.
struct AmbientBackground: View {
    var body: some View {
        MeshGradient(
            width: 3, height: 3,
            points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [0.55, 0.45], [1, 0.5],
                [0, 1], [0.5, 1], [1, 1],
            ],
            colors: ThemeStore.shared.current.meshColors
        )
        .ignoresSafeArea()
    }
}

struct EmptyState<Actions: View>: View {
    let symbol: String
    let title: String
    let detail: String?
    @ViewBuilder var actions: () -> Actions

    init(symbol: String, title: String, detail: String?, @ViewBuilder actions: @escaping () -> Actions = { EmptyView() }) {
        self.symbol = symbol
        self.title = title
        self.detail = detail
        self.actions = actions
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.app(size: 34, weight: .light))
                .foregroundStyle(.secondary)
            Text(title).font(.app(.title3).weight(.semibold))
            if let detail {
                Text(detail)
                    .font(.app(.callout))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }
            actions().padding(.top, 4)
        }
        .padding(30)
        .frame(maxWidth: .infinity)
    }
}

/// Section title with optional trailing controls.
struct SectionHeader<Trailing: View>: View {
    let title: String
    var count: Int?
    @ViewBuilder var trailing: () -> Trailing

    init(_ title: String, count: Int? = nil, @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }) {
        self.title = title
        self.count = count
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.app(.title3).weight(.semibold))
            if let count { Text("\(count)").font(.app(.callout)).foregroundStyle(.secondary) }
            Spacer()
            trailing()
        }
    }
}

/// Shown where calendar or reminder access is missing.
struct AccessBanner: View {
    @Environment(AppModel.self) private var app
    let reminders: Bool

    var body: some View {
        let access = reminders ? app.calendar.reminderAccess : app.calendar.eventAccess
        if access != .granted {
            HStack(spacing: 12) {
                Image(systemName: reminders ? "checklist" : "calendar.badge.exclamationmark")
                    .font(.app(size: 20))
                    .foregroundStyle(ThemeColors.swatch(.orange))
                VStack(alignment: .leading, spacing: 2) {
                    Text(reminders ? "DocStudy needs access to Reminders" : "DocStudy needs access to your calendars")
                        .font(.app(.headline))
                    Text(reminders ? "Tasks are kept in one Reminders list per module." : "Events and study blocks are saved to your calendars.")
                        .font(.app(.callout)).foregroundStyle(.secondary)
                }
                Spacer()
                if access == .unknown {
                    Button("Allow Access") { Task { await app.calendar.requestAccess() } }.neutralButton(prominent: true)
                } else {
                    Button("Open Privacy Settings") { CalendarService.openPrivacySettings(reminders: reminders) }.neutralButton()
                    Button("Check Again") { app.calendar.refreshStatus() }.neutralButton()
                }
            }
            .padding(14)
            .cardSurface(cornerRadius: 14)
        }
    }
}

/// Round checkbox for a task.
struct TaskCheckbox: View {
    let isDone: Bool
    let color: Color
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().strokeBorder(color.opacity(isDone ? 1 : 0.7), lineWidth: 1.5)
                if isDone || hovering {
                    Circle().fill(color.opacity(isDone ? 1 : 0.25)).padding(3.5)
                }
            }
            .frame(width: 18, height: 18)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// One task line: checkbox, title, notes, due date and module.
struct TaskRow: View {
    @Environment(AppModel.self) private var app
    let reminder: EKReminder
    let module: Module
    var showModule = false
    @ViewState private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            TaskCheckbox(isDone: reminder.isCompleted, color: module.color.color) {
                withAnimation(.snappy) { app.toggle(reminder, module: module) }
            }
            .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if reminder.priority > 0 && reminder.priority <= 5 {
                        Text(reminder.priority < 5 ? "!!!" : "!!")
                            .font(.app(.callout).weight(.bold))
                            .foregroundStyle(ThemeColors.swatch(.red))
                    }
                    Text(reminder.title ?? "Untitled")
                        .strikethrough(reminder.isCompleted)
                        .foregroundStyle(reminder.isCompleted ? .secondary : .primary)
                }
                if let notes = reminder.notes, !notes.isEmpty {
                    Text(notes).font(.app(.caption)).foregroundStyle(.secondary).lineLimit(2)
                }
                if reminder.dueDate != nil || showModule {
                    HStack(spacing: 6) {
                        if let due = reminder.dueDate {
                            Chip(text: Format.due(due, hasTime: reminder.dueHasTime), systemImage: "calendar",
                                 tint: reminder.isOverdue ? ThemeColors.swatch(.red) : .secondary)
                        }
                        if showModule {
                            Chip(text: module.code.isEmpty ? module.name : module.code, systemImage: module.symbol, tint: module.color.color)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            if hovering {
                Button { app.edit(reminder, module: module) } label: { Image(systemName: "info.circle") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(hovering ? ThemeColors.raised.opacity(0.6) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { app.edit(reminder, module: module) }
        .contextMenu {
            Button(reminder.isCompleted ? "Mark as Not Done" : "Mark as Done") { app.toggle(reminder, module: module) }
            Button("Edit…") { app.edit(reminder, module: module) }
            if showModule { Button("Open \(module.name)") { app.open(module, tab: .tasks) } }
            Divider()
            Button("Delete", role: .destructive) { app.calendar.delete(reminder) }
        }
    }
}

/// One event line with the calendar's color bar.
struct EventRow: View {
    @Environment(AppModel.self) private var app
    let event: EKEvent
    var showDate = false
    @ViewState private var hovering = false

    var body: some View {
        let module = app.module(for: event)
        let color = event.isStudyBlock ? (module?.color.color ?? ThemeColors.accent) : event.calendarColor
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 4)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if event.isStudyBlock {
                        Image(systemName: "brain.head.profile").foregroundStyle(color)
                    }
                    Text(event.title ?? "Untitled").font(.app(.body).weight(.medium)).lineLimit(1)
                    if event.isNow { Chip(text: "Now", tint: ThemeColors.swatch(.green)) }
                    if event.isStudyBlock, let session = app.studyLog.session(for: event) {
                        if !session.completed.isEmpty {
                            Chip(text: "\(session.completed.count) done", systemImage: "checkmark", tint: ThemeColors.swatch(.green))
                        }
                        if session.pomodoros > 0 {
                            Chip(text: "\(session.pomodoros)", systemImage: "timer", tint: ThemeColors.swatch(.red))
                        }
                    }
                }
                HStack(spacing: 6) {
                    Text((showDate ? Format.due(event.startDate, hasTime: false) + " · " : "")
                         + Format.timeRange(event.startDate, event.endDate, allDay: event.isAllDay))
                    if let location = event.location, !location.isEmpty { Text("· \(location)").lineLimit(1) }
                }
                .font(.app(.caption))
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let module, !event.isStudyBlock {
                Chip(text: module.code.isEmpty ? module.name : module.code, tint: module.color.color)
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 10)
        .fixedSize(horizontal: false, vertical: true)
        .background(hovering ? ThemeColors.raised.opacity(0.6) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { event.isStudyBlock ? app.openBlock(event) : app.edit(event) }
        .contextMenu {
            if event.isStudyBlock { Button(event.endDate <= .now ? "Review Study Block" : "Open Study Block") { app.openBlock(event) } }
            Button(event.isStudyBlock && event.endDate <= .now ? "Edit Anyway…" : "Edit…") { app.edit(event) }
            if let module { Button("Open \(module.name)") { app.open(module) } }
            Divider()
            Button("Delete", role: .destructive) { app.calendar.delete(event) }
        }
    }
}
