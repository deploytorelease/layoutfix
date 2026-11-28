import AppKit
import Carbon
import LayoutFixCore

final class CommandTapMonitor: ObservableObject {
    @Published private(set) var left: String
    @Published private(set) var right: String
    @Published private(set) var requested: Bool
    @Published private(set) var isRunning = false
    @Published private(set) var message: String?

    private let defaults: UserDefaults
    private var detector = CommandTap()
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        left = defaults.string(forKey: "LeftCommandSource") ?? ""
        right = defaults.string(forKey: "RightCommandSource") ?? ""
        requested = defaults.bool(forKey: "CommandTapEnabled")
        if requested { start() }
    }

    deinit {
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
    }

    func assign(_ id: String, to side: CommandTap.Side) {
        switch side {
        case .left:
            left = id
            defaults.set(id, forKey: "LeftCommandSource")
        case .right:
            right = id
            defaults.set(id, forKey: "RightCommandSource")
        }
        detector.cancel()
        if left.isEmpty && right.isEmpty && isRunning { stop() }
        if requested && !isRunning { start() }
    }

    func setEnabled(_ enabled: Bool) {
        requested = enabled
        defaults.set(enabled, forKey: "CommandTapEnabled")
        if enabled { start() } else { stop() }
    }

    func requestPermission() {
        guard requested else { return }
        if CGPreflightListenEventAccess() || CGRequestListenEventAccess() {
            start()
        } else {
            message = "Enable SwiftGlobe in Input Monitoring, then quit and reopen the app if macOS asks."
            _ = KeyboardSettings.inputMonitoring.open()
        }
    }

    func refresh() {
        guard requested else { return }
        if isRunning && !CGPreflightListenEventAccess() { stop() }
        start()
    }

    private func start() {
        guard !isRunning else { return }
        guard !left.isEmpty || !right.isEmpty else {
            message = "Choose at least one input source."
            return
        }
        guard CGPreflightListenEventAccess() else {
            message = "Input Monitoring is required for Command taps in other apps."
            return
        }
        let types: [CGEventType] = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, context in
                if let context {
                    Unmanaged<CommandTapMonitor>.fromOpaque(context).takeUnretainedValue().handle(type, event)
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            message = "Could not start monitoring. Reopen SwiftGlobe after granting permission."
            return
        }
        self.tap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        isRunning = true
        message = nil
    }

    private func stop() {
        detector.cancel()
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        runLoopSource = nil
        tap = nil
        isRunning = false
        message = nil
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            detector.cancel()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }

        guard type == .flagsChanged else {
            detector.cancel()
            return
        }
        guard !IsSecureEventInputEnabled() else {
            detector.cancel()
            return
        }

        let side: CommandTap.Side
        switch event.getIntegerValueField(.keyboardEventKeycode) {
        case Int64(kVK_Command): side = .left
        case Int64(kVK_RightCommand): side = .right
        default:
            detector.cancel()
            return
        }
        let flags = event.flags
        let sideMask: UInt64 = side == .left ? 0x0000_0008 : 0x0000_0010
        let otherMask: UInt64 = side == .left ? 0x0000_0010 : 0x0000_0008
        let otherModifiers: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskSecondaryFn]
        let time = Double(event.timestamp) / 1_000_000_000
        if flags.contains(.maskCommand) {
            guard flags.rawValue & sideMask != 0 else {
                detector.cancel()
                return
            }
            let alone = flags.intersection(otherModifiers).isEmpty && flags.rawValue & otherMask == 0
            detector.pressed(side, at: time, alone: alone)
            return
        }
        guard let tapped = detector.released(side, at: time, alone: flags.intersection(otherModifiers).isEmpty) else { return }
        let id = tapped == .left ? left : right
        guard !id.isEmpty else { return }
        // Finish outside the event tap callback to keep delivery latency low.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isRunning else { return }
            if InputSource.current?.id == id || InputSource.select(id: id) {
                self.message = nil
            } else {
                self.message = "The assigned layout is unavailable. Choose another input source."
            }
        }
    }
}
