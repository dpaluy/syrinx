import AppKit

/// The "Press 🌐 key to" setting in System Settings > Keyboard.
public enum FnKeySetting {
    public static var doesNothing: Bool {
        let domain = "com.apple.HIToolbox" as CFString
        CFPreferencesAppSynchronize(domain)
        let value = CFPreferencesCopyAppValue("AppleFnUsageType" as CFString, domain)
        return (value as? NSNumber)?.intValue == 0
    }

    @MainActor
    public static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
