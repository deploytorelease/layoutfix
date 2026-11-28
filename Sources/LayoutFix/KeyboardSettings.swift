import AppKit

enum KeyboardSettings {
    case keyboard, shortcuts, inputSources, textReplacements, inputMonitoring

    func open() -> Bool {
        let suffix: String
        switch self {
        case .keyboard: suffix = ""
        case .shortcuts: suffix = "?Shortcuts"
        case .inputSources: suffix = "?InputSources"
        case .textReplacements: suffix = "?TextReplacements"
        case .inputMonitoring:
            let privacy = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"
            return openFirst([privacy + "?Privacy_ListenEvent",
                              "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent",
                              privacy])

        }

        let keyboard = "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"
        return openFirst([keyboard + suffix, keyboard, "x-apple.systempreferences:com.apple.preference.keyboard"])
    }

    private func openFirst(_ destinations: [String]) -> Bool {
        for destination in destinations {
            if let url = URL(string: destination), NSWorkspace.shared.open(url) { return true }
        }
        return false
    }
}
