import Foundation

public enum SyrinxAppInfo {
    public static let productName = "Syrinx"
    public static let executableName = "syrinx"
    public static let bundleIdentifier = "com.dpaluy.syrinx"
    public static let minimumMacOSVersion = "14.0"
    public static let iconFileName = "AppIcon.icns"
    public static let hotkeyName = "Fn or Globe"
    public static let hotkeySetting = "Do Nothing"

    public static let microphoneUsageDescription =
        "Syrinx records only while you hold your shortcut. Your voice stays on this Mac."
    public static let accessibilityUsageDescription =
        "Syrinx uses Accessibility to detect your shortcut and type your words."
}

public enum SyrinxPermissionPane: Equatable, Sendable {
    case microphone
    case accessibility
}

public enum SyrinxPermissionStatus: Equatable, Sendable {
    case unknown
    case notDetermined
    case denied
    case restricted
    case granted

    public var displayText: String {
        switch self {
        case .unknown:
            return "Checking…"
        case .notDetermined, .denied:
            return "Off"
        case .restricted:
            return "Blocked"
        case .granted:
            return "Allowed"
        }
    }
}

public struct SyrinxPermissionState: Equatable, Sendable {
    public let microphone: SyrinxPermissionStatus
    public let accessibility: SyrinxPermissionStatus

    public init(
        microphone: SyrinxPermissionStatus,
        accessibility: SyrinxPermissionStatus
    ) {
        self.microphone = microphone
        self.accessibility = accessibility
    }

    public static let unknown = SyrinxPermissionState(
        microphone: .unknown,
        accessibility: .unknown
    )
    public static let granted = SyrinxPermissionState(
        microphone: .granted,
        accessibility: .granted
    )

    public var allGranted: Bool {
        microphone == .granted && accessibility == .granted
    }

    public var recordingUnavailableReason: String? {
        let microphoneMissing = microphone != .granted
        let accessibilityMissing = accessibility != .granted
        switch (microphoneMissing, accessibilityMissing) {
        case (false, false):
            return nil
        case (true, false):
            return "Microphone access is off"
        case (false, true):
            return "Accessibility access is off"
        case (true, true):
            return "Microphone and Accessibility are off"
        }
    }

    public func status(for pane: SyrinxPermissionPane) -> SyrinxPermissionStatus {
        switch pane {
        case .microphone:
            return microphone
        case .accessibility:
            return accessibility
        }
    }

    public func recoveryTitle(for pane: SyrinxPermissionPane) -> String? {
        let status = status(for: pane)
        guard status != .granted, status != .unknown else { return nil }
        if pane == .microphone, status == .notDetermined {
            return "Allow…"
        }
        return "Open System Settings…"
    }
}

public enum SyrinxPermissionFlowAction: Equatable {
    case requestAccessibility
    case requestMicrophone
    case showSettings(SyrinxPermissionPane)
    case openSettings(SyrinxPermissionPane)
    case recheck
    case start
    case cancel
}

public enum SyrinxPermissionFlowUserAction: Equatable {
    case openSettings
    case checkAgain
    case cancel
}

public enum SyrinxPermissionFlow {
    public static func next(
        microphoneGranted: Bool,
        accessibilityGranted: Bool,
        accessibilityRequested: Bool,
        microphoneRequested: Bool,
        userAction: SyrinxPermissionFlowUserAction? = nil
    ) -> SyrinxPermissionFlowAction {
        if let userAction {
            switch userAction {
            case .openSettings:
                return .openSettings(missingPane(
                    microphoneGranted: microphoneGranted,
                    accessibilityGranted: accessibilityGranted
                ))
            case .checkAgain:
                return .recheck
            case .cancel:
                return .cancel
            }
        }

        if microphoneGranted && accessibilityGranted {
            return .start
        }
        if !accessibilityGranted && !accessibilityRequested {
            return .requestAccessibility
        }
        if !microphoneGranted && !microphoneRequested {
            return .requestMicrophone
        }
        return .showSettings(missingPane(
            microphoneGranted: microphoneGranted,
            accessibilityGranted: accessibilityGranted
        ))
    }

    private static func missingPane(
        microphoneGranted: Bool,
        accessibilityGranted: Bool
    ) -> SyrinxPermissionPane {
        accessibilityGranted ? .microphone : .accessibility
    }
}

public enum SyrinxPermissionGrantWaiter {
    public static func waitUntilGranted(
        isGranted: () -> Bool,
        waitForNextCheck: () async -> Bool
    ) async -> Bool {
        while !isGranted() {
            guard await waitForNextCheck() else {
                return false
            }
        }
        return true
    }
}
