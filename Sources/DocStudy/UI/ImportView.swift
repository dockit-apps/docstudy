import EventKit
import SwiftUI

/// First-time setup: finds the events already in your calendars, groups them by title and turns
/// each chosen title into a module. The events themselves become that module's study blocks (or
/// module events). Only their URL changes, so they keep their times, calendar and repeat rules.
struct ImportView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @ViewState private var from = Calendar.current.date(byAdding: .day, value: -28, to: .now)!
    @ViewState private var to = Calendar.current.date(byAdding: .month, value: 6, to: .now)!
    @ViewState private var includeAllDay = false
    @ViewState private var search = ""
    @ViewState private var candidates: [ImportCandidate] = []
    @ViewState private var result: String?

    private var selected: [ImportCandidate] { candidates.filter(\.selected) }

    private var newModuleCount: Int {
        let existing = Set(app.activeModules.map { $0.name.lowercased() })
        return Set(selected.flatMap { $0.moduleNames.map { $0.lowercased() } })
            .filter { !existing.contains($0) }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            AccessBanner(reminders: false)
            controls
            list
            footer
        }
        .padding(24)
        .frame(width: 860, height: 680)
        .background(ThemeColors.base)
        .task(id: "\(from.timeIntervalSince1970)-\(to.timeIntervalSince1970)-\(includeAllDay)-\(app.calendar.eventAccess == .granted)") { scan() }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "calendar.badge.checkmark")
                .font(.app(size: 30, weight: .semibold))
                .foregroundStyle(ThemeColors.accent)
            VStack(alignment: .leading, spacing: 4) {
                Text("Link your calendar").font(.app(.title2).weight(.bold))
                Text("Entries whose title names one of your modules are already ticked. Tick more if you like: a name that isn't a module yet becomes a new one. Several names (\"DevOps, Projekt 3\") make a shared study block. Linked entries keep their times.")
                    .font(.app(.callout))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            DatePicker("From", selection: $from, displayedComponents: .date).fixedSize()
            DatePicker("To", selection: $to, in: from..., displayedComponents: .date).fixedSize()
            Toggle("All-day entries", isOn: $includeAllDay).toggleStyle(.checkbox)
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Filter titles", text: $search).textFieldStyle(.plain).frame(width: 150)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .glassEffect(.regular, in: .capsule)
        }
    }

    private var list: some View {
        let query = search.trimmingCharacters(in: .whitespaces)
        let indices = candidates.indices.filter { query.isEmpty || candidates[$0].title.localizedCaseInsensitiveContains(query) }
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Toggle("", isOn: Binding(
                    get: { !indices.isEmpty && indices.allSatisfy { candidates[$0].selected } },
                    set: { value in for i in indices where candidates[i].writable { candidates[i].selected = value } }
                ))
                .toggleStyle(.checkbox).labelsHidden()
                Text("Calendar entry").frame(maxWidth: .infinity, alignment: .leading)
                Text("Module").frame(width: 210, alignment: .leading)
                Text("Import as").frame(width: 150, alignment: .leading)
            }
            .font(.app(.caption).weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()
            if candidates.isEmpty {
                EmptyState(symbol: "calendar", title: "No entries found",
                           detail: app.calendar.eventAccess == .granted ? "Try a longer date range." : nil)
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(indices, id: \.self) { i in
                            CandidateRow(candidate: $candidates[i])
                            Divider().opacity(0.4)
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
        .cardSurface(cornerRadius: 12)
    }

    private var footer: some View {
        let modules = Set(selected.flatMap { $0.moduleNames.map { $0.lowercased() } })
        let events = selected.reduce(0) { $0 + $1.events.count }
        return HStack {
            if let result {
                Label(result, systemImage: "checkmark.circle.fill").foregroundStyle(ThemeColors.swatch(.green))
            } else {
                Text("\(modules.count) module\(modules.count == 1 ? "" : "s") · \(events) entr\(events == 1 ? "y" : "ies")")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if result == nil {
                Button("Skip") { dismiss() }.keyboardShortcut(.cancelAction).neutralButton()
                Button(newModuleCount == 0 ? "Link Entries" : "Create Modules & Link") { apply() }
                    .keyboardShortcut(.defaultAction)
                    .neutralButton(prominent: true)
                    .disabled(modules.isEmpty)
            } else {
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).neutralButton(prominent: true)
            }
        }
    }

    // MARK: Scan

    private func scan() {
        let events = app.calendar.events(from: from, to: to).filter { includeAllDay || !$0.isAllDay }
        let previous = Dictionary(candidates.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        candidates = ImportCandidate.scan(events: events, modules: app.activeModules).map { fresh in
            guard var kept = previous[fresh.id] else { return fresh }
            kept.events = fresh.events
            return kept
        }
    }

    // MARK: Apply

    private func apply() {
        var byName = Dictionary(app.activeModules.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        let palette = ModuleColor.allCases.filter { $0 != .gray }
        var nextColor = app.activeModules.count
        var createdModules = 0, linked = 0, skipped = 0
        var seriesDone = Set<String>()
        var calendarUse: [String: Int] = [:]

        for candidate in selected {
            // "DevOps, Projekt 3" → both modules; new names become new modules.
            var modules: [Module] = []
            for name in candidate.moduleNames {
                if let found = byName[name.lowercased()] {
                    modules.append(found)
                } else {
                    let module = Module(name: name, color: palette[nextColor % palette.count], symbol: ImportCandidate.symbol(for: name),
                                        semesterID: app.defaultSemester?.id)
                    nextColor += 1
                    app.modules.add(module)
                    byName[name.lowercased()] = module
                    modules.append(module)
                    createdModules += 1
                }
            }
            guard !modules.isEmpty else { continue }
            let link = EventLink(moduleIDs: modules.map(\.id), isBlock: candidate.asBlock)

            for event in candidate.events {
                guard event.calendar?.allowsContentModifications == true else { skipped += 1; continue }
                // Occurrences of a repeating entry share one identifier: link the series once.
                if event.hasRecurrenceRules {
                    guard !seriesDone.contains(event.calendarItemIdentifier) else { linked += 1; continue }
                    seriesDone.insert(event.calendarItemIdentifier)
                }
                if app.calendar.link(event, as: link) {
                    linked += 1
                    if candidate.asBlock { calendarUse[event.calendar.calendarIdentifier, default: 0] += 1 }
                } else {
                    skipped += 1
                }
            }
        }

        // Occurrences that were edited on their own (exceptions) don't follow their series: link them one by one.
        for candidate in selected {
            let ids = Set(candidate.events.map(\.calendarItemIdentifier))
            let modules = candidate.moduleNames.compactMap { byName[$0.lowercased()] }
            guard !modules.isEmpty else { continue }
            let link = EventLink(moduleIDs: modules.map(\.id), isBlock: candidate.asBlock)
            for event in app.calendar.events(from: from, to: to)
            where ids.contains(event.calendarItemIdentifier) && event.link == nil && event.calendar.allowsContentModifications {
                event.setLink(link)
                _ = app.calendar.save(event, span: .thisEvent)
            }
        }

        // Unless a default calendar was chosen in Settings, use the one the study entries are in.
        if app.calendar.defaultCalendarID == nil, let calendarID = calendarUse.max(by: { $0.value < $1.value })?.key {
            app.calendar.defaultCalendarID = calendarID
        }
        var text = "Created \(createdModules) module\(createdModules == 1 ? "" : "s") and linked \(linked) entr\(linked == 1 ? "y" : "ies")."
        if skipped > 0 { text += " \(skipped) skipped (read-only calendar)." }
        result = text
        app.route = .dashboard
        app.dashboardTab = .today
    }
}

struct ImportCandidate: Identifiable {
    /// Groups not-yet-linked events by title. Titles that name existing modules are matched to
    /// them ("DevOps + Projekt 3 (Zug)" → DevOps, Projekt 3) and preselected; exams, deadlines and
    /// meetings are proposed as module events instead of study blocks.
    @MainActor
    static func scan(events: [EKEvent], modules: [Module]) -> [ImportCandidate] {
        let unlinked = events.filter { $0.link == nil }
        let byName = Dictionary(modules.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
        let groups = Dictionary(grouping: unlinked) { ($0.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        return groups.compactMap { key, events -> ImportCandidate? in
            guard !key.isEmpty, let first = events.first else { return nil }
            let title = (first.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let writable = events.contains { $0.calendar?.allowsContentModifications == true }
            let asBlock = !looksLikeEvent(title)
            let matches = match(title: title, modules: modules)
            if !matches.isEmpty {
                return ImportCandidate(id: key, title: title, events: events, moduleName: matches.map(\.name).joined(separator: ", "),
                                       selected: writable, asBlock: asBlock, existingModule: true)
            }
            let name = suggestedModuleName(for: title)
            return ImportCandidate(id: key, title: title, events: events, moduleName: name,
                                   selected: false, asBlock: asBlock, existingModule: byName[name.lowercased()] != nil)
        }
        // Matched first, then most frequent: regular study slots rise to the top.
        .sorted {
            if $0.existingModule != $1.existingModule { return $0.existingModule }
            return $0.events.count != $1.events.count ? $0.events.count > $1.events.count : $0.title < $1.title
        }
    }

    /// Every module named in the title, in the order they appear. A module matches by its name or
    /// code as a whole phrase ("Projekt 3"), or as the start of a word ("SysProg" → Syspr).
    static func match(title: String, modules: [Module]) -> [Module] {
        var found: [(position: Int, module: Module)] = []
        let lower = title.lowercased()
        for module in modules {
            let keys = [module.name, module.code].map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
            var best: Int?
            for key in keys {
                // Whole phrase; a single word of 4+ letters may also start a longer word.
                let escaped = NSRegularExpression.escapedPattern(for: key)
                let tail = key.count >= 4 && !key.contains(" ") ? "" : "(?![\\p{L}\\p{N}])"
                let pattern = "(?<![\\p{L}\\p{N}])" + escaped + tail
                if let range = lower.range(of: pattern, options: .regularExpression) {
                    let position = lower.distance(from: lower.startIndex, to: range.lowerBound)
                    best = min(best ?? position, position)
                }
            }
            if let best { found.append((best, module)) }
        }
        return found.sorted { $0.position < $1.position }.map(\.module)
    }

    /// Exams, deadlines, presentations and meetings aren't study time.
    static func looksLikeEvent(_ title: String) -> Bool {
        let words = ["prüfung", "pruefung", "exam", "test", "deadline", "abgabe", "presentation", "präsentation",
                     "referat", "meeting", "vorlesung", "lecture", "kolloquium", "einladung"]
        let lower = title.lowercased()
        return words.contains { lower.contains($0) }
    }

    let id: String
    let title: String
    var events: [EKEvent]
    /// Comma-separated module names; several make a shared study block.
    var moduleName: String
    var selected: Bool
    var asBlock: Bool
    var existingModule: Bool

    var moduleNames: [String] {
        var seen = Set<String>()
        return moduleName.split(whereSeparator: { $0 == "," || $0 == "+" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    var writable: Bool { events.contains { $0.calendar?.allowsContentModifications == true } }
    var calendar: EKCalendar? { events.first?.calendar }

    /// Weekly pattern of the entries, e.g. "Mon 10:00–11:30 · Thu 14:00–15:30".
    var pattern: String {
        let slots = Dictionary(grouping: events) { event -> String in
            let day = event.startDate.formatted(.dateTime.weekday(.abbreviated))
            return event.isAllDay ? "\(day) all day" : "\(day) \(Format.timeRange(event.startDate, event.endDate, allDay: false))"
        }
        let top = slots.sorted { $0.value.count > $1.value.count }.prefix(3).map(\.key)
        let rest = slots.count > 3 ? " …" : ""
        return top.joined(separator: " · ") + rest
    }

    var dateSpan: String {
        guard let first = events.first?.startDate, let last = events.last?.startDate else { return "" }
        if Calendar.current.isDate(first, inSameDayAs: last) { return Format.due(first, hasTime: false) }
        return "\(first.formatted(.dateTime.day().month(.abbreviated))) – \(last.formatted(.dateTime.day().month(.abbreviated)))"
    }

    /// Drops words like "Lernen", "Study", "Lernblock" so "Lernen: Analysis" suggests "Analysis".
    static func suggestedModuleName(for title: String) -> String {
        let prefixes = ["lernblock", "lernen", "lernzeit", "study block", "study session", "studying", "study",
                        "selbststudium", "repetition", "wiederholung", "üben", "uebung", "übung"]
        var name = title
        let lower = name.lowercased()
        for prefix in prefixes where lower.hasPrefix(prefix) {
            name = String(name.dropFirst(prefix.count))
            break
        }
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: " :-–—|·/").union(.whitespaces))
        return name.isEmpty ? title : name
    }

    static func symbol(for name: String) -> String {
        let n = name.lowercased()
        let table: [(String, String)] = [
            ("analysis", "function"), ("mathe", "sum"), ("math", "sum"), ("algebra", "x.squareroot"), ("statistik", "chart.line.uptrend.xyaxis"),
            ("stat", "chart.line.uptrend.xyaxis"), ("physik", "atom"), ("physics", "atom"), ("chemie", "flask.fill"), ("chem", "flask.fill"),
            ("bio", "leaf.fill"), ("informatik", "cpu.fill"), ("program", "curlybraces"), ("software", "terminal.fill"),
            ("netz", "network"), ("network", "network"), ("recht", "scalemass.fill"), ("law", "scalemass.fill"),
            ("wirtschaft", "chart.line.uptrend.xyaxis"), ("econ", "chart.line.uptrend.xyaxis"), ("psych", "brain.head.profile"),
            ("medizin", "cross.case.fill"), ("geschichte", "building.columns.fill"), ("history", "building.columns.fill"),
            ("geo", "globe.europe.africa.fill"), ("sprach", "character.book.closed.fill"), ("english", "character.book.closed.fill"),
            ("musik", "music.note"), ("design", "paintpalette.fill"),
        ]
        return table.first { n.contains($0.0) }?.1 ?? "book.closed.fill"
    }
}

private struct CandidateRow: View {
    @Binding var candidate: ImportCandidate

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: $candidate.selected).toggleStyle(.checkbox).labelsHidden()
                .disabled(!candidate.writable)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Circle().fill(candidate.calendar.map { Color(cgColor: $0.cgColor) } ?? .gray).frame(width: 8, height: 8)
                    Text(candidate.title).font(.app(.body).weight(.medium)).lineLimit(1)
                    Chip(text: "\(candidate.events.count)×", tint: .secondary)
                    if candidate.events.contains(where: \.hasRecurrenceRules) {
                        Image(systemName: "repeat").font(.app(.caption)).foregroundStyle(.secondary).help("Repeating entry")
                    }
                    if candidate.existingModule && candidate.selected {
                        Chip(text: "matches module", systemImage: "link", tint: ThemeColors.swatch(.green))
                    }
                    if !candidate.writable {
                        Chip(text: "read-only", systemImage: "lock", tint: ThemeColors.swatch(.orange))
                    }
                }
                Text("\(candidate.pattern)  ·  \(candidate.dateSpan)  ·  \(candidate.calendar?.title ?? "")")
                    .font(.app(.caption)).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { if candidate.writable { candidate.selected.toggle() } }

            TextField("Modules, comma-separated", text: $candidate.moduleName)
                .textFieldStyle(.roundedBorder)
                .frame(width: 210)
                .disabled(!candidate.selected)
            Picker("", selection: $candidate.asBlock) {
                Text("Study blocks").tag(true)
                Text("Module events").tag(false)
            }
            .labelsHidden()
            .frame(width: 150)
            .disabled(!candidate.selected)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .opacity(candidate.writable ? 1 : 0.55)
    }
}
