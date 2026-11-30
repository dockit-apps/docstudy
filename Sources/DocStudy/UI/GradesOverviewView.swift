import SwiftUI

/// Grades across semesters: per semester the ECTS-weighted average and credits, per module its
/// grade, credits and status. Archived semesters are included; grades are history worth keeping.
struct GradesOverviewView: View {
    @Environment(AppModel.self) private var app

    private var scale: GradeScale { .current }

    private struct SemesterGroup: Identifiable {
        let id: String
        let title: String
        let subtitle: String?
        let modules: [Module]
    }

    private var groups: [SemesterGroup] {
        var result = app.semesters.sorted.map { semester in
            SemesterGroup(id: semester.id.uuidString,
                  title: semester.name + (semester.isArchived ? " (archived)" : ""),
                  subtitle: semester.dateRange,
                  modules: app.modules.modules.filter { $0.semesterID == semester.id })
        }
        let loose = app.modules.modules.filter { $0.semesterID == nil || app.semesters.semester(id: $0.semesterID) == nil }
        if !loose.isEmpty { result.append(SemesterGroup(id: "none", title: "Without semester", subtitle: nil, modules: loose)) }
        return result.filter { !$0.modules.isEmpty }
    }

    var body: some View {
        let all = groups.flatMap(\.modules)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Grades").font(.app(size: 30, weight: .bold))
                    HStack(spacing: 10) {
                        stat("Overall average", average(of: all).map(GradeFormat.grade) ?? "–", "ECTS-weighted, final grades")
                        stat("ECTS earned", credits(earnedIn: all), "of \(credits(plannedIn: all)) planned")
                        stat("Modules passed", "\(all.filter(isPassed).count)", "of \(all.count)")
                    }
                }

                if groups.isEmpty {
                    EmptyState(symbol: "graduationcap", title: "No modules yet", detail: nil)
                }
                ForEach(groups) { group in
                    semesterSection(group)
                }

                Text("Modules count with their ECTS (1 if none is set). The average uses final grades; modules still in progress show their current average in grey. Pass/fail modules can have grades too but count only for ECTS, not for averages.")
                    .font(.app(.caption)).foregroundStyle(.tertiary)
            }
            .padding(28)
            .frame(maxWidth: 1000, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Grades")
    }

    private func semesterSection(_ group: SemesterGroup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.title).font(.app(.title3).weight(.bold))
                    if let subtitle = group.subtitle { Text(subtitle).font(.app(.caption)).foregroundStyle(.secondary) }
                }
                Spacer()
                Chip(text: "Ø " + (average(of: group.modules).map(GradeFormat.grade) ?? "–"), systemImage: "graduationcap", tint: ThemeColors.accent)
                Chip(text: "\(credits(earnedIn: group.modules)) / \(credits(plannedIn: group.modules)) ECTS", systemImage: "checkmark.seal", tint: ThemeColors.swatch(.green))
            }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text("Module").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Type").frame(width: 80, alignment: .leading)
                    Text("ECTS").frame(width: 60, alignment: .trailing)
                    Text("Graded").frame(width: 80, alignment: .trailing)
                    Text("Grade").frame(width: 70, alignment: .trailing)
                    Text("Status").frame(width: 110, alignment: .leading)
                }
                .font(.app(.caption).weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.vertical, 8)
                Divider()
                ForEach(group.modules) { module in
                    moduleRow(module)
                    Divider().opacity(0.4)
                }
            }
            .cardSurface(cornerRadius: 12)
        }
    }

    private func moduleRow(_ module: Module) -> some View {
        let final = module.finalGrade
        let current = module.currentAverage
        return Button {
            if !module.isArchived && app.semesters.semester(id: module.semesterID)?.isArchived != true {
                app.open(module, tab: .grades)
            }
        } label: {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    ModuleBadge(module: module, size: 22)
                    Text(module.name).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Chip(text: module.isPassFail ? "Pass/Fail" : "Graded", tint: module.isPassFail ? ThemeColors.swatch(.purple) : .secondary)
                    .frame(width: 80, alignment: .leading)
                Text(module.credits.map { GradeFormat.grade($0) } ?? "–")
                    .frame(width: 60, alignment: .trailing)
                    .foregroundStyle(module.credits == nil ? .tertiary : .primary)
                Text(module.grades.isEmpty ? "–" : GradeFormat.percent(module.gradedWeight))
                    .frame(width: 80, alignment: .trailing).foregroundStyle(.secondary)
                Text((final ?? current).map(GradeFormat.grade) ?? "–")
                    .font(.app(.body).weight(final != nil && !module.isPassFail ? .bold : .regular))
                    .foregroundStyle(module.isPassFail ? AnyShapeStyle(.secondary)
                                     : AnyShapeStyle(final.map { scale.isPassing($0) ? ThemeColors.swatch(.green) : ThemeColors.swatch(.red) } ?? .secondary))
                    .frame(width: 70, alignment: .trailing)
                status(module).frame(width: 110, alignment: .leading)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func status(_ module: Module) -> some View {
        if let passed = module.hasPassed(scale) {
            passed
                ? Chip(text: "Passed", systemImage: "checkmark", tint: ThemeColors.swatch(.green))
                : Chip(text: "Failed", systemImage: "xmark", tint: ThemeColors.swatch(.red))
        } else if module.grades.isEmpty && !module.isPassFail {
            Chip(text: "No parts", tint: .secondary)
        } else {
            Chip(text: "In progress", systemImage: "hourglass", tint: ThemeColors.swatch(.orange))
        }
    }

    private func stat(_ label: String, _ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.app(.caption)).foregroundStyle(.secondary)
            Text(value).font(.app(size: 24, weight: .bold))
            Text(detail).font(.app(.caption2)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(cornerRadius: 12)
    }

    // MARK: Numbers

    private func isPassed(_ module: Module) -> Bool { module.hasPassed(scale) ?? false }

    /// ECTS-weighted average of final grades.
    private func average(of modules: [Module]) -> Double? {
        let done = modules.filter { !$0.isPassFail }.compactMap { m in m.finalGrade.map { ($0, m.credits ?? 1) } }
        let weight = done.reduce(0) { $0 + $1.1 }
        guard weight > 0 else { return nil }
        return done.reduce(0) { $0 + $1.0 * $1.1 } / weight
    }

    private func credits(earnedIn modules: [Module]) -> String {
        GradeFormat.grade(modules.filter(isPassed).reduce(0) { $0 + ($1.credits ?? 0) })
    }

    private func credits(plannedIn modules: [Module]) -> String {
        GradeFormat.grade(modules.reduce(0) { $0 + ($1.credits ?? 0) })
    }
}
