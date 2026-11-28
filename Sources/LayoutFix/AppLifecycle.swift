import AppKit
import Carbon
import ServiceManagement
import SwiftUI

@main
enum LayoutFixApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let lifecycle = AppLifecycle()
        app.delegate = lifecycle
        app.setActivationPolicy(.regular)
        withExtendedLifetime(lifecycle) { app.run() }
    }
}

@MainActor
private final class AppLifecycle: NSObject, NSApplicationDelegate {
    private let commandTaps = CommandTapMonitor()
    private let directShortcuts = DirectShortcuts()
    private var window: NSWindow?
    private var pageHeights: [CGFloat: CGFloat] = [:]
    private var statusItem: NSStatusItem?
    private var menuObserver: NSObjectProtocol?
    private var showsMenuIcon = false
    private var backgroundLaunch = CommandLine.arguments.contains("--background")

    func applicationWillFinishLaunching(_ notification: Notification) {
        let event = NSAppleEventManager.shared().currentAppleEvent
        if event?.eventID == kAEOpenApplication,
           event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem {
            backgroundLaunch = true
        }
        NSApp.mainMenu = makeMainMenu()
        if let url = Bundle.main.url(forResource: "SwiftGlobe", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) {
            NSApp.applicationIconImage = icon
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        updateStatusItem()
        LoginLaunch.migrate()
        menuObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateStatusItem() }
        }
        if !backgroundLaunch { showSettings() }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        commandTaps.refresh()
        directShortcuts.refresh()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc private func showSettings() {
        if window == nil {
            let content = ContentView { [weak self] from, to in self?.fitWindow(from: from, to: to) }
                .environmentObject(commandTaps)
                .environmentObject(directShortcuts)
                .frame(minWidth: 680, minHeight: 290)
            let window = NSWindow(contentViewController: NSHostingController(rootView: content))
            window.title = "SwiftGlobe"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            let size = NSSize(width: 740, height: ContentView.initialPage.windowHeight)
            let availableHeight = NSScreen.main?.visibleFrame.height ?? (size.height + 40)
            window.setContentSize(NSSize(width: size.width, height: min(size.height, availableHeight - 40)))
            window.contentMinSize = NSSize(width: 680, height: 290)
            window.center()
            window.isReleasedWhenClosed = false
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func fitWindow(from previousHeight: CGFloat, to preferredHeight: CGFloat) {
        guard let window, let content = window.contentView, let screen = window.screen,
              !window.styleMask.contains(.fullScreen) else { return }
        pageHeights[previousHeight] = content.bounds.height
        let desiredHeight = pageHeights[preferredHeight] ?? preferredHeight
        let chrome = window.frame.height - content.bounds.height
        let visible = screen.visibleFrame
        let height = min(desiredHeight + chrome, visible.height)
        let top = min(window.frame.maxY, visible.maxY)
        var frame = window.frame
        frame.size.height = height
        frame.origin.y = max(visible.minY, top - height)
        window.setFrame(frame, display: true)
    }

    private func updateStatusItem() {
        let show = UserDefaults.standard.bool(forKey: "ShowMenuBarIcon")
        guard show != showsMenuIcon else { return }
        showsMenuIcon = show
        if !show {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
            return
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "globe", accessibilityDescription: "SwiftGlobe")
        item.button?.toolTip = "SwiftGlobe"
        let menu = NSMenu()
        menu.addItem(makeItem("Open SwiftGlobe", #selector(showSettings)))
        menu.addItem(makeItem("Hide Menu Bar Icon", #selector(hideStatusItem)))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit SwiftGlobe", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.menu = menu
        statusItem = item
    }

    @objc private func hideStatusItem() {
        UserDefaults.standard.set(false, forKey: "ShowMenuBarIcon")
        updateStatusItem()
    }

    private func makeItem(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func makeMainMenu() -> NSMenu {
        let menu = NSMenu()
        let app = NSMenu(title: "SwiftGlobe")
        app.addItem(makeItem("Settings…", #selector(showSettings), key: ","))
        app.addItem(.separator())
        app.addItem(withTitle: "Hide SwiftGlobe", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit SwiftGlobe", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = NSMenu(title: "File")
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [("Undo", "undo:", "z"), ("Redo", "redo:", "Z"),
                                     ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
                                     ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        for submenu in [app, file, edit] {
            let item = NSMenuItem()
            item.submenu = submenu
            menu.addItem(item)
        }
        return menu
    }
}

enum LoginLaunch {
    private static var service: SMAppService {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.deploytorelease.layoutfix"
        return .agent(plistName: "\(bundleID).login.plist")
    }

    static var status: SMAppService.Status {
        let current = service.status
        if current == .enabled || current == .requiresApproval { return current }
        let legacy = SMAppService.mainApp.status
        return legacy == .enabled || legacy == .requiresApproval ? legacy : current
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try service.register()
        } else {
            if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
            }
            if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                try SMAppService.mainApp.unregister()
            }
        }
    }

    static func migrate() {
        guard SMAppService.mainApp.status == .enabled else { return }
        do {
            if service.status == .notRegistered { try service.register() }
            if service.status == .enabled { try SMAppService.mainApp.unregister() }
        } catch {
            // Keep the existing login item if its replacement is unavailable.
        }
    }
}
