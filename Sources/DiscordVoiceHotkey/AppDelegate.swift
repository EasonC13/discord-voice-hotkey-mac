import AppKit
import DiscordVoiceHotkeyCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let runtime = MacRecordingRuntime()
    private lazy var machine = RecordingSessionMachine(runtime: runtime)
    private var statusItem: NSStatusItem!
    private var startStopItem: NSMenuItem!
    private var shortcutItem: NSMenuItem!
    private var automaticSendItem: NSMenuItem!
    private var microphoneItem: NSMenuItem!
    private var accessibilityItem: NSMenuItem!
    private var cancelItem: NSMenuItem!
    private var cancelHotKey: GlobalHotKey?
    private var hotKey: GlobalHotKey?
    private var hotKeyConfiguration = HotKeyConfiguration.load()
    private var shortcutCapture: ShortcutCaptureWindowController?
    private var automaticSendEnabled: Bool = {
        let defaults = UserDefaults.standard
        let key = "automaticSendEnabled"
        return defaults.object(forKey: key) == nil ? true : defaults.bool(forKey: key)
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        runtime.setAutomaticSendEnabled(automaticSendEnabled)
        configureStatusItem()
        // Reject a saved collision without rewriting it or silently stealing it.
        if !CancelShortcut.matches(keyCode: hotKeyConfiguration.keyCode, modifiers: hotKeyConfiguration.carbonModifiers) {
            registerHotKey(hotKeyConfiguration, showErrorOnFailure: true)
            registerCancelHotKey()
        } else {
            showError("Your saved audio shortcut conflicts with Ctrl+E (Cancel Recording). Neither hotkey is enabled. Choose a different audio shortcut from Change Shortcut. Your saved setting has not been overwritten.")
        }
        runtime.requestInitialPermissions()
        showFirstLaunchHelpIfNeeded()
    }

    func applicationWillTerminate(_ notification: Notification) {
        machine.shutdown()
    }

    private func configureStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusAppearance()

        let menu = NSMenu()
        menu.delegate = self

        startStopItem = NSMenuItem(
            title: "Start Recording",
            action: #selector(toggleRecording),
            keyEquivalent: ""
        )
        startStopItem.target = self
        menu.addItem(startStopItem)
        cancelItem = NSMenuItem(title: "Cancel Recording  ⌃E", action: #selector(cancelRecording), keyEquivalent: "")
        cancelItem.target = self
        menu.addItem(cancelItem)

        shortcutItem = NSMenuItem(
            title: "Change Shortcut…",
            action: #selector(changeShortcut),
            keyEquivalent: ""
        )
        shortcutItem.target = self
        menu.addItem(shortcutItem)

        automaticSendItem = NSMenuItem(
            title: "Send Automatically After Paste",
            action: #selector(toggleAutomaticSend),
            keyEquivalent: ""
        )
        automaticSendItem.target = self
        menu.addItem(automaticSendItem)

        menu.addItem(.separator())

        microphoneItem = NSMenuItem(
            title: "Microphone Permission",
            action: #selector(openMicrophoneSettings),
            keyEquivalent: ""
        )
        microphoneItem.target = self
        menu.addItem(microphoneItem)

        accessibilityItem = NSMenuItem(
            title: "Accessibility Permission",
            action: #selector(openAccessibilitySettings),
            keyEquivalent: ""
        )
        accessibilityItem.target = self
        menu.addItem(accessibilityItem)

        menu.addItem(.separator())

        let about = NSMenuItem(title: "About Discord Voice Hotkey", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)

        let quit = NSMenuItem(title: "Quit", action: #selector(quitApplication), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        statusItem.menu = menu
        refreshMenu()
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshMenu()
    }

    @objc private func toggleRecording() {
        do {
            try machine.toggle()
            updateStatusAppearance()
            refreshMenu()
        } catch {
            updateStatusAppearance()
            refreshMenu()
            showError(error.localizedDescription)
        }
    }

    @objc private func cancelRecording() {
        machine.cancel()
        updateStatusAppearance()
        refreshMenu()
    }

    private func registerCancelHotKey() {
        do {
            cancelHotKey = try GlobalHotKey(configuration: HotKeyConfiguration(
                keyCode: CancelShortcut.keyCode, carbonModifiers: CancelShortcut.modifiers, displayName: "⌃E"
            )) { [weak self] in self?.cancelRecording() }
        } catch { showError(error.localizedDescription) }
    }

    @objc private func changeShortcut() {
        if shortcutCapture == nil {
            shortcutCapture = ShortcutCaptureWindowController { [weak self] configuration in
                guard let self else { return }
                try self.applyHotKey(configuration)
            }
        }
        shortcutCapture?.beginCapture()
    }

    @objc private func toggleAutomaticSend() {
        automaticSendEnabled.toggle()
        UserDefaults.standard.set(automaticSendEnabled, forKey: "automaticSendEnabled")
        runtime.setAutomaticSendEnabled(automaticSendEnabled)
        refreshMenu()
    }

    @objc private func openMicrophoneSettings() {
        runtime.openMicrophoneSettings()
    }

    @objc private func openAccessibilitySettings() {
        runtime.openAccessibilitySettings()
    }

    @objc private func showAbout() {
        let alert = NSAlert()
        alert.messageText = "Discord Voice Hotkey"
        alert.informativeText = "A native menu bar recorder for macOS.\n\nPress \(hotKeyConfiguration.displayName) to start recording, then press it again to paste an M4A audio attachment and send it automatically after 0.2 seconds."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func quitApplication() {
        NSApp.terminate(nil)
    }

    private func applyHotKey(_ configuration: HotKeyConfiguration) throws {
        guard !CancelShortcut.matches(keyCode: configuration.keyCode, modifiers: configuration.carbonModifiers) else {
            throw NSError(domain: "DiscordVoiceHotkey", code: 1, userInfo: [NSLocalizedDescriptionKey: "Ctrl+E is reserved for Cancel Recording. Choose a different audio shortcut."])
        }
        guard HotKeyRegistrationPolicy.shouldAttemptRegistration(
            configurationChanged: configuration != hotKeyConfiguration,
            hasActiveRegistration: hotKey != nil
        ) else { return }
        let replacement = try GlobalHotKey(configuration: configuration) { [weak self] in
            self?.toggleRecording()
        }
        hotKey = replacement
        hotKeyConfiguration = configuration
        configuration.save()
        if cancelHotKey == nil { registerCancelHotKey() }
        refreshMenu()
    }

    private func registerHotKey(_ configuration: HotKeyConfiguration, showErrorOnFailure: Bool) {
        do {
            hotKey = try GlobalHotKey(configuration: configuration) { [weak self] in
                self?.toggleRecording()
            }
        } catch {
            if showErrorOnFailure { showError(error.localizedDescription) }
        }
    }

    private func updateStatusAppearance() {
        guard let button = statusItem?.button else { return }
        let symbol = StatusIconPolicy.symbolName(isRecording: machine.isRecording)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Discord Voice Hotkey")
        button.image?.isTemplate = true
        button.contentTintColor = StatusIconPolicy.usesExplicitTint(isRecording: machine.isRecording)
            ? .systemRed
            : nil
        button.toolTip = machine.isRecording
            ? "Recording… Press \(hotKeyConfiguration.displayName) to stop, or ⌃E to cancel"
            : "Press \(hotKeyConfiguration.displayName) to record"
    }

    private func refreshMenu() {
        cancelItem?.isEnabled = machine.isRecording
        startStopItem?.title = machine.isRecording
            ? (automaticSendEnabled
                ? "Stop, Paste, and Send  \(hotKeyConfiguration.displayName)"
                : "Stop and Paste  \(hotKeyConfiguration.displayName)")
            : "Start Recording  \(hotKeyConfiguration.displayName)"
        shortcutItem?.title = "Change Shortcut…  (Current: \(hotKeyConfiguration.displayName))"
        automaticSendItem?.title = "Send Automatically After Paste (0.2s)"
        automaticSendItem?.state = automaticSendEnabled ? .on : .off
        microphoneItem?.title = runtime.microphoneAuthorized
            ? "✓ Microphone Allowed"
            : "⚠ Enable Microphone…"
        accessibilityItem?.title = runtime.accessibilityAuthorized
            ? "✓ Accessibility Allowed"
            : "⚠ Enable Accessibility…"
    }

    private func showFirstLaunchHelpIfNeeded() {
        let key = "didShowFirstLaunchHelp"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            let alert = NSAlert()
            alert.messageText = "Discord Voice Hotkey is ready"
            alert.informativeText = "The microphone icon now lives in your menu bar.\n\nPress \(self.hotKeyConfiguration.displayName) once to record and again to paste and automatically send the audio attachment. Press Ctrl+E to discard the current recording and remain idle; press the recording shortcut again to start fresh. You can change the shortcut or disable automatic sending from the menu bar."
            alert.alertStyle = .informational
            alert.addButton(withTitle: "Got it")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Discord Voice Hotkey"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
