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
        guard AXIsProcessTrusted(), let launched = application.launchDate else {
            Diagnostics.shared.record(.target, .accessibilityDenied); return nil
        }
        pid = application.processIdentifier
        self.launched = launched
        app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        guard let window = Self.element(app, kAXFocusedWindowAttribute),
              let input = Self.element(app, kAXFocusedUIElementAttribute),
              let role = Self.attribute(input, kAXRoleAttribute) as? String,
              [kAXTextAreaRole, kAXTextFieldRole].contains(role),
              Self.attribute(input, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole,
              let inputWindow = Self.element(input, kAXWindowAttribute), CFEqual(window, inputWindow),
              let value = Self.attribute(input, kAXValueAttribute) as? String,
              let selection = Self.selection(input) else {
            Diagnostics.shared.record(.target, .targetChangedOrUnsupported); return nil
        }
        self.window = window
        self.input = input
        initialValue = value
        initialSelection = selection
        var observer: AXObserver?
        guard AXObserverCreate(pid, { _, _, _, pointer in
            guard let pointer else { return }
            Unmanaged<TranscriptInputLease>.fromOpaque(pointer).takeUnretainedValue().invalidated = true
        }, &observer) == .success, let observer else { return nil }
        self.observer = observer
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        var observations: [(AXUIElement, String)] = [
            (app, kAXFocusedWindowChangedNotification), (app, kAXFocusedUIElementChangedNotification),
            (input, kAXValueChangedNotification), (input, kAXSelectedTextChangedNotification),
            (window, kAXUIElementDestroyedNotification), (window, kAXTitleChangedNotification)
        ]
        // Web navigation/channel changes may reuse the same input node. Require
        // browser layout/load observation; unsupported AX means explicit Copy.
        var ancestor = input
        for _ in 0..<20 {
            guard let parent = Self.element(ancestor, kAXParentAttribute) else { break }
            if Self.attribute(parent, kAXRoleAttribute) as? String == "AXWebArea" {
                observations.append((parent, "AXLayoutComplete"))
                observations.append((parent, "AXLoadComplete"))
                break
            }
            ancestor = parent
        }
        for (element, name) in observations {
            guard AXObserverAddNotification(observer, element, name as CFString, pointer) == .success else {
                Diagnostics.shared.record(.target, .targetChangedOrUnsupported)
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
              application.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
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
