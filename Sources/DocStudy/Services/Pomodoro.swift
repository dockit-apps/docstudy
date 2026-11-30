import AppKit
import Foundation
import Observation
import UserNotifications

/// A Pomodoro timer bound to one study block. Focus phases that run to the end are
/// counted in that block's session. Only one timer runs at a time.
@Observable
@MainActor
final class PomodoroTimer {
    enum Phase: String {
        case focus = "Focus", shortBreak = "Short Break", longBreak = "Long Break"
        var isBreak: Bool { self != .focus }
    }

    enum State { case idle, running, paused }

    private(set) var block: BlockRef?
    private(set) var phase: Phase = .focus
    private(set) var state: State = .idle
    /// When the running phase ends.
    private(set) var endsAt: Date?
    /// Time left while paused.
    private(set) var remaining: TimeInterval = 0
    /// Focus phases finished in the current run (drives the long break).
    private(set) var finishedFocus = 0

    // Settings (minutes), kept in UserDefaults.
    var focusMinutes: Int { didSet { save() } }
    var shortBreakMinutes: Int { didSet { save() } }
    var longBreakMinutes: Int { didSet { save() } }
    var longBreakEvery: Int { didSet { save() } }
    var autoStartNext: Bool { didSet { save() } }

    /// Called when a focus phase runs to the end, with its length in seconds.
    @ObservationIgnored var onFocusFinished: ((BlockRef, Double) -> Void)?
    @ObservationIgnored private var ticker: Task<Void, Never>?

    init() {
        let d = UserDefaults.standard
        focusMinutes = d.object(forKey: "pomodoro.focus") as? Int ?? 25
        shortBreakMinutes = d.object(forKey: "pomodoro.short") as? Int ?? 5
        longBreakMinutes = d.object(forKey: "pomodoro.long") as? Int ?? 15
        longBreakEvery = d.object(forKey: "pomodoro.every") as? Int ?? 4
        autoStartNext = d.object(forKey: "pomodoro.autostart") as? Bool ?? false
    }

    private func save() {
        let d = UserDefaults.standard
        d.set(focusMinutes, forKey: "pomodoro.focus")
        d.set(shortBreakMinutes, forKey: "pomodoro.short")
        d.set(longBreakMinutes, forKey: "pomodoro.long")
        d.set(longBreakEvery, forKey: "pomodoro.every")
        d.set(autoStartNext, forKey: "pomodoro.autostart")
    }

    func length(of phase: Phase) -> TimeInterval {
        switch phase {
        case .focus: Double(focusMinutes) * 60
        case .shortBreak: Double(shortBreakMinutes) * 60
        case .longBreak: Double(longBreakMinutes) * 60
        }
    }

    func isRunning(for ref: BlockRef) -> Bool { block == ref && state != .idle }

    func timeLeft(at date: Date = .now) -> TimeInterval {
        switch state {
        case .running: max(0, (endsAt ?? date).timeIntervalSince(date))
        case .paused: remaining
        case .idle: length(of: phase)
        }
    }

    // MARK: Controls

    func start(for ref: BlockRef) {
        if block != ref {
            block = ref
            phase = .focus
            finishedFocus = 0
        }
        Self.requestNotifications()
        begin(seconds: state == .paused ? remaining : length(of: phase))
    }

    func pause() {
        guard state == .running else { return }
        remaining = timeLeft()
        endsAt = nil
        state = .paused
        ticker?.cancel()
    }

    /// Ends the current phase early; a skipped focus phase doesn't count.
    func skip() {
        guard block != nil else { return }
        advance(countFocus: false)
    }

    func reset() {
        ticker?.cancel()
        state = .idle
        phase = .focus
        endsAt = nil
        remaining = 0
        finishedFocus = 0
        block = nil
    }

    private func begin(seconds: TimeInterval) {
        endsAt = Date.now.addingTimeInterval(seconds)
        state = .running
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, self.state == .running, let end = self.endsAt else { return }
                if Date.now >= end { self.advance(countFocus: true); return }
            }
        }
    }

    private func advance(countFocus: Bool) {
        ticker?.cancel()
        let finished = phase
        if finished == .focus {
            if countFocus, let block { onFocusFinished?(block, length(of: .focus)) }
            finishedFocus += 1
            phase = finishedFocus % max(longBreakEvery, 1) == 0 ? .longBreak : .shortBreak
        } else {
            phase = .focus
        }
        if countFocus { notify(finished: finished) }
        if autoStartNext {
            begin(seconds: length(of: phase))
        } else {
            state = .idle
            endsAt = nil
            remaining = 0
        }
    }

    // MARK: Notifications

    private static func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func notify(finished: Phase) {
        NSSound(named: finished == .focus ? "Glass" : "Hero")?.play()
        let content = UNMutableNotificationContent()
        content.title = finished == .focus ? "Focus done – time for a break" : "Break over – back to focus"
        content.body = finished == .focus
            ? "\(phase == .longBreak ? longBreakMinutes : shortBreakMinutes) min \(phase == .longBreak ? "long " : "")break."
            : "\(focusMinutes) min focus."
        content.sound = nil
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}
