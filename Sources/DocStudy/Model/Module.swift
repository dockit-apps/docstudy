import Foundation
import SwiftUI

/// A course or subject. Its files live in local folders; its reminders live in an
/// Apple Reminders list; its events are calendar events tagged with the module's URL.
struct Module: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    /// Short code such as "CS-101"; optional.
    var code: String = ""
    var color: ModuleColor = .blue
    var symbol: String = "book.closed.fill"
    /// Absolute paths of the connected folders, in the order they were added.
    var folders: [String] = []
    /// `calendarIdentifier` of the module's Reminders list, created on first use.
    var reminderListID: String?
    var createdAt = Date()
    /// The semester the module belongs to; nil shows it in every semester.
    var semesterID: UUID?
    /// Archived modules are hidden everywhere except the archive.
    var isArchived = false
    /// Graded parts of the module (exams, projects…) with their share of the final grade.
    var grades: [GradeEntry] = []
    /// ECTS credits; weight of the module in the semester average.
    var credits: Double?
    /// Pass/fail modules can still have graded parts, but end as passed/failed and don't count in averages.
    var isPassFail = false
    /// Result of a pass/fail module; nil while open.
    var passed: Bool?

    init(id: UUID = UUID(), name: String, code: String = "", color: ModuleColor = .blue, symbol: String = "book.closed.fill",
         folders: [String] = [], semesterID: UUID? = nil) {
        self.id = id
        self.name = name
        self.code = code
        self.color = color
        self.symbol = symbol
        self.folders = folders
        self.semesterID = semesterID
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, code, color, symbol, folders, reminderListID, createdAt, semesterID, isArchived, grades, credits, isPassFail, passed
    }

    /// Tolerates fields added later (semester, archive) missing from older files.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        code = try c.decodeIfPresent(String.self, forKey: .code) ?? ""
        color = try c.decodeIfPresent(ModuleColor.self, forKey: .color) ?? .blue
        symbol = try c.decodeIfPresent(String.self, forKey: .symbol) ?? "book.closed.fill"
        folders = try c.decodeIfPresent([String].self, forKey: .folders) ?? []
        reminderListID = try c.decodeIfPresent(String.self, forKey: .reminderListID)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        semesterID = try c.decodeIfPresent(UUID.self, forKey: .semesterID)
        isArchived = try c.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
        grades = try c.decodeIfPresent([GradeEntry].self, forKey: .grades) ?? []
        credits = try c.decodeIfPresent(Double.self, forKey: .credits)
        isPassFail = try c.decodeIfPresent(Bool.self, forKey: .isPassFail) ?? false
        passed = try c.decodeIfPresent(Bool.self, forKey: .passed)
    }

    var folderURLs: [URL] { folders.map { URL(fileURLWithPath: $0, isDirectory: true) } }

    var displayName: String { code.isEmpty ? name : "\(code) · \(name)" }
}

enum ModuleColor: String, Codable, CaseIterable, Identifiable {
    case red, orange, yellow, green, aqua, blue, purple, gray

    var id: String { rawValue }

    var swatch: Swatch {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .aqua: .aqua
        case .blue: .blue
        case .purple: .purple
        case .gray: .gray
        }
    }

    @MainActor var color: Color { ThemeColors.swatch(swatch) }
}

enum ModuleSymbols {
    static let all = [
        "book.closed.fill", "graduationcap.fill", "function", "sum", "x.squareroot", "atom",
        "flask.fill", "leaf.fill", "globe.europe.africa.fill", "building.columns.fill", "scalemass.fill",
        "chart.line.uptrend.xyaxis", "cpu.fill", "terminal.fill", "curlybraces", "network",
        "brain.head.profile", "cross.case.fill", "paintpalette.fill", "music.note", "text.book.closed.fill",
        "character.book.closed.fill", "hammer.fill", "gearshape.2.fill",
    ]
}

/// One graded part of a module, e.g. "Exam 1": its share of the final grade and, once known, the grade.
struct GradeEntry: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    /// Share of the final grade in percent (all parts together should make 100).
    var weight: Double
    /// nil until the grade is known.
    var grade: Double?
    var date: Date?
    /// Off: the grade stays visible but is left out of the final grade (e.g. a retaken exam).
    var counts = true

    init(id: UUID = UUID(), title: String, weight: Double, grade: Double? = nil, date: Date? = nil, counts: Bool = true) {
        self.id = id
        self.title = title
        self.weight = weight
        self.grade = grade
        self.date = date
        self.counts = counts
    }

    private enum CodingKeys: String, CodingKey { case id, title, weight, grade, date, counts }

    /// `counts` was added later; older files don't have it.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        weight = try c.decode(Double.self, forKey: .weight)
        grade = try c.decodeIfPresent(Double.self, forKey: .grade)
        date = try c.decodeIfPresent(Date.self, forKey: .date)
        counts = try c.decodeIfPresent(Bool.self, forKey: .counts) ?? true
    }
}

/// The grading scale (Swiss by default: 1–6, 4 passes, 6 is best).
struct GradeScale {
    var lowest: Double
    var highest: Double
    var passing: Double

    var higherIsBetter: Bool { highest > lowest }
    var range: ClosedRange<Double> { min(lowest, highest)...max(lowest, highest) }
    func isPassing(_ grade: Double) -> Bool { higherIsBetter ? grade >= passing : grade <= passing }

    static var current: GradeScale {
        let d = UserDefaults.standard
        return GradeScale(lowest: d.object(forKey: "grades.lowest") as? Double ?? 1,
                          highest: d.object(forKey: "grades.highest") as? Double ?? 6,
                          passing: d.object(forKey: "grades.passing") as? Double ?? 4)
    }
}

extension Module {
    /// Parts that count towards the final grade; unticked ones are only shown.
    var countedGrades: [GradeEntry] { grades.filter(\.counts) }
    var totalWeight: Double { countedGrades.reduce(0) { $0 + $1.weight } }
    var gradedWeight: Double { countedGrades.filter { $0.grade != nil }.reduce(0) { $0 + $1.weight } }
    var openWeight: Double { max(0, 100 - gradedWeight) }

    /// Weighted average of the grades known so far.
    var currentAverage: Double? {
        let graded = countedGrades.filter { $0.grade != nil && $0.weight > 0 }
        let weight = graded.reduce(0) { $0 + $1.weight }
        guard weight > 0 else { return nil }
        return graded.reduce(0) { $0 + $1.grade! * $1.weight } / weight
    }

    /// Final grade, once parts worth 100 % are graded.
    var finalGrade: Double? { gradedWeight >= 99.999 ? currentAverage : nil }

    /// Whether the module is passed: the pass/fail result, or the final grade against the scale.
    /// nil while it's still open.
    func hasPassed(_ scale: GradeScale) -> Bool? {
        // A pass/fail result set by hand wins; otherwise the grades decide.
        isPassFail ? (passed ?? finalGrade.map(scale.isPassing)) : finalGrade.map(scale.isPassing)
    }

    /// Average needed in the parts still open to end with `target`; nil if nothing is open.
    func neededAverage(for target: Double) -> Double? {
        guard openWeight > 0.001 else { return nil }
        let earned = countedGrades.reduce(0) { $0 + ($1.grade ?? 0) * ($1.grade == nil ? 0 : $1.weight) }
        return (target * 100 - earned) / openWeight
    }
}

enum GradeFormat {
    static func grade(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...2))) }
    static func percent(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) + " %" }
}
