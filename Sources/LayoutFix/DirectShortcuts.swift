import AppKit
import Carbon

final class DirectShortcuts: ObservableObject {
    @Published private(set) var bindings: [String: KeyboardShortcut]
    @Published private(set) var recording: String?
    @Published private(set) var errors: [String: String] = [:]
    @Published private(set) var enabled: Bool

    private let defaults: UserDefaults
    private var handler: EventHandlerRef?
    private var monitor: Any?
    private var sourceObserver: NSObjectProtocol?
    private var registrations: [String: (reference: EventHotKeyRef, id: UInt32)] = [:]
    private var nextID: UInt32 = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.object(forKey: "DirectShortcutsEnabled") as? Bool ?? true
        bindings = defaults.data(forKey: "DirectShortcuts").flatMap {
            try? JSONDecoder().decode([String: KeyboardShortcut].self, from: $0)
        } ?? [:]

        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == 0x53474C42 else { return OSStatus(eventNotHandledErr) }
            return Unmanaged<DirectShortcuts>.fromOpaque(context).takeUnretainedValue().activate(id.id)
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        sourceObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String),
            object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
        refresh()
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
        if let sourceObserver { DistributedNotificationCenter.default().removeObserver(sourceObserver) }
        for entry in registrations.values { UnregisterEventHotKey(entry.reference) }
        if let handler { RemoveEventHandler(handler) }
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        defaults.set(value, forKey: "DirectShortcutsEnabled")
        cancelRecording()
    }

    func record(for source: String) {
        guard enabled, recording == nil else { return }
        recording = source
        refresh()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recording == source else { return event }
            if event.isARepeat { return nil }
            self.finishRecording(event, source: source)
            return nil
        }
    }

    func cancelRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
        refresh()
    }

    func remove(for source: String) {
        bindings.removeValue(forKey: source)
        save()
        cancelRecording()
    }

    func refresh() {
        let diagnostics = KeyboardDiagnostics()
        let available = Set(diagnostics.inputSources.map(\.id))
        let wanted = enabled && recording == nil ? bindings.filter { available.contains($0.key) } : [:]
        for source in Array(registrations.keys) where wanted[source] == nil {
            unregister(source)
        }
        guard enabled, recording == nil else { return }
        errors = [:]
        for (source, shortcut) in wanted where registrations[source] == nil {
            if let failure = register(shortcut, for: source, diagnostics: diagnostics) { errors[source] = failure }
        }
    }

    private func finishRecording(_ event: NSEvent, source: String) {
        cancelRecording()
        if event.keyCode == UInt16(kVK_Escape), event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
            return
        }

        let shortcut = KeyboardShortcut(event: event)
        guard shortcut.hasTriggerModifier else {
            errors[source] = "Use Command, Control, or Option together with another key."
            return
        }
        if bindings.contains(where: { $0.key != source && $0.value == shortcut }) {
            errors[source] = "This shortcut already selects another layout."
            return
        }
        if bindings[source] == shortcut, registrations[source] != nil { return }
        let diagnostics = KeyboardDiagnostics()
        guard diagnostics.inputSources.contains(where: { $0.id == source }) else { return }
        if let failure = register(shortcut, for: source, diagnostics: diagnostics) {
            errors[source] = failure
            return
        }
        bindings[source] = shortcut
        save()
    }

    private func register(_ shortcut: KeyboardShortcut, for source: String, diagnostics: KeyboardDiagnostics) -> String? {
        let conflicts = diagnostics.shortcutConflicts(for: shortcut, ignoring: [])
        if !conflicts.isEmpty { return "Already used by " + conflicts.joined(separator: ", ") + "." }
        guard handler != nil else { return "SwiftGlobe could not start global shortcuts." }
        nextID &+= 1
        let id = EventHotKeyID(signature: 0x53474C42, id: nextID)
        var reference: EventHotKeyRef?
        let result = RegisterEventHotKey(UInt32(shortcut.keyCode), shortcut.carbonModifiers,
                                         id, GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &reference)
        guard result == noErr, let reference else { return "macOS could not register this shortcut. Try another combination." }
        unregister(source)
        registrations[source] = (reference, id.id)
        return nil
    }

    private func unregister(_ source: String) {
        if let registration = registrations.removeValue(forKey: source) {
            UnregisterEventHotKey(registration.reference)
        }
    }

    private func activate(_ id: UInt32) -> OSStatus {
        guard let source = registrations.first(where: { $0.value.id == id })?.key else {
            return OSStatus(eventNotHandledErr)
        }
        if InputSource.current?.id != source, !InputSource.select(id: source) {
            unregister(source)
            errors[source] = "Could not switch to this layout. Check your enabled input sources."
        }
        return noErr
    }

    private func save() {
        if let data = try? JSONEncoder().encode(bindings) { defaults.set(data, forKey: "DirectShortcuts") }
    }
}
