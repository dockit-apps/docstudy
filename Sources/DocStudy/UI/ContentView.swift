import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        let theme = ThemeStore.shared.current
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 230, ideal: 260, max: 360)
        } detail: {
            ZStack {
                switch app.route {
                case .dashboard: DashboardView()
                case .calendar: CalendarView()
                case .board: BoardView()
                case .blocks: BlocksView()
                case .semesters: SemestersView()
                case .grades: GradesOverviewView()
                case .module(let id):
                    if let module = app.modules.module(id: id) {
                        ModuleView(module: module).id(id)
                    } else {
                        EmptyState(symbol: "questionmark.folder", title: "Module not found", detail: nil)
                    }
                case .block(let ref): StudyBlockView(ref: ref).id(ref)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AmbientBackground())
        }
        .sheet(item: $app.sheet) { sheet in
            Group {
                switch sheet {
                case .newModule: ModuleEditor(module: nil)
                case .importCalendar: ImportView()
                case .newSemester: SemesterEditor(semester: nil)
                case .editSemester(let id): SemesterEditor(semester: app.semesters.semester(id: id))
                case .editModule(let id): ModuleEditor(module: app.modules.module(id: id))
                case .event(let draft): EventEditor(draft: draft)
                case .reminder(let draft): ReminderEditor(draft: draft)
                }
            }
            .environment(app)
            .themed(theme)
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { app.calendar.lastError != nil },
            set: { if !$0 { app.calendar.clearError() } }
        )) {
            Button("OK") { app.calendar.clearError() }
        } message: {
            Text(app.calendar.lastError ?? "")
        }
        .themed(theme)
    }
}

extension View {
    /// Applies the theme's appearance, accent, font, text color and window background.
    func themed(_ theme: Theme) -> some View {
        self
            .preferredColorScheme(theme.scheme)
            .tint(theme.accentColor)
            .font(.app(.body))
            .animation(.smooth(duration: 0.35), value: theme.id)
            .foregroundStyle(theme.textColor)
            .containerBackground(Color(hex: theme.deep), for: .window)
            .toolbarBackground(Color(hex: theme.deep), for: .windowToolbar)
    }
}
