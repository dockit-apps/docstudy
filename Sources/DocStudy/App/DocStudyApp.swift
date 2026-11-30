import SwiftUI

@main
struct DocStudyApp: App {
    @ViewState private var app = AppModel()

    init() {
        // Lets `swift run` behave like a normal app (dock icon, key window).
        NSApplication.shared.setActivationPolicy(.regular)
        ThemeStore.shared.applyAppearance()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(app)
                .frame(minWidth: 1000, minHeight: 640)
                .task { await app.start() }
        }
        .defaultSize(width: 1360, height: 880)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Module…") { app.sheet = .newModule }
                    .keyboardShortcut("n")
                Button("Set Up Modules from Calendar…") { app.sheet = .importCalendar }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                Divider()
                Button("New Study Block…") { app.newStudyBlock() }
                    .keyboardShortcut("b")
                Button("New Event…") { app.newEvent(module: app.currentModule) }
                    .keyboardShortcut("e")
                Button("New Task…") { app.newReminder() }
                    .keyboardShortcut("r")
                    .disabled(app.activeModules.isEmpty)
            }
            CommandMenu("Go") {
                Button("Dashboard") { app.route = .dashboard }
                    .keyboardShortcut("1")
                Button("Calendar") { app.route = .calendar }
                    .keyboardShortcut("2")
                Button("Task Board") { app.route = .board }
                    .keyboardShortcut("3")
                Button("Study Blocks") { app.route = .blocks }
                    .keyboardShortcut("4")
                Button("Grades") { app.route = .grades }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                Button("Semesters & Archive") { app.route = .semesters }
                Divider()
                ForEach(Array(app.activeModules.prefix(5).enumerated()), id: \.element.id) { index, module in
                    Button(module.name) { app.open(module) }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 5))))
                }
                Divider()
                Button("Back") { app.currentModule.map(app.browser(for:))?.goBack() }
                    .keyboardShortcut("[")
                Button("Forward") { app.currentModule.map(app.browser(for:))?.goForward() }
                    .keyboardShortcut("]")
                Button("Enclosing Folder") { app.currentModule.map(app.browser(for:))?.goUp() }
                    .keyboardShortcut(.upArrow)
            }
            CommandGroup(after: .toolbar) {
                Picker("Theme", selection: Binding(
                    get: { ThemeStore.shared.current.id },
                    set: { ThemeStore.shared.select(id: $0) }
                )) {
                    ForEach(Theme.all) { Text($0.name).tag($0.id) }
                }
                Divider()
            }
        }

        Settings {
            SettingsView()
                .environment(app)
        }
    }
}
