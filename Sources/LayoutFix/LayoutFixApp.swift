import AppKit
import LayoutFixCore
import ServiceManagement
import SwiftUI

struct ContentView: View {
    let fitWindow: (CGFloat, CGFloat) -> Void
    @EnvironmentObject private var commandTaps: CommandTapMonitor
    @EnvironmentObject private var directShortcuts: DirectShortcuts
    @AppStorage("ShowMenuBarIcon") private var showMenuBarIcon = false
    @State private var loginStatus = LoginLaunch.status
    @State private var loginError: String?
    @StateObject private var switchingTest = SwitchingTest()
    @FocusState private var testFocused: Bool
    @State private var diagnostics = KeyboardDiagnostics()
    @State private var status: IndicatorFix.Status?
    @State private var feedback: String?
    @State private var error: String?
    @State private var sample = ""
    static let initialPage: Page = .switching
    @State private var page = initialPage
    @State private var showCommandTaps = false
    @State private var showInputSources = false
    @State private var showAdvanced = false
    @State private var showHelp = false
    @State private var showOtherOptions = false
    @State private var textDraft = TextToolsView.Draft()
    @State private var settingsError: String?
    @State private var conflictingSetting: KeyboardChange?
    @State private var confirmsExternalChanges = false
    @State private var confirmsRestoreAll = false
    @State private var sourceError: String?
    @State private var preferences: [KeyboardChange: Int] = [:]
    @State private var restorable: Set<KeyboardChange> = []
    @State private var changeFeedback: String?

    enum Page: String, CaseIterable, Identifiable {
        case switching = "Switching", layouts = "Layouts", textTools = "Text Tools", general = "General"
        var id: Self { self }

        var windowHeight: CGFloat {
            switch self {
            case .layouts: return 465
            case .switching: return 700
            case .textTools: return 660
            case .general: return 310
            }
        }

        var icon: String {
            switch self {
            case .layouts: return "command"
            case .switching: return "arrow.left.arrow.right"
            case .textTools: return "text.cursor"
            case .general: return "gearshape"
            }
        }
    }

    private func indicatorFix() throws -> IndicatorFix {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: false
        )
        return try IndicatorFix(
            preference: SystemIndicatorPreference(),
            backupURL: support.appendingPathComponent("LayoutFix/OriginalIndicator.plist")
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            navigation
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let settingsError, page != .textTools {
                        Label(settingsError, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                        if conflictingSetting != nil {
                            Button("Use current system settings…") { confirmsExternalChanges = true }
                        }
                    }
                    if let changeFeedback, page != .textTools {
                        Label(changeFeedback, systemImage: "checkmark.circle")
                            .foregroundStyle(.secondary)
                    }
                    switch page {
                    case .layouts:
                        shortcutsSection
                    case .switching:
                        switchingOptions
                        testSection
                    case .general:
                        generalSection
                    case .textTools:
                        TextToolsView(sources: diagnostics.inputSources, draft: $textDraft)
                    }
                }
                .padding(.horizontal, 27)
                .padding(.vertical, 23)
                .frame(maxWidth: 840, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(page)
            .background(GlobeDesign.canvas)
        }
        .tint(GlobeDesign.accent)
        .alert("Use current system settings?", isPresented: $confirmsExternalChanges) {
            Button("Use Current Settings") {
                if let conflictingSetting { acceptExternalChanges(for: conflictingSetting) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("SwiftGlobe will discard the older backup for this setting and keep the macOS value. Your next edit will save a new backup.")
        }
        .confirmationDialog("Restore switching settings?", isPresented: $confirmsRestoreAll, titleVisibility: .visible) {
            Button("Restore All Changes") { restoreAllChanges() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Restore backed-up system settings and turn off SwiftGlobe shortcuts and Command taps. Your layout assignments will be kept.")
        }
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
            loginStatus = LoginLaunch.status
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            if directShortcuts.recording != nil { directShortcuts.cancelRecording() }
            if switchingTest.isRunning {
                switchingTest.cancel(message: "Test stopped when SwiftGlobe lost focus.")
                sample = ""
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
            if directShortcuts.recording != nil { directShortcuts.cancelRecording() }
            if switchingTest.isRunning { switchingTest.cancel() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSTextInputContext.keyboardSelectionDidChangeNotification)) { _ in
            diagnostics = KeyboardDiagnostics()
        }
        .onChange(of: testFocused) { _, focused in
            if !focused, switchingTest.isRunning {
                switchingTest.cancel(message: "Focus the test field and try again.")
                sample = ""
            }
        }
        .onChange(of: switchingTest.isRunning) { _, running in
            if !running { sample = "" }
        }
        .onChange(of: page) { previous, next in
            fitWindow(previous.windowHeight, next.windowHeight)
            if directShortcuts.recording != nil { directShortcuts.cancelRecording() }
            if next != .switching, switchingTest.isRunning {
                switchingTest.cancel()
            }
        }
        .onDisappear {
            switchingTest.cancel()
            if directShortcuts.recording != nil { directShortcuts.cancelRecording() }
        }
    }

    private var navigation: some View {
        HStack(spacing: 8) {
            ForEach(Page.allCases) { item in
                Button { page = item } label: {
                    Label(item.rawValue, systemImage: item.icon)
                        .font(.callout.weight(page == item ? .semibold : .medium))
                        .foregroundStyle(page == item ? Color.primary : Color.secondary)
                        .padding(.horizontal, 13)
                        .frame(height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(GlobeRowStyle(selected: page == item))
                .accessibilityAddTraits(page == item ? .isSelected : [])
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private var fixSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            GlobeSectionTitle(title: "Floating language indicator", icon: "character.cursor.ibeam")
            Text("Turn off the indicator beside the cursor and check whether the first letters use the new layout.")
                .font(.callout)
                .foregroundStyle(.secondary)

            if let status {
                HStack(spacing: 10) {
                    if !status.isDisabled {
                        Button("Disable indicator") { changeFix(restore: false) }
                            .modifier(GlobeActionStyle(prominent: true))
                    }
                    if status.canRestore {
                        Button("Restore original indicator setting") { changeFix(restore: true) }
                    } else if status.isDisabled {
                        Button("Use system default") { changeFix(restore: true) }
                    }
                    if status.isDisabled {
                        Label(status.canRestore ? "Disabled by SwiftGlobe" : "Already disabled",
                              systemImage: "checkmark.circle.fill")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.green)
                    }
                }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            } else if let feedback {
                Label(feedback, systemImage: "checkmark.circle").foregroundStyle(.secondary)
            }
        }
        .globePanel()
    }

    private var testSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                GlobeSectionTitle(title: "Switching test", icon: "stopwatch")
                Spacer()
                if switchingTest.isRunning {
                    Button("Cancel") { switchingTest.cancel() }
                } else if !switchingTest.results.isEmpty {
                    Button("Clear results") { switchingTest.clear() }.buttonStyle(.borderless)
                }
            }
            Text("Compare your first five keystrokes before and after a change. Use the same keys and switch in the same direction both times.")
                .font(.callout).foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 10) {
                ForEach(SwitchingTest.Slot.allCases) { slot in
                    resultCard(for: slot)
                }
            }
            if let before = switchingTest.results[.baseline], let after = switchingTest.results[.after],
               before.from != after.from || before.to != after.to {
                Text("These samples use different layout directions. Repeat one in the same direction to compare.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if switchingTest.isRunning {
                TextField("Type here after switching", text: $sample)
                    .textFieldStyle(.plain)
                    .focused($testFocused)
                    .accessibilityLabel("Switching test typing field")
                    .padding(.horizontal, 12)
                    .frame(minHeight: 49)
                    .globeField(focused: testFocused)
                    .simultaneousGesture(TapGesture().onEnded { testFocused = true })
            }
            if switchingTest.prompt != "Choose a result to record." {
                Text(switchingTest.prompt).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .globePanel()
    }

    private func resultCard(for slot: SwitchingTest.Slot) -> some View {
        Button {
            start(slot)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(slot.rawValue).font(.callout.weight(.semibold))
                    Spacer()
                    Label("Record", systemImage: "record.circle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(GlobeDesign.accent)
                }
                if let result = switchingTest.results[slot] {
                    Text("\(result.from) → \(result.to)").font(.callout)
                    Text(resultSummary(result)).font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("No recording").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 70, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(GlobeRowStyle())
        .globeField()
        .accessibilityLabel("Record \(slot.rawValue.lowercased())")
        .accessibilityValue(switchingTest.results[slot].map(resultSummary) ?? "No recording")
        .disabled(switchingTest.isRunning)
    }

    private var shortcutsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Layout shortcuts")
                    .font(.system(size: 25, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let active = diagnostics.current {
                    Label(active.name, systemImage: "globe")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Active layout: \(active.name)")
                }
            }
            directShortcutSection
            GlobeDisclosureRow(
                title: "Command taps",
                detail: "Assign one layout to left ⌘ and another to right ⌘. Requires Input Monitoring.",
                isExpanded: $showCommandTaps
            ) { commandTapSection }
            GlobeDisclosureRow(
                title: "Enabled input sources",
                detail: "See which layouts are available and switch to one directly.",
                isExpanded: $showInputSources
            ) { inputSourcesSection }
        }
    }

    private var inputSourcesSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            if diagnostics.inputSources.isEmpty {
                Text("No input sources reported by macOS.").foregroundStyle(.secondary)
            }
            ForEach(diagnostics.inputSources) { source in
                if source.id == diagnostics.current?.id {
                    inputSourceRow(source, active: true)
                } else {
                    Button { selectSource(source) } label: { inputSourceRow(source, active: false) }
                        .buttonStyle(GlobeRowStyle())
                        .accessibilityLabel("Switch to \(source.name)")
                }
            }
            if let sourceError {
                Label(sourceError, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            Button("Manage input sources…") { openSettings(.inputSources) }
                .padding(.top, 4)
        }
    }

    private func inputSourceRow(_ source: InputSource, active: Bool) -> some View {
        HStack {
            Text(source.name).font(.callout.weight(.medium))
            Spacer()
            if active {
                Label("Active", systemImage: "checkmark.circle.fill")
                    .font(.callout).foregroundStyle(.green)
            } else {
                Label("Switch", systemImage: "arrow.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(GlobeDesign.accent)
            }
        }
        .padding(.horizontal, 11)
        .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("General").font(.system(size: 27, weight: .semibold)).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                settingToggle("Open at Login", isOn: Binding(
                    get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                    set: setOpenAtLogin
                ))
                Divider()
                settingToggle("Show in Menu Bar", isOn: $showMenuBarIcon)
                if loginStatus == .requiresApproval {
                    Button("Approve in Login Items…") {
                        SMAppService.openSystemSettingsLoginItems()
                    }
                }
                if let loginError {
                    Label(loginError, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
                Text("SwiftGlobe starts in the background at login. Closing the window keeps your shortcuts active until you quit.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .toggleStyle(.switch)
            .globePanel()
        }
    }

    private func settingToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .accessibilityLabel(title)
        }
    }

    private func setOpenAtLogin(_ enabled: Bool) {
        loginError = nil
        do {
            try LoginLaunch.setEnabled(enabled)
        } catch {
            loginError = error.localizedDescription
        }
        loginStatus = LoginLaunch.status
    }

    private var directShortcutSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Toggle("Direct layout shortcuts", isOn: Binding(
                get: { directShortcuts.enabled }, set: directShortcuts.setEnabled
            ))
            .font(.headline)
            .toggleStyle(.switch)
            Text("Assign a shortcut such as ⌘1 to a layout. Input Monitoring is unnecessary. A global shortcut can replace an app’s own action for the same keys.")
                .font(.callout).foregroundStyle(.secondary)
            if diagnostics.inputSources.isEmpty {
                Text("Add an input source in System Settings first.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(diagnostics.inputSources) { source in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(source.name).font(.callout)
                        Spacer()
                        if directShortcuts.recording == source.id {
                            Text("Press shortcut").font(.callout).foregroundStyle(.secondary)
                            Button("Cancel") { directShortcuts.cancelRecording() }
                        } else {
                            Button(directShortcuts.bindings[source.id]?.description ?? "Record…") {
                                directShortcuts.record(for: source.id)
                            }
                            .accessibilityLabel("Record shortcut for \(source.name)")
                            .help("Record shortcut for \(source.name)")
                            .disabled(!directShortcuts.enabled || directShortcuts.recording != nil)
                            if directShortcuts.bindings[source.id] != nil {
                                Button("Remove", systemImage: "xmark.circle") {
                                    directShortcuts.remove(for: source.id)
                                }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Remove shortcut for \(source.name)")
                                .disabled(directShortcuts.recording != nil)
                            }
                        }
                    }
                    if directShortcuts.enabled, let error = directShortcuts.errors[source.id] {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                }
            }
        }
        .globePanel()
    }

    private var commandTapSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Toggle("Switch layouts with a Command tap", isOn: Binding(
                get: { commandTaps.requested }, set: commandTaps.setEnabled
            ))
            .font(.headline)
            .toggleStyle(.switch)
            Text("Tap either Command key on its own. This uses macOS Input Monitoring. Chords such as ⌘C and ⌘V still work normally.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                commandSourcePicker("Left ⌘", selection: Binding(
                    get: { commandTaps.left }, set: { commandTaps.assign($0, to: .left) }
                ))
                commandSourcePicker("Right ⌘", selection: Binding(
                    get: { commandTaps.right }, set: { commandTaps.assign($0, to: .right) }
                ))
            }
            if let message = commandTaps.message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
            if commandTaps.requested && !commandTaps.isRunning &&
                (!commandTaps.left.isEmpty || !commandTaps.right.isEmpty) {
                HStack {
                    Button("Enable Input Monitoring…") { commandTaps.requestPermission() }
                    Button("Open Input Monitoring…") { openSettings(.inputMonitoring) }
                }
            }
        }
    }

    private func commandSourcePicker(_ title: String, selection: Binding<String>) -> some View {
        var options = [GlobeLayoutPicker.Option(id: "", name: "Unassigned")]
        options += diagnostics.inputSources.map { .init(id: $0.id, name: $0.name) }
        if !options.contains(where: { $0.id == selection.wrappedValue }) {
            options.append(.init(id: selection.wrappedValue, name: "Unavailable"))
        }
        return GlobeLayoutPicker(title: title, options: options, selection: selection)
    }

    private func shortcutRow(_ title: String, id: String) -> some View {
        let conflicts = diagnostics.shortcutConflicts(id: id)
        return VStack(alignment: .leading, spacing: 4) {
            GlobeChoice {
                HStack(spacing: 9) {
                    Text(title).font(.callout.weight(.medium))
                    Spacer()
                    Text(diagnostics.shortcutSummary(id: id))
                        .font(.system(.callout, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(GlobeDesign.accent)
                        .accessibilityHidden(true)
                }
            } choices: { close in
                ForEach(ShortcutPreset.allCases) { preset in
                    GlobeChoiceRow(
                        title: preset.rawValue,
                        selected: diagnostics.shortcutSummary(id: id) == preset.rawValue
                    ) {
                        close()
                        editKeyboard(.shortcuts) {
                            try KeyboardChange.assign(preset, to: id, diagnostics: KeyboardDiagnostics())
                        }
                    }
                }
            }
            .accessibilityLabel("Change \(title.lowercased())")
            .accessibilityValue(diagnostics.shortcutSummary(id: id))
            if !conflicts.isEmpty {
                Label("Also assigned to \(conflicts.joined(separator: ", "))", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private var systemShortcutSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            GlobeSectionTitle(title: "Input source shortcuts", icon: "command")
            shortcutRow("Previous input source", id: "60")
            Divider()
            shortcutRow("Next input source", id: "61")
            if diagnostics.conflictingSwitchShortcuts {
                Label("Matching system shortcuts can compete for the same keys.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            Text("If Previous feels slow, try Next. SwiftGlobe swaps the shortcuts if both are enabled.")
                .font(.callout)
                .foregroundStyle(.secondary)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { systemShortcutActions }
                VStack(alignment: .leading, spacing: 6) { systemShortcutActions }
            }
        }
        .globePanel()
    }

    @ViewBuilder private var systemShortcutActions: some View {
        Button("Move shortcut to Next") {
            editKeyboard(.shortcuts) { try KeyboardChange.preferNextShortcut(diagnostics: KeyboardDiagnostics()) }
        }
        .disabled(diagnostics.shortcuts["60"] == nil)
        if restorable.contains(.shortcuts) {
            Button("Undo shortcut changes") { restore(.shortcuts) }
        }
        Button("All system shortcuts…") { openSettings(.shortcuts) }
            .buttonStyle(.link)
    }

    private var switchingOptions: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Reduce switching lag")
                    .font(.system(size: 25, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Restore all changes…") { confirmsRestoreAll = true }
                    .disabled(restorable.isEmpty && status?.canRestore != true && !commandTaps.requested &&
                              !(directShortcuts.enabled && !directShortcuts.bindings.isEmpty))
            }
            Text("If the first letters land in the previous layout, change one setting and try the test below.")
                .font(.callout).foregroundStyle(.secondary)
            fixSection
            GlobeDisclosureRow(
                title: "Try a different system shortcut",
                detail: "Try Next Input Source if Previous feels slow. This uses the macOS shortcuts.",
                isExpanded: $showAdvanced
            ) {
                systemShortcutSection
            }
            GlobeDisclosureRow(
                title: "Other switching settings",
                detail: "Adjust Caps Lock, Fn/Globe, Quick Note, and per-document layouts.",
                isExpanded: $showOtherOptions
            ) {
                otherSystemOptions
            }
            GlobeDisclosureRow(
                title: "Changes haven’t taken effect",
                detail: "Find out when to reopen apps, sign out, or restart.",
                isExpanded: $showHelp
            ) { troubleshootSection }
        }
    }

    private var otherSystemOptions: some View {
        VStack(alignment: .leading, spacing: 14) {
            tip("Caps Lock and Fn/Globe", icon: "globe",
                detail: "Switch between Latin and non-Latin layouts with Caps Lock, or choose an action for Fn/Globe.") {
                if let caps = preferences[.capsLock] {
                    preferenceButton(caps == 0 ? "Enable Caps Lock switching" : "Disable Caps Lock switching",
                                     setting: .capsLock, value: caps == 0 ? 1 : 0)
                } else {
                    Menu("Caps Lock switching") {
                        preferenceButton("Enable", setting: .capsLock, value: 1)
                        preferenceButton("Disable", setting: .capsLock, value: 0)
                    }
                    .fixedSize()
                }
                Menu(globeAction) {
                    preferenceButton("Do Nothing", setting: .globe, value: 0)
                    preferenceButton("Change Input Source", setting: .globe, value: 1)
                    preferenceButton("Show Emoji & Symbols", setting: .globe, value: 2)
                    preferenceButton("Start Dictation", setting: .globe, value: 3)
                }
                .fixedSize()
                if restorable.contains(.capsLock) {
                    Button("Undo Caps Lock") { restore(.capsLock) }
                }
                if restorable.contains(.globe) {
                    Button("Undo Fn/Globe") { restore(.globe) }
                }
            }

            Divider()

            tip("Quick Note shortcut", icon: "note.text",
                detail: "If Fn switching feels slow, turn off the Quick Note keyboard shortcut and compare again.") {
                if preferences[.quickNote] == 0 {
                    preferenceButton("Enable Quick Note shortcut", setting: .quickNote, value: 1)
                } else {
                    preferenceButton("Disable Quick Note shortcut", setting: .quickNote, value: 0)
                }
                if restorable.contains(.quickNote) {
                    Button("Undo") { restore(.quickNote) }.accessibilityLabel("Undo Quick Note change")
                }
            }

            Divider()

            tip("Per-document layout", icon: "doc.on.doc",
                detail: "Use the same current input source in every document by turning off per-document switching.") {
                if preferences[.documents] == 1 {
                    preferenceButton("Disable per-document switching", setting: .documents, value: 0)
                } else {
                    preferenceButton("Enable per-document switching", setting: .documents, value: 1)
                }
                if restorable.contains(.documents) {
                    Button("Undo") { restore(.documents) }.accessibilityLabel("Undo per-document switching change")
                }
            }
        }
        .globePanel()
    }

    private var troubleshootSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Reopen affected apps or sign out and back in if macOS still uses a previous setting. Fn/Globe changes may require a restart.")
                .font(.callout).foregroundStyle(.secondary)
            Button("Open Keyboard Settings…") { openSettings(.keyboard) }
        }
    }

    private var globeAction: String {
        switch preferences[.globe] {
        case 0: return "Fn/Globe: Do Nothing"
        case 1: return "Fn/Globe: Change Input Source"
        case 2: return "Fn/Globe: Emoji & Symbols"
        case 3: return "Fn/Globe: Dictation"
        default: return "Fn/Globe action"
        }
    }

    private func tip<Actions: View>(_ title: String, icon: String, detail: String,
                                    @ViewBuilder actions: () -> Actions) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 7) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8, content: actions)
                    VStack(alignment: .leading, spacing: 6, content: actions)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func preferenceButton(_ title: String, setting: KeyboardChange, value: Int) -> some View {
        Button(title) { editKeyboard(setting) { try setting.set(value) } }
            .disabled(preferences[setting] == value)
    }

    private func restore(_ setting: KeyboardChange) {
        editKeyboard(setting, restoring: true) { try setting.preference.restore() }
    }

    private func editKeyboard(_ setting: KeyboardChange, restoring: Bool = false, _ update: () throws -> Void) {
        changeFeedback = nil
        settingsError = nil
        conflictingSetting = nil
        do {
            try update()
            refresh()
            changeFeedback = (restoring ? "Original setting restored. " : "Saved. ") +
                "If macOS still uses the previous setting, sign out and back in. Fn/Globe may require a restart."
        } catch FixError.changedOutsideApp {
            refresh()
            conflictingSetting = setting
            settingsError = FixError.changedOutsideApp.localizedDescription
        } catch {
            refresh()
            settingsError = error.localizedDescription
        }
    }

    private func acceptExternalChanges(for setting: KeyboardChange) {
        do {
            let accepted = try setting.preference.acceptExternalChanges()
            refresh()
            conflictingSetting = nil
            settingsError = nil
            changeFeedback = accepted
                ? "Current system settings kept. You can make changes again."
                : "The conflict has cleared. Try your change again."
        } catch {
            settingsError = error.localizedDescription
        }
    }

    private func openSettings(_ destination: KeyboardSettings) {
        conflictingSetting = nil
        settingsError = destination.open() ? nil : "System Settings could not be opened. Open Keyboard in System Settings."
    }

    private func selectSource(_ source: InputSource) {
        sourceError = InputSource.select(id: source.id) ? nil : "macOS could not switch to \(source.name)."
        diagnostics = KeyboardDiagnostics()
    }

    private func resultSummary(_ result: SwitchingTest.Result) -> String {
        guard result.comparableLetters > 0 else { return "No comparable letters" }
        return "\(result.oldLayoutLetters) of \(result.comparableLetters) comparable letters used the previous layout."
    }

    private func start(_ slot: SwitchingTest.Slot) {
        sample = ""
        switchingTest.start(slot: slot, diagnostics: diagnostics)
        if switchingTest.isRunning {
            DispatchQueue.main.async { testFocused = true }
        }
    }

    private func refresh() {
        diagnostics = KeyboardDiagnostics()
        directShortcuts.refresh()
        preferences = Dictionary(uniqueKeysWithValues: KeyboardChange.allCases.compactMap { setting in
            (try? setting.value()).map { (setting, $0) }
        })
        restorable = Set(KeyboardChange.allCases.filter { $0.preference.canRestore })
        do {
            status = try indicatorFix().status()
            error = nil
        } catch {
            status = nil
            self.error = error.localizedDescription
        }
    }

    private func restoreAllChanges() {
        var failures: [String] = []
        settingsError = nil
        changeFeedback = nil
        conflictingSetting = nil
        feedback = nil

        do { try indicatorFix().restore() }
        catch { failures.append("Floating language indicator — \(error.localizedDescription)") }
        for setting in KeyboardChange.allCases where restorable.contains(setting) {
            do { try setting.preference.restore() }
            catch { failures.append("\(setting.title) — \(error.localizedDescription)") }
        }
        if commandTaps.requested { commandTaps.setEnabled(false) }
        if directShortcuts.enabled && !directShortcuts.bindings.isEmpty { directShortcuts.setEnabled(false) }
        refresh()

        if failures.isEmpty {
            changeFeedback = "Changes restored. Reopen affected apps or sign out and back in. Fn/Globe may require a restart."
        } else {
            settingsError = (["Some settings could not be restored. You can retry them individually."] + failures)
                .joined(separator: "\n")
        }
    }

    private func changeFix(restore: Bool) {
        feedback = nil
        do {
            let fix = try indicatorFix()
            if restore {
                let hadBackup = try fix.status().canRestore
                _ = try fix.useSystemDefault()
                let message = hadBackup ? "Original indicator setting restored." : "macOS now controls the indicator."
                feedback = "\(message) Reopen affected apps or sign out and back in."
            } else {
                _ = try fix.apply()
                feedback = "Indicator disabled. Reopen affected apps or sign out and back in."
            }
            refresh()
        } catch {
            refresh()
            self.error = error.localizedDescription
        }
    }
}
