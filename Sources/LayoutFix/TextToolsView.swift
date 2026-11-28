import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct TextToolsView: View {
    let sources: [InputSource]

    struct Draft {
        var fromID = ""
        var toID = ""
        var input = ""
        var editingShortcut: String?
        var shortcut = ""
        var phrase = ""
    }

    @Binding var draft: Draft
    @State private var notice: String?
    @FocusState private var focus: Field?
    @State private var originalFocused = false
    @State private var originalFocusRequest = 0

    private enum Field: Hashable {
        case shortcut, phrase
    }
    @AppStorage("TextReplacementDrafts") private var saved = Data()

    private struct Replacement: Codable, Identifiable {
        let shortcut: String
        let phrase: String
        var id: String { shortcut }
    }

    private var layouts: [InputSource] { sources.filter(\.hasKeyLayout) }
    private var replacements: [Replacement] {
        (try? JSONDecoder().decode([Replacement].self, from: saved)) ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Text tools")
                .font(.system(size: 27, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            layoutConverter
            replacementsEditor
            if let notice {
                Label(notice, systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear(perform: selectPair)
        .onChange(of: layouts.map(\.id)) { _, _ in selectPair() }
    }

    private var layoutConverter: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Layout converter")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if layouts.count >= 2 {
                    Button("Swap layouts", systemImage: "arrow.left.arrow.right") {
                        let previousSource = draft.fromID
                        draft.fromID = draft.toID
                        draft.toID = previousSource
                    }
                    .modifier(GlobeActionStyle())
                }
            }

            if layouts.count < 2 {
                Text("Enable two keyboard layouts with direct key mappings to convert text.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                HStack(alignment: .top, spacing: 16) {
                    converterPane("Original text", selection: $draft.fromID) {
                        originalEditor.globeField(focused: originalFocused)
                    } action: {
                        Button("Paste", action: pasteOriginal)
                            .modifier(GlobeActionStyle())
                    }
                    converterPane("Corrected text", selection: $draft.toID) {
                        correctedEditor.globeField()
                    } action: {
                        Button("Copy corrected text") {
                            if let fixedText { copy(fixedText) }
                        }
                        .disabled(fixedText == nil || draft.input.isEmpty)
                        .modifier(GlobeActionStyle())
                    }
                }
            }
        }
        .globePanel()
    }

    private func converterPane<Editor: View, Action: View>(
        _ title: String, selection: Binding<String>,
        @ViewBuilder editor: () -> Editor, @ViewBuilder action: () -> Action
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            GlobeLayoutPicker(
                title: title,
                options: layouts.map { .init(id: $0.id, name: $0.name) },
                selection: selection
            )
            editor()
                .frame(height: 144)
            action()
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }

    private var originalEditor: some View {
        ZStack(alignment: .topLeading) {
            if draft.input.isEmpty && !originalFocused {
                Text("Type or paste text here")
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 13)
                    .padding(.top, 10)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            OriginalTextEditor(text: $draft.input, focusRequest: originalFocusRequest) {
                originalFocused = $0
            }
        }
    }

    private var correctedEditor: some View {
        ScrollView {
            Group {
                if let fixedText, !draft.input.isEmpty {
                    Text(fixedText)
                        .textSelection(.enabled)
                } else if draft.fromID == draft.toID {
                    Text("Choose a different layout").foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func pasteOriginal() {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            notice = "The Clipboard has no text to paste."
            return
        }
        draft.input = text
        notice = nil
        originalFocusRequest += 1
    }

    private func selectPair() {
        guard !layouts.isEmpty else {
            draft.fromID = ""
            draft.toID = ""
            return
        }
        if !layouts.contains(where: { $0.id == draft.fromID }) { draft.fromID = layouts[0].id }
        if !layouts.contains(where: { $0.id == draft.toID }) {
            draft.toID = layouts.first(where: { $0.id != draft.fromID })?.id ?? draft.fromID
        }
    }

    private var fixedText: String? {
        guard draft.fromID != draft.toID, let from = layouts.first(where: { $0.id == draft.fromID }),
              let to = layouts.first(where: { $0.id == draft.toID }) else { return nil }
        return from.convert(draft.input, to: to)
    }

    private let replacementControlHeight: CGFloat = 42

    private var canSaveReplacement: Bool {
        let shortcut = draft.shortcut.trimmingCharacters(in: .whitespacesAndNewlines)
        return !shortcut.isEmpty && !shortcut.contains(where: \.isWhitespace)
            && !draft.phrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var replacementsEditor: some View {
        VStack(alignment: .leading, spacing: 13) {
            GlobeSectionTitle(title: "Text replacements", icon: "text.badge.plus")
            HStack(alignment: .bottom, spacing: 10) {
                replacementField("Shortcut", placeholder: "e.g. ;addr", text: $draft.shortcut, field: .shortcut)
                    .frame(width: 118)
                replacementField("Replacement phrase", placeholder: "Enter the expanded text", text: $draft.phrase, field: .phrase)
                Button(action: saveReplacement) {
                    Text("Save")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(canSaveReplacement ? Color.primary : Color.secondary)
                        .frame(width: 66, height: replacementControlHeight)
                        .background(
                            canSaveReplacement ? GlobeDesign.accent.opacity(0.16) : GlobeDesign.field,
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(canSaveReplacement ? GlobeDesign.accent : GlobeDesign.border)
                                .allowsHitTesting(false)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(GlobeRowStyle())
                .disabled(!canSaveReplacement)
            }
            if draft.editingShortcut != nil {
                Button("Cancel edit") { clearReplacementDraft() }.buttonStyle(.borderless)
            }
            ForEach(replacements) { item in
                replacementRow(item)
            }
            HStack(spacing: 10) {
                Button("Export for macOS…", systemImage: "square.and.arrow.up") { exportReplacements() }
                    .disabled(replacements.isEmpty)
                    .modifier(GlobeActionStyle())
                Button("Open Text Replacements…") {
                    if !KeyboardSettings.textReplacements.open() {
                        notice = "Open Keyboard → Text Replacements in System Settings."
                    }
                }
                .modifier(GlobeActionStyle())
            }
            if !replacements.isEmpty {
                Text("Drag the exported .plist into macOS Text Replacements to use the shortcuts in compatible apps.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .globePanel()
    }

    private func replacementField(_ title: String, placeholder: String, text: Binding<String>, field: Field) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .accessibilityLabel(title)
                .textFieldStyle(.plain)
                .focused($focus, equals: field)
                .padding(.horizontal, 10)
                .frame(height: replacementControlHeight)
                .globeField(focused: focus == field)
                .simultaneousGesture(TapGesture().onEnded { focus = field })
        }
    }

    private func replacementRow(_ item: Replacement) -> some View {
        HStack(spacing: 4) {
            Button {
                draft.editingShortcut = item.shortcut
                draft.shortcut = item.shortcut
                draft.phrase = item.phrase
                focus = .phrase
            } label: {
                HStack(spacing: 10) {
                    Text(item.shortcut).font(.system(.callout, design: .monospaced).weight(.semibold))
                    Text(item.phrase).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 9)
                .frame(minHeight: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(GlobeRowStyle())
            .accessibilityLabel("Edit replacement \(item.shortcut)")
            Button { copy(item.phrase) } label: { Image(systemName: "document.on.document") }
                .modifier(GlobeActionStyle())
                .accessibilityLabel("Copy phrase for \(item.shortcut)")
            Button(role: .destructive) {
                store(replacements.filter { $0.id != item.id })
                if draft.editingShortcut == item.id { clearReplacementDraft() }
            } label: {
                Image(systemName: "trash")
            }
            .modifier(GlobeActionStyle())
            .accessibilityLabel("Delete replacement \(item.shortcut)")
        }
    }

    private func saveReplacement() {
        let key = draft.shortcut.trimmingCharacters(in: .whitespacesAndNewlines)
        if key != draft.editingShortcut, replacements.contains(where: { $0.shortcut == key }) {
            notice = "That shortcut already exists. Select its row to edit it."
            return
        }
        let item = Replacement(shortcut: key, phrase: draft.phrase)
        store((replacements.filter { $0.shortcut != draft.editingShortcut } + [item]).sorted { $0.shortcut < $1.shortcut })
        clearReplacementDraft()
        notice = nil
    }

    private func clearReplacementDraft() {
        draft.editingShortcut = nil
        draft.shortcut = ""
        draft.phrase = ""
    }

    private func store(_ items: [Replacement]) {
        do {
            saved = try JSONEncoder().encode(items)
        } catch {
            notice = error.localizedDescription
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(text, forType: .string) { notice = "Copied to Clipboard." }
    }

    private func exportReplacements() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.propertyList]
        panel.nameFieldStringValue = "SwiftGlobe Text Replacements.plist"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .xml
            try encoder.encode(replacements).write(to: url, options: .atomic)
            notice = "Exported. Drag the file into macOS Text Replacements to install it."
        } catch {
            notice = error.localizedDescription
        }
    }
}
