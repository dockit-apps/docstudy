import SwiftUI

/// Settings window (⌘,): theme, calendars and access.
struct SettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var calendar = app.calendar
        @Bindable var pomodoro = app.pomodoro
        let store = ThemeStore.shared
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                section("Theme", detail: "The same themes as DocShelf.") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        ForEach(Theme.all) { theme in
                            ThemeCard(theme: theme, isSelected: store.current == theme) {
                                withAnimation(.smooth(duration: 0.3)) { store.current = theme }
                            }
                        }
                    }
                }

                section("Default calendar", detail: "Study blocks and events you create in DocStudy go into this calendar. You can still pick another one for a single entry. Choose an iCloud calendar to see them on your iPhone.") {
                    Picker("Default calendar", selection: $calendar.defaultCalendarID) {
                        ForEach(app.calendar.writableCalendars, id: \.calendarIdentifier) { cal in
                            Text("\(cal.title)  ·  \(cal.source.title)").tag(Optional(cal.calendarIdentifier))
                        }
                    }
                    .padding(12)
                    .cardSurface(cornerRadius: 12)
                }

                section("Pomodoro", detail: "Finished focus phases are saved in the study block they ran in.") {
                    VStack(spacing: 10) {
                        Stepper("Focus: \(pomodoro.focusMinutes) min", value: $pomodoro.focusMinutes, in: 5...90, step: 5)
                        Stepper("Short break: \(pomodoro.shortBreakMinutes) min", value: $pomodoro.shortBreakMinutes, in: 1...30)
                        Stepper("Long break: \(pomodoro.longBreakMinutes) min", value: $pomodoro.longBreakMinutes, in: 5...60, step: 5)
                        Stepper("Long break after \(pomodoro.longBreakEvery) Pomodoros", value: $pomodoro.longBreakEvery, in: 2...8)
                        Toggle("Start the next phase automatically", isOn: $pomodoro.autoStartNext).toggleStyle(.switch)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .cardSurface(cornerRadius: 12)
                }

                section("Grades", detail: "Swiss scale by default: 1 to 6, 4 passes. For a scale where lower is better (e.g. 1 best, 5 worst) set best to 1.") {
                    GradeScaleSettings()
                }

                section("Access", detail: nil) {
                    accessRow("Calendars", access: app.calendar.eventAccess, reminders: false)
                    accessRow("Reminders", access: app.calendar.reminderAccess, reminders: true)
                }
            }
            .padding(26)
        }
        .frame(width: 640, height: 700)
        .themed(store.current)
        .background(ThemeColors.deep)
        .onAppear {
            if app.calendar.defaultCalendarID == nil { app.calendar.defaultCalendarID = app.calendar.defaultCalendar?.calendarIdentifier }
        }
    }

    private func accessRow(_ title: String, access: CalendarService.Access, reminders: Bool) -> some View {
        HStack {
            Image(systemName: access == .granted ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(access == .granted ? ThemeColors.swatch(.green) : ThemeColors.swatch(.red))
            Text(title)
            Spacer()
            if access != .granted {
                Button("Open Privacy Settings") { CalendarService.openPrivacySettings(reminders: reminders) }.neutralButton()
            } else {
                Text("Full access").foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .cardSurface(cornerRadius: 12)
    }

    private func section<Content: View>(_ title: String, detail: String?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.app(.title2).weight(.bold))
                if let detail { Text(detail).font(.app(.callout)).foregroundStyle(.secondary) }
            }
            content()
        }
    }
}

private struct ThemeCard: View {
    let theme: Theme
    let isSelected: Bool
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 0) {
                    Color(hex: theme.deep).frame(width: 34)
                    VStack(alignment: .leading, spacing: 4) {
                        Capsule().fill(Color(hex: theme.text)).frame(width: 46, height: 5)
                        Capsule().fill(Color(hex: theme.text).opacity(0.4)).frame(width: 60, height: 3)
                        Spacer(minLength: 0)
                        HStack(spacing: 3) {
                            let p = theme.palette
                            ForEach([p.red, p.yellow, p.green, p.blue, p.purple], id: \.self) { Circle().fill(Color(hex: $0)).frame(width: 6, height: 6) }
                            Spacer(minLength: 0)
                            Capsule().fill(Color(hex: theme.accent)).frame(width: 14, height: 6)
                        }
                    }
                    .padding(7)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(Color(hex: theme.base))
                }
                .frame(height: 62)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(hex: theme.border), lineWidth: 1))
                HStack {
                    Text(theme.name).font(.app(.callout).weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if isSelected { Image(systemName: "checkmark.circle.fill").foregroundStyle(ThemeColors.accent) }
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hovering || isSelected ? ThemeColors.raised : ThemeColors.base))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isSelected ? ThemeColors.accent : ThemeColors.border, lineWidth: isSelected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct GradeScaleSettings: View {
    @AppStorage("grades.lowest") private var lowest: Double = 1
    @AppStorage("grades.highest") private var highest: Double = 6
    @AppStorage("grades.passing") private var passing: Double = 4

    var body: some View {
        HStack(spacing: 16) {
            field("Worst", $lowest)
            field("Best", $highest)
            field("Passing", $passing)
            Spacer()
        }
        .padding(12)
        .cardSurface(cornerRadius: 12)
    }

    private func field(_ label: String, _ value: Binding<Double>) -> some View {
        HStack(spacing: 6) {
            Text(label)
            TextField("", value: value, format: .number).textFieldStyle(.roundedBorder).frame(width: 60)
        }
    }
}
