import AppKit
import ApplicationServices
import DiscordVoiceHotkeyCore

/// A short-lived, fail-closed focused-input lease. Notifications revoke authority
/// even if the user switches away and back. No fallback to an app PID or title.
final class TranscriptInputLease {
    let pid: pid_t
    private let launched: Date
    private let app: AXUIElement
    private let window: AXUIElement
    private let input: AXUIElement
    private let initialValue: String
    private let initialSelection: CFRange
    private var observer: AXObserver?
    private var workspaceObserver: NSObjectProtocol?
    private(set) var invalidated = false

    private init?(application: NSRunningApplication) {
        guard AXIsProcessTrusted() else {
            Diagnostics.shared.record(.target, .accessibilityDenied); return nil
        }
        guard let launched = application.launchDate else {
            Diagnostics.shared.record(.target, .targetApplicationUnavailable); return nil
        }
        pid = application.processIdentifier
        self.launched = launched
        app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        guard let window = Self.element(app, kAXFocusedWindowAttribute) else {
            Diagnostics.shared.record(.target, .targetWindowUnavailable); return nil
        }
        guard let input = Self.element(app, kAXFocusedUIElementAttribute) else {
            Diagnostics.shared.record(.target, .targetInputUnavailable); return nil
        }
        guard let role = Self.attribute(input, kAXRoleAttribute) as? String,
              [kAXTextAreaRole, kAXTextFieldRole].contains(role) else {
            Diagnostics.shared.record(.target, .targetRoleUnsupported); return nil
        }
        guard Self.attribute(input, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole else {
            Diagnostics.shared.record(.target, .targetSecureInput); return nil
        }
        guard let inputWindow = Self.element(input, kAXWindowAttribute), CFEqual(window, inputWindow) else {
            Diagnostics.shared.record(.target, .targetWindowMismatch); return nil
        }
        guard let value = Self.attribute(input, kAXValueAttribute) as? String else {
            Diagnostics.shared.record(.target, .targetValueUnavailable); return nil
        }
        guard let selection = Self.selection(input) else {
            Diagnostics.shared.record(.target, .targetSelectionUnavailable); return nil
        }
        self.window = window
        self.input = input
        initialValue = value
        initialSelection = selection
        var observer: AXObserver?
        let observerResult = AXObserverCreate(pid, { _, _, _, pointer in
            guard let pointer else { return }
            Unmanaged<TranscriptInputLease>.fromOpaque(pointer).takeUnretainedValue().invalidated = true
        }, &observer)
        guard observerResult == .success, let observer else {
            Diagnostics.shared.record(.target, .targetObserverUnavailable, code: Int(observerResult.rawValue))
            return nil
        }
        self.observer = observer
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        var observations: [(AXUIElement, String, DiagnosticOutcome)] = [
            (app, kAXFocusedWindowChangedNotification, .targetFocusObservationUnsupported),
            (app, kAXFocusedUIElementChangedNotification, .targetFocusObservationUnsupported),
            (input, kAXValueChangedNotification, .targetValueObservationUnsupported),
            (input, kAXSelectedTextChangedNotification, .targetSelectionObservationUnsupported),
            (window, kAXUIElementDestroyedNotification, .targetWindowObservationUnsupported),
            (window, kAXTitleChangedNotification, .targetWindowObservationUnsupported)
        ]
        // Web navigation/channel changes may reuse the same input node. Require
        // browser layout/load observation; unsupported AX means explicit Copy.
        var ancestor = input
        for _ in 0..<20 {
            guard let parent = Self.element(ancestor, kAXParentAttribute) else { break }
            if Self.attribute(parent, kAXRoleAttribute) as? String == "AXWebArea" {
                observations.append((parent, "AXLayoutComplete", .targetWebObservationUnsupported))
                observations.append((parent, "AXLoadComplete", .targetWebObservationUnsupported))
                break
            }
            ancestor = parent
        }
        for (element, name, rejection) in observations {
            let result = AXObserverAddNotification(observer, element, name as CFString, pointer)
            guard result == .success else {
                Diagnostics.shared.record(.target, rejection, code: Int(result.rawValue))
                invalidated = true
                return nil
            }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.invalidated = true }
    }

    static func capture() -> TranscriptInputLease? {
        guard let application = NSWorkspace.shared.frontmostApplication,
              application.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            Diagnostics.shared.record(.target, .targetApplicationUnavailable)
            Diagnostics.shared.record(.target, .noTargetLease)
            return nil
        }
        let lease = TranscriptInputLease(application: application)
        Diagnostics.shared.record(.target, lease == nil ? .noTargetLease : .accepted)
        return lease
    }

    func validate() -> Bool {
        guard !invalidated, AXIsProcessTrusted(),
              let active = NSWorkspace.shared.frontmostApplication,
              active.processIdentifier == pid, active.launchDate == launched,
              let currentWindow = Self.element(app, kAXFocusedWindowAttribute), CFEqual(currentWindow, window),
              let currentInput = Self.element(app, kAXFocusedUIElementAttribute), CFEqual(currentInput, input),
              Self.attribute(input, kAXValueAttribute) as? String == initialValue,
              let selection = Self.selection(input), selection.location == initialSelection.location,
              selection.length == initialSelection.length else { return false }
        return true
    }

    deinit {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        if let workspaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver) }
    }

    private static func attribute(_ owner: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(owner, name as CFString, &value) == .success ? value : nil
    }
    private static func element(_ owner: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(owner, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }
    private static func selection(_ input: AXUIElement) -> CFRange? {
        guard let value = attribute(input, kAXSelectedTextRangeAttribute), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        return AXValueGetValue(unsafeDowncast(value, to: AXValue.self), .cfRange, &range) ? range : nil
    }
}
