import AppKit
import SwiftUI

enum GlobeDesign {
    static let accent = Color(nsColor: .controlAccentColor)
    static let canvas = adaptive(dark: 0x222222, light: 0xF6F6F6)
    static let surface = adaptive(dark: 0x2B2B2B, light: 0xFFFFFF)
    static let field = adaptive(dark: 0x242424, light: 0xFAFAFA)
    static let border = adaptive(dark: 0x484848, light: 0xDADADA)

    private static func adaptive(dark: UInt32, light: UInt32) -> Color {
        let color = NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let value = isDark ? dark : light
            let red = CGFloat((value >> 16) & 255) / 255.0
            let green = CGFloat((value >> 8) & 255) / 255.0
            let blue = CGFloat(value & 255) / 255.0
            return NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
        }
        return Color(nsColor: color)
    }
}

extension View {
    func globePanel(padding: CGFloat = 18) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GlobeDesign.surface, in: RoundedRectangle(cornerRadius: 10))
    }

    func globeField(focused: Bool = false) -> some View {
        self.background(GlobeDesign.field, in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(focused ? GlobeDesign.accent : GlobeDesign.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
    }
}

struct GlobeSectionTitle: View {
    let title: String
    let icon: String

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
        }
    }
}

struct GlobeDisclosureRow<Content: View>: View {
    let title: String
    let detail: String
    @Binding var isExpanded: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                isExpanded.toggle()
            } label: {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.callout.weight(.semibold))
                        Text(detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(GlobeRowStyle(rounded: 10))
            .accessibilityLabel(title)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint(detail)
            if isExpanded {
                Divider().padding(.horizontal, 16)
                content().padding(12)
            }
        }
        .globePanel(padding: 0)
    }
}

struct GlobeRowStyle: ButtonStyle {
    var selected = false
    var rounded: CGFloat = 6

    func makeBody(configuration: Configuration) -> some View {
        Row(label: configuration.label, selected: selected, pressed: configuration.isPressed, rounded: rounded)
    }

    private struct Row<Label: View>: View {
        let label: Label
        let selected: Bool
        let pressed: Bool
        let rounded: CGFloat
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            label
                .background(
                    Color.primary.opacity(selected ? 0.10 : pressed ? 0.14 : hovering && isEnabled ? 0.06 : 0),
                    in: RoundedRectangle(cornerRadius: rounded)
                )
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

struct GlobeActionStyle: ViewModifier {
    var prominent = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if prominent {
            content.buttonStyle(.borderedProminent).controlSize(.regular)
        } else {
            content.buttonStyle(.bordered).controlSize(.regular)
        }
    }
}

struct GlobeLayoutPicker: View {
    struct Option: Identifiable {
        let id: String
        let name: String
    }

    let title: String
    let options: [Option]
    @Binding var selection: String

    private var selectedName: String { options.first(where: { $0.id == selection })?.name ?? "Choose layout" }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            GlobeChoice {
                HStack(spacing: 8) {
                    Text(selectedName).lineLimit(1)
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            } choices: { close in
                ForEach(options) { option in
                    GlobeChoiceRow(title: option.name, selected: option.id == selection) {
                        selection = option.id
                        close()
                    }
                }
            }
            .accessibilityLabel(title)
            .accessibilityValue(selectedName)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct GlobeChoice<Label: View, Choices: View>: View {
    @ViewBuilder let label: () -> Label
    @ViewBuilder let choices: (@escaping () -> Void) -> Choices

    @State private var isOpen = false

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            label()
                .padding(.horizontal, 11)
                .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(GlobeRowStyle(selected: isOpen))
        .globeField(focused: isOpen)
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            ScrollView {
                VStack(spacing: 2) {
                    choices { isOpen = false }
                }
                .padding(6)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(minWidth: 160, maxHeight: 280)
            .fixedSize(horizontal: true, vertical: true)
        }
    }
}

struct GlobeChoiceRow: View {
    let title: String
    var selected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).lineLimit(1)
                Spacer(minLength: 12)
                Image(systemName: "checkmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(GlobeDesign.accent)
                    .opacity(selected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 31, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(GlobeRowStyle(selected: selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
