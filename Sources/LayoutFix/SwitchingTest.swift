import AppKit
import SwiftUI

final class SwitchingTest: ObservableObject {
    enum Slot: String, CaseIterable, Codable, Identifiable {
        case baseline = "Before", after = "After"
        var id: String { rawValue }
    }

    struct Result: Codable {
        let from: String
        let to: String
        let oldLayoutLetters: Int
        let comparableLetters: Int
    }

    private struct Key {
        let code: UInt16
        let flags: NSEvent.ModifierFlags
        let character: String
    }

    private struct Trial {
        let before: InputSource
        let shortcuts: [KeyboardShortcut]
        let slot: Slot
        var after: InputSource?
        var keys: [Key] = []
    }

    @Published private(set) var results: [Slot: Result] = [:]
    @Published private(set) var isRunning = false
    @Published private(set) var prompt = "Choose a result to record."

    private let storage = "SwitchingTestResults"
    private var trial: Trial?
    private var monitor: Any?
    private var timer: Timer?

    init() {
        if let data = UserDefaults.standard.data(forKey: storage),
           let saved = try? JSONDecoder().decode([Slot: Result].self, from: data) {
            results = saved
        }
    }

    func start(slot: Slot, diagnostics: KeyboardDiagnostics) {
        cancel()
        guard let source = InputSource.current else {
            prompt = "macOS did not report an active input source."
            return
        }
        guard diagnostics.inputSources.count > 1 else {
            prompt = "Enable at least two input sources in System Settings."
            return
        }
        let newTrial = Trial(before: source, shortcuts: diagnostics.switchShortcuts, slot: slot)
        trial = newTrial
        isRunning = true
        prompt = "Switch once, then immediately type five letters."
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.observe(event)
            return event
        }
        let deadline = ProcessInfo.processInfo.systemUptime + 12
        let timer = Timer(timeInterval: 0.01, repeats: true) { [weak self] _ in
            self?.sample(deadline: deadline)
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func cancel(message: String = "Choose a result to record.") {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        timer?.invalidate()
        timer = nil
        trial = nil
        isRunning = false
        prompt = message
    }

    func clear() {
        cancel()
        results = [:]
        UserDefaults.standard.removeObject(forKey: storage)
    }

    private func observe(_ event: NSEvent) {
        guard var trial else { return }
        if event.type == .keyDown, event.isARepeat { return }
        let isSwitchEvent = trial.shortcuts.contains { $0.matches(event) }
        if isSwitchEvent, trial.after == nil {
            trial.keys.removeAll()
        } else if trial.keys.count < 5, event.type == .keyDown,
                  event.modifierFlags.intersection([.control, .command]).isEmpty,
                  let character = event.characters,
                  character.unicodeScalars.contains(where: CharacterSet.letters.contains) {
            trial.keys.append(Key(
                code: event.keyCode, flags: event.modifierFlags,
                character: character.precomposedStringWithCanonicalMapping
            ))
        }
        self.trial = trial
    }

    private func sample(deadline: TimeInterval) {
        guard var trial else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let source = InputSource.current {
            if trial.after == nil, source.id != trial.before.id {
                trial.after = source
                self.trial = trial
                if trial.keys.count < 5 { prompt = "Switch detected. Finish typing the five letters." }
            } else if let after = trial.after, source.id != after.id {
                cancel(message: "More than one change was detected. Try switching once.")
                return
            }
        }
        if let after = trial.after,
           trial.keys.count == 5 || now > deadline {
            finish(trial, after: after)
        } else if now > deadline {
            cancel(message: "No layout change detected. Try again with your usual shortcut.")
        }
    }

    private func finish(_ trial: Trial, after: InputSource) {
        guard trial.keys.count == 5 else {
            cancel(message: "Incomplete sample. Try again and type five letters after switching.")
            return
        }
        var comparable = 0
        var oldLayout = 0
        for key in trial.keys {
            guard let previous = trial.before.character(for: key.code, flags: key.flags),
                  let next = after.character(for: key.code, flags: key.flags),
                  previous != next, key.character == previous || key.character == next else { continue }
            comparable += 1
            if key.character == previous { oldLayout += 1 }
        }
        guard comparable > 0 else {
            cancel(message: "These keys could not distinguish the layouts. Try letters that differ between them.")
            return
        }
        results[trial.slot] = Result(
            from: trial.before.name, to: after.name,
            oldLayoutLetters: oldLayout, comparableLetters: comparable
        )
        if let data = try? JSONEncoder().encode(results) { UserDefaults.standard.set(data, forKey: storage) }
        cancel(message: "\(trial.slot.rawValue) result saved.")
    }
}
