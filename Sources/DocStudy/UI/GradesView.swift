import EventKit
import SwiftUI

/// A module's graded parts (grade + share of the final grade), the running average and what's
/// still needed to pass or reach a target.
struct GradesView: View {
    @Environment(AppModel.self) private var app
    let module: Module
    @ViewState private var target: Double?
    @ViewState private var examEvents: [EKEvent] = []

    private var scale: GradeScale { .current }

    /// Edits go straight to the module store.
    private var grades: Binding<[GradeEntry]> {
        Binding(
            get: { app.modules.module(id: module.id)?.grades ?? [] },
            set: { list in
                guard var updated = app.modules.module(id: module.id) else { return }
                updated.grades = list
                app.modules.update(updated)
            }
        )
    }

    var body: some View {
        let current = app.modules.module(id: module.id) ?? module
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                modePicker(current)
                if current.isPassFail { passFail(current) }
                summary(current)
                parts(current)
            }
            .padding(24)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .task(id: app.calendar.revision) {
            let cal = Calendar.current
            examEvents = app.calendar.events(for: module, from: cal.date(byAdding: .month, value: -6, to: .now)!,
                                             to: cal.date(byAdding: .month, value: 6, to: .now)!)
                .filter { !$0.isStudyBlock }
        }
    }

    // MARK: Mode

    /// Updates the module in the store.
    private func change(_ edit: (inout Module) -> Void) {
        guard var updated = app.modules.module(id: module.id) else { return }
        edit(&updated)
        app.modules.update(updated)
    }

    private func modePicker(_ module: Module) -> some View {
        HStack {
            Picker("Assessment", selection: Binding(get: { module.isPassFail }, set: { value in change { $0.isPassFail = value } })) {
                Text("Graded").tag(false)
                Text("Pass / Fail").tag(true)
            }
            .pickerStyle(.segmented)
            .fixedSize()
            Spacer()
        }
    }

    private func passFail(_ module: Module) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Result").font(.app(.caption)).foregroundStyle(.secondary)
                    Picker("Result", selection: Binding(get: { module.passed }, set: { value in change { $0.passed = value } })) {
                        Text("Open").tag(Bool?.none)
                        Text("Passed").tag(Bool?.some(true))
                        Text("Failed").tag(Bool?.some(false))
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardSurface(cornerRadius: 12)

            }
            Text("Pass/fail: the result above decides. Grades below are for your overview; they don't count towards averages. Without a result set, the grades decide whether it's passed.")
                .font(.app(.caption)).foregroundStyle(.secondary)
        }
    }

    // MARK: Summary

    private func summary(_ module: Module) -> some View {
        let average = module.currentAverage
        let targetGrade = target ?? scale.passing
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                stat(module.isPassFail ? "Average (not counted)" : module.finalGrade != nil ? "Final grade" : "Current average",
                     average.map(GradeFormat.grade) ?? "–",
                     average.map { scale.isPassing($0) ? ThemeColors.swatch(.green) : ThemeColors.swatch(.red) } ?? .secondary)
                stat("Graded", "\(GradeFormat.percent(module.gradedWeight)) of 100 %", .secondary)
                stat("Open", GradeFormat.percent(module.openWeight), .secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text("ECTS").font(.app(.caption)).foregroundStyle(.secondary)
                    TextField("–", value: Binding(
                        get: { app.modules.module(id: module.id)?.credits },
                        set: { value in
                            guard var updated = app.modules.module(id: module.id) else { return }
                            updated.credits = value
                            app.modules.update(updated)
                        }
                    ), format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                }
                .padding(14)
                .cardSurface(cornerRadius: 12)
            }

            if abs(module.totalWeight - 100) > 0.01 && !module.grades.isEmpty {
                Label("The parts add up to \(GradeFormat.percent(module.totalWeight)), not 100 %.", systemImage: "exclamationmark.triangle.fill")
                    .font(.app(.callout))
                    .foregroundStyle(ThemeColors.swatch(.orange))
            }

            // What's needed in the open parts
            if module.openWeight > 0.001 && !module.grades.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text("Needed in the open \(GradeFormat.percent(module.openWeight))").font(.app(.headline))
                        Spacer()
                        Text("Target").foregroundStyle(.secondary)
                        TextField("", value: Binding(get: { target ?? scale.passing }, set: { target = $0 }), format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 60)
                    }
                    neededLine("to pass (\(GradeFormat.grade(scale.passing)))", module.neededAverage(for: scale.passing))
                    if targetGrade != scale.passing {
                        neededLine("for \(GradeFormat.grade(targetGrade))", module.neededAverage(for: targetGrade))
                    }
                }
                .padding(14)
                .cardSurface(cornerRadius: 12)
            }
        }
    }

    private func neededLine(_ label: String, _ needed: Double?) -> some View {
        HStack(spacing: 6) {
            Text("Average \(label):")
            if let needed {
                let low = scale.range.lowerBound, high = scale.range.upperBound
                let impossible = scale.higherIsBetter ? needed > high : needed < low
                let done = scale.higherIsBetter ? needed <= low : needed >= high
                if impossible {
                    Text("not reachable any more").foregroundStyle(ThemeColors.swatch(.red))
                } else if done {
                    Text("already safe").foregroundStyle(ThemeColors.swatch(.green))
                } else {
                    Text(GradeFormat.grade(needed)).font(.app(.body).weight(.bold))
                }
            } else {
                Text("–")
            }
        }
        .font(.app(.callout))
    }

    private func stat(_ label: String, _ value: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.app(.caption)).foregroundStyle(.secondary)
            Text(value).font(.app(size: 22, weight: .bold)).foregroundStyle(tint)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(cornerRadius: 12)
    }

    // MARK: Parts

    private func parts(_ module: Module) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("Parts", count: module.grades.count) {
                if !unusedExams(module).isEmpty {
                    Menu {
                        ForEach(unusedExams(module), id: \.blockKey) { event in
                            Button("\(event.title ?? "")  ·  \(Format.due(event.startDate, hasTime: false))") {
                                grades.wrappedValue.append(GradeEntry(title: event.title ?? "Exam", weight: 0, date: event.startDate))
                            }
                        }
                    } label: { Label("From Calendar", systemImage: "calendar") }
                    .fixedSize()
                }
                Button {
                    let remaining = max(0, 100 - module.totalWeight)
                    grades.wrappedValue.append(GradeEntry(title: "Exam \(module.grades.count + 1)", weight: remaining))
                } label: { Label("Add Part", systemImage: "plus") }
                .neutralButton()
            }

            if module.grades.isEmpty {
                EmptyState(symbol: "graduationcap", title: "No grades yet",
                           detail: "Add the graded parts of \(module.name), e.g. two exams worth 30 % and 70 %. Enter a grade once you have it.")
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Text("Counts").frame(width: 46, alignment: .leading)
                        Text("Part").frame(maxWidth: .infinity, alignment: .leading)
                        Text("Date").frame(width: 120, alignment: .leading)
                        Text("Weight").frame(width: 90, alignment: .leading)
                        Text("Grade").frame(width: 80, alignment: .leading)
                        Spacer().frame(width: 24)
                    }
                    .font(.app(.caption).weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    Divider()
                    ForEach(grades) { $entry in
                        GradeRow(entry: $entry, scale: scale) {
                            grades.wrappedValue.removeAll { $0.id == entry.id }
                        }
                        Divider().opacity(0.4)
                    }
                }
                .cardSurface(cornerRadius: 12)
            }
        }
    }

    private func unusedExams(_ module: Module) -> [EKEvent] {
        let used = Set(module.grades.map(\.title))
        var seen = Set<String>()
        return examEvents.filter { !used.contains($0.title ?? "") && seen.insert($0.title ?? "").inserted }
    }
}

private struct GradeRow: View {
    @Binding var entry: GradeEntry
    let scale: GradeScale
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: $entry.counts)
                .toggleStyle(.checkbox)
                .labelsHidden()
                .help(entry.counts ? "Counts towards the final grade" : "Shown only, not part of the final grade")
                .frame(width: 46, alignment: .leading)
            TextField("Part", text: $entry.title)
                .textFieldStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !entry.counts {
                Chip(text: "not counted", tint: .secondary)
            }
            DatePicker("", selection: Binding(get: { entry.date ?? .now }, set: { entry.date = $0 }), displayedComponents: .date)
                .labelsHidden()
                .opacity(entry.date == nil ? 0.4 : 1)
                .frame(width: 120, alignment: .leading)
            HStack(spacing: 2) {
                TextField("0", value: $entry.weight, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 60)
                Text("%").foregroundStyle(.secondary)
            }
            .frame(width: 90, alignment: .leading)
            TextField("–", value: $entry.grade, format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 60)
                .foregroundStyle(entry.grade.map { scale.isPassing($0) ? ThemeColors.swatch(.green) : ThemeColors.swatch(.red) } ?? .primary)
                .frame(width: 80, alignment: .leading)
            Button(action: onDelete) { Image(systemName: "minus.circle") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .frame(width: 24)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .opacity(entry.counts ? 1 : 0.55)
    }
}
