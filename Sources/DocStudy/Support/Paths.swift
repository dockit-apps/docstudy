import Foundation

/// On-disk layout:
///   ~/Library/Application Support/DocStudy/
///     modules.json    modules and their connected folders
///     sessions.json   per study block: tasks checked off, Pomodoros
///     semesters.json  semesters with their dates
/// Reminders and events live in the system's Reminders and Calendar databases.
enum Paths {
    static let appSupport: URL = ensure(
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DocStudy", isDirectory: true)
    )
    static let modulesFile = appSupport.appendingPathComponent("modules.json")
    /// What was done in each study block (checked-off tasks, Pomodoros).
    static let sessionsFile = appSupport.appendingPathComponent("sessions.json")
    static let semestersFile = appSupport.appendingPathComponent("semesters.json")

    private static func ensure(_ url: URL) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

enum Format {
    static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    /// "Today 14:00", "Tomorrow", "Mon 3 Dec" …
    static func due(_ date: Date, hasTime: Bool) -> String {
        let calendar = Calendar.current
        let time = hasTime ? " " + date.formatted(date: .omitted, time: .shortened) : ""
        if calendar.isDateInToday(date) { return "Today" + time }
        if calendar.isDateInTomorrow(date) { return "Tomorrow" + time }
        if calendar.isDateInYesterday(date) { return "Yesterday" + time }
        let sameYear = calendar.isDate(date, equalTo: .now, toGranularity: .year)
        let day = date.formatted(sameYear ? .dateTime.weekday(.abbreviated).day().month(.abbreviated)
                                          : .dateTime.day().month(.abbreviated).year())
        return day + time
    }

    static func timeRange(_ start: Date, _ end: Date, allDay: Bool) -> String {
        if allDay { return "All day" }
        return "\(start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))"
    }
}

extension URL {
    /// The path with the home folder shortened to "~".
    var abbreviatedPath: String {
        (path as NSString).abbreviatingWithTildeInPath
    }
}
