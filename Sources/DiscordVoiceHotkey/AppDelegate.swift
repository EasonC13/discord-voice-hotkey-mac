import AppKit
import DiscordVoiceHotkeyCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let runtime = MacRecordingRuntime()
    private let muteController: MicrophoneMuteController
    private var inputObservation: CoreAudioInputObservation?
    private var statusSymbol = ""
    private var muteHotKey: GlobalHotKey?
    private var pasteLastHotKey: GlobalHotKey?
    private var pasteLastItem: NSMenuItem?
    private var recentMenuItem: NSMenuItem?

    private func registerPasteLastHotKey() {
        guard !isReserved(hotKeyConfiguration) else { return }
        do {
            pasteLastHotKey = try GlobalHotKey(configuration: HotKeyConfiguration(
                keyCode: PasteLastRecordingShortcut.keyCode, carbonModifiers: PasteLastRecordingShortcut.modifiers,
                displayName: PasteLastRecordingShortcut.displayName)) { [weak self] in self?.pasteLastRecording() }
        } catch { recordFailure(.paste, code: (error as NSError).code) }
    }

    @objc private func pasteLastRecording() {
        guard !machine.isRecording, let item = runtime.recentRecordings.latest else { return }
        do { try runtime.pasteRecentRecording(item) }
        catch { recordFailure(.paste, code: (error as NSError).code) }
    }

    @objc private func copyRecentRecording(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let item = runtime.recentRecordings.item(id: id) else { return }
        do { try runtime.copyRecentRecording(item) }
        catch { recordFailure(.paste, code: (error as NSError).code) }
    }

    private func refreshRecentMenu() {
        let items = runtime.recentRecordings.items
        pasteLastItem?.isEnabled = !items.isEmpty && !machine.isRecording
        recentMenuItem?.title = "Recent Recordings (\(items.count))"
        let submenu = NSMenu()
        if items.isEmpty {
            submenu.addItem(NSMenuItem(title: "No recordings yet", action: nil, keyEquivalent: ""))
        } else {
            let note = NSMenuItem(title: "Click to copy. Kept in memory until quit.", action: nil, keyEquivalent: "")
            note.isEnabled = false
            submenu.addItem(note)
            for item in items {
                let entry = NSMenuItem(title: RecentRecordingStore.menuTitle(for: item),
                                       action: #selector(copyRecentRecording(_:)), keyEquivalent: "")
                entry.target = self
                entry.representedObject = item.id
                submenu.addItem(entry)
            }
        }
        recentMenuItem?.submenu = submenu
    }
    private var muteMenuItem: NSMenuItem?
    private var manualTarget: MicrophoneIdentity?
    private var manualItem: NSMenuItem?

    @objc private func beforeSleep(_ note: Notification) {
        manualTarget = nil
        muteController.willSleep()
    }

    @objc private func afterWake(_ note: Notification) {
        muteController.didWake()
        recordMuteState()
        updateStatusAppearance()
    }

    @objc private func recoverCurrentMicrophone() {
        _ = muteController.unmuteCurrentInput(expected: manualTarget)
        manualTarget = nil
        recordMuteState()
        updateStatusAppearance()
        refreshMenu()
    }
    private var muteTimer: Timer?
    private var muteRegistrationStatus = "Command+M not registered"

    private let log: Diagnostics

    init(log: Diagnostics = .shared,
         muteController: MicrophoneMuteController = MicrophoneMuteController(backend: CoreAudioMicrophoneBackend())) {
        self.log = log
        self.muteController = muteController
        super.init()
    }
    private lazy var speechJobs = SpeechJobs(runtime: runtime)
    private lazy var machine = RecordingSessionMachine(runtime: runtime, transcribe: { [weak self] url in
        self?.transcribe(url)
    })
    private var textHotKey: GlobalHotKey?
    private var transcriptLease: TranscriptInputLease?
    private var recordingGeneration = UUID()
    private var recoveryItem: NSMenuItem?
    private var diagnosticStatusItem: NSMenuItem?
    private var diagnosticsWindow: DiagnosticsWindow?
    private var transcriptionItem: NSMenuItem?
    private var serverURL: String { UserDefaults.standard.string(forKey: "speechServerURL") ?? SpeechEndpoint.defaultURL }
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
        log.record(.app, .started)
        runtime.setAutomaticSendEnabled(automaticSendEnabled)
        configureStatusItem()
        speechJobs.onChange = { [weak self] in self?.refreshMenu() }
        // Reject a saved collision without rewriting it or silently stealing it.
        if !isReserved(hotKeyConfiguration) {
            registerHotKey(hotKeyConfiguration)
            registerCancelHotKey()
            registerTextHotKey()
            registerPasteLastHotKey()
        } else {
            recordFailure(.hotkeyAudio, code: 1)
        }
        registerMuteHotKey()
        muteController.refresh() // HAL discovery only, never opens an audio stream.
        recordMuteState()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(beforeSleep(_:)), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(afterWake(_:)), name: NSWorkspace.didWakeNotification, object: nil)
        inputObservation = CoreAudioInputObservation { [weak self] routeChanged in
            guard let self else { return }
            if routeChanged {
                self.muteController.inputRouteDidChange()
                self.recordMuteState()
            }
            self.muteController.refresh()
            self.recordMuteState()
            self.updateStatusAppearance()
        }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self else { return }
            let previous = self.muteController.state
            self.muteController.refresh()
            if previous != self.muteController.state { self.recordMuteState() }
            self.updateStatusAppearance()
        }
        muteTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        updateStatusAppearance()
        // Permissions and all windows are explicit menu actions only.
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        muteTimer?.invalidate()
        inputObservation = nil
        // Never unmute on quit: shutdown is not user authorization to transmit.
        speechJobs.shutdown()
        transcriptLease = nil
        machine.shutdown()
    }

    private func configureStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        updateStatusAppearance()

        let menu = NSMenu()
        menu.delegate = self
        let muteItem = NSMenuItem(title: "Toggle Default Input Mute  ⌘M", action: #selector(toggleMicrophoneMute), keyEquivalent: "")
        muteItem.target = self
        menu.addItem(muteItem)
        muteMenuItem = muteItem
        let unmute = NSMenuItem(title: "Unmute Current Input", action: #selector(recoverCurrentMicrophone), keyEquivalent: "")
        unmute.target = self
        menu.addItem(unmute)
        manualItem = unmute
        unmute.isHidden = true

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
        let textItem = NSMenuItem(title: "Start Recording / Stop and Transcribe  ⌃T", action: #selector(toggleTextRecording), keyEquivalent: "")
        textItem.target = self
        menu.addItem(textItem)
        transcriptionItem = textItem
        let pasteLast = NSMenuItem(title: "Paste Last Recording  ⌃⌘R", action: #selector(pasteLastRecording), keyEquivalent: "")
        pasteLast.target = self
        menu.addItem(pasteLast)
        pasteLastItem = pasteLast
        let recent = NSMenuItem(title: "Recent Recordings (0)", action: nil, keyEquivalent: "")
        menu.addItem(recent)
        recentMenuItem = recent
        let serverItem = NSMenuItem(title: "Transcription Server URL…", action: #selector(changeSpeechServer), keyEquivalent: "")
        serverItem.target = self
        menu.addItem(serverItem)
        let recovery = NSMenuItem(title: "Recover Transcript / Retry Audio…", action: #selector(recoverSpeech), keyEquivalent: "")
        recovery.target = self
        menu.addItem(recovery)
        recoveryItem = recovery
        let status = NSMenuItem(title: "Ready", action: nil, keyEquivalent: "")
        menu.addItem(status)
        diagnosticStatusItem = status
        for (title, action) in [("Show Diagnostics…", #selector(showDiagnostics)),
                                ("Copy Diagnostics", #selector(copyDiagnostics)),
                                ("Export Diagnostics…", #selector(exportDiagnostics))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }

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
        muteController.refresh()
        manualTarget = muteController.recoveryTarget
        manualItem?.isHidden = manualTarget == nil
        updateStatusAppearance()
        refreshMenu()
    }

    @objc private func toggleRecording() {
        toggle(delivery: .audio)
    }

    @objc private func toggleTextRecording() { toggle(delivery: .text) }

    private func toggle(delivery: RecordingDelivery) {
        let wasRecording = machine.isRecording
        log.record(wasRecording ? (delivery == .text ? .stopText : .stopAudio) : .recording, .requested)
        let lease = wasRecording ? transcriptLease : TranscriptInputLease.capture()
        do {
            if !wasRecording { transcriptLease = lease }
            if wasRecording {
                try machine.toggle(delivery: delivery)
            } else {
                let admitted = try muteController.startRecording { try machine.toggle(delivery: delivery) }
                recordMuteState()
                guard admitted else {
                    transcriptLease = nil
                    log.record(.microphoneMute, .recordingBlocked, code: muteController.errorCode)
                    updateStatusAppearance()
                    refreshMenu()
                    return
                }
            }
            if !wasRecording, machine.isRecording { recordingGeneration = UUID() }
            if !machine.isRecording { transcriptLease = nil }
            updateStatusAppearance()
            refreshMenu()
        } catch {
            log.record(wasRecording ? (delivery == .text ? .stopText : .stopAudio) : .recording, .failed, code: (error as NSError).code)
            updateStatusAppearance()
            refreshMenu()
            // Failure is already recorded above; never open UI here.
        }
    }

    @objc private func cancelRecording() {
        log.record(.recording, .cancelled)
        transcriptLease = nil
        machine.cancel()
        updateStatusAppearance()
        refreshMenu()
    }

    private func isReserved(_ configuration: HotKeyConfiguration) -> Bool {
        MicrophoneMuteShortcut.matches(keyCode: configuration.keyCode, modifiers: configuration.carbonModifiers)
            || CancelShortcut.matches(keyCode: configuration.keyCode, modifiers: configuration.carbonModifiers)
            || PasteLastRecordingShortcut.matches(keyCode: configuration.keyCode, modifiers: configuration.carbonModifiers)
            || (configuration.keyCode == 17 && configuration.carbonModifiers == 4096)
    }

    @objc private func toggleMicrophoneMute() {
        _ = muteController.toggle()
        recordMuteState()
        updateStatusAppearance()
        refreshMenu()
    }

    private func recordMuteState() {
        // Closed enum labels only; no device UID/name is persisted.
        let outcome: DiagnosticOutcome
        switch muteController.state {
        case .mutedByApp: outcome = .inputMuted
        case .restored: outcome = .inputRestored
        case .alreadyMuted: outcome = .inputAlreadyMuted
        case .unsupported: outcome = .inputMuteUnsupported
        case .noInput: outcome = .inputUnavailable
        case .deviceChanged: outcome = .inputDeviceChanged
        case .ownershipLost: outcome = .inputOwnershipLost
        case .failed: outcome = .failed
        case .ready: outcome = .available
        }
        log.record(.microphoneMute, outcome, code: muteController.errorCode)
    }

    private func registerMuteHotKey() {
        guard !MicrophoneMuteShortcut.matches(keyCode: hotKeyConfiguration.keyCode,
            modifiers: hotKeyConfiguration.carbonModifiers) else {
            muteRegistrationStatus = "Shortcut conflict — change saved audio shortcut"
            log.record(.hotkeyMute, .shortcutConflict)
            return
        }
        do {
            muteHotKey = try GlobalHotKey(configuration: HotKeyConfiguration(
                keyCode: MicrophoneMuteShortcut.keyCode, carbonModifiers: MicrophoneMuteShortcut.modifiers,
                displayName: MicrophoneMuteShortcut.displayName), stage: .hotkeyMute) { [weak self] in
                    self?.toggleMicrophoneMute()
                }
            muteRegistrationStatus = "Command+M active (replaces Minimize)"
        } catch {
            muteRegistrationStatus = "Command+M unavailable — see diagnostics"
            log.record(.hotkeyMute, .failed, code: (error as NSError).code)
        }
    }

    private func registerTextHotKey() {
        do {
            textHotKey = try GlobalHotKey(configuration: HotKeyConfiguration(
                keyCode: 17, carbonModifiers: 4096, displayName: "⌃T"
            ), stage: .hotkeyText) { [weak self] in self?.toggleTextRecording() }
        } catch { recordFailure(.hotkeyText, code: (error as NSError).code) }
    }

    private func transcribe(_ audio: URL) {
        let generation = recordingGeneration
        do {
            try speechJobs.submit(audio, server: serverURL, lease: transcriptLease) { [weak self] in
                self?.recordingGeneration == generation && self?.machine.isRecording == false
            }
        } catch {
            recordFailure(.recovery, code: (error as NSError).code)
        }
    }

    @objc private func recoverSpeech() { speechJobs.presentRecovery(server: serverURL) }

    private func diagnosticController() -> DiagnosticsWindow {
        if let diagnosticsWindow { return diagnosticsWindow }
        let controller = DiagnosticsWindow { [weak self] in
            guard let self else { return "App unavailable" }
            return self.machine.isRecording ? "Recording — Ctrl+T: stop/transcribe; Ctrl+R: audio; Ctrl+E: cancel" : self.speechJobs.status
        }
        diagnosticsWindow = controller
        return controller
    }
    @objc private func showDiagnostics() { diagnosticController().present() }
    @objc private func copyDiagnostics() { diagnosticController().copyDiagnostics() }
    @objc private func exportDiagnostics() { diagnosticController().exportDiagnostics() }

    @objc private func changeSpeechServer() {
        let alert = NSAlert()
        alert.messageText = "Transcription Server URL"
        alert.informativeText = "Default: \(SpeechEndpoint.defaultURL)\nTailscale must be connected as the server owner. No API key is needed. Audio is forwarded by the private server to the subscription transcription service. Text is pasted only; Enter is never pressed."
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 420, height: 24))
        input.stringValue = serverURL
        alert.accessoryView = input
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            let value = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            _ = try SpeechEndpoint.validate(value)
            UserDefaults.standard.set(value, forKey: "speechServerURL")
        } catch { recordFailure(.app, code: (error as NSError).code) }
    }

    private func registerCancelHotKey() {
        do {
            cancelHotKey = try GlobalHotKey(configuration: HotKeyConfiguration(
                keyCode: CancelShortcut.keyCode, carbonModifiers: CancelShortcut.modifiers, displayName: "⌃E"
            ), stage: .hotkeyCancel) { [weak self] in self?.cancelRecording() }
        } catch { recordFailure(.hotkeyCancel, code: (error as NSError).code) }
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
        alert.informativeText = "A native menu bar recorder for macOS.\n\nCtrl+R or Ctrl+T starts recording. Stop with your audio shortcut for an attachment, or Ctrl+T for transcription and text-only paste (no Enter). Ctrl+E cancels. Transcription uses your configured private server."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func quitApplication() {
        NSApp.terminate(nil)
    }

    private func applyHotKey(_ configuration: HotKeyConfiguration) throws {
        guard !isReserved(configuration) else {
            throw NSError(domain: "DiscordVoiceHotkey", code: 1, userInfo: [NSLocalizedDescriptionKey: "Ctrl+E (Cancel), Ctrl+T (Transcribe), Ctrl+Command+R (Paste Last Recording) and Command+M (Microphone Mute) are reserved. Choose a different audio shortcut."])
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
        if textHotKey == nil { registerTextHotKey() }
        if muteHotKey == nil { registerMuteHotKey() }
        if pasteLastHotKey == nil { registerPasteLastHotKey() }
        refreshMenu()
    }

    private func registerHotKey(_ configuration: HotKeyConfiguration) {
        do {
            hotKey = try GlobalHotKey(configuration: configuration) { [weak self] in
                self?.toggleRecording()
            }
        } catch {
            recordFailure(.hotkeyAudio, code: (error as NSError).code)
        }
    }

    private func updateStatusAppearance() {
        guard let button = statusItem?.button else { return }
        let symbol = StatusIconPolicy.symbolName(isRecording: machine.isRecording, isInputMuted: muteController.isInputMuted)
        guard statusSymbol != symbol || button.image == nil else { return }
        statusSymbol = symbol
        let label = muteController.isInputMuted ? "Default input muted" : "Discord Voice Hotkey"
        guard let source = NSImage(systemSymbolName: symbol, accessibilityDescription: label) else { return }
        button.toolTip = nil
        button.contentTintColor = nil
        let tint = StatusIconPolicy.tint(isRecording: machine.isRecording, isInputMuted: muteController.isInputMuted)
        if tint == .adaptive {
            source.isTemplate = true
            button.image = source
            return
        }
        // Bake color into the alpha mask so the menu bar cannot retint it as a template.
        let color: NSColor = tint == .red ? .systemRed : .systemOrange
        let icon = NSImage(size: source.size, flipped: false) { rect in
            source.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
            color.setFill()
            rect.fill(using: .sourceIn)
            return true
        }
        icon.isTemplate = false
        icon.accessibilityDescription = label
        button.image = icon
    }

    private func refreshMenu() {
        refreshRecentMenu()
        muteMenuItem?.title = "Default Input: \(muteController.menuStatus)  ⌘M — \(muteRegistrationStatus)"
        diagnosticStatusItem?.title = log.persistenceFailed ? "⚠ Diagnostics persistence failed — use Copy Diagnostics" : speechJobs.status
        recoveryItem?.title = "Recover Transcript / Retry Audio (\(speechJobs.availableCount))…"
        recoveryItem?.isEnabled = speechJobs.availableCount > 0
        transcriptionItem?.title = machine.isRecording ? "Stop and Transcribe  ⌃T" : "Start Recording  ⌃T"
        if speechJobs.pendingCount > 0 { recoveryItem?.title += " — Transcribing \(speechJobs.pendingCount)" }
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

    /// Installed native AppKit acceptance uses an injected device, never actual
    /// microphone writes or recording. Real HAL discovery is a separate CLI.
    static func muteSmoke(logURL: URL) throws {
        final class Device: MicrophoneMuteBackend {
            let identity = MicrophoneIdentity(id: 123, uid: "synthetic-mute-fixture")
            var muted = false
            var writes: [Bool] = []
            func defaultInput() throws -> MicrophoneIdentity? { identity }
            func canMute(_ device: MicrophoneIdentity) throws -> Bool { true }
            func readMute(_ device: MicrophoneIdentity) throws -> Bool { muted }
            func writeMute(_ value: Bool, to device: MicrophoneIdentity) throws { muted = value; writes.append(value) }
        }
        let device = Device()
        let mute = MicrophoneMuteController(backend: device)
        let log = Diagnostics(file: logURL)
        let controller = AppDelegate(log: log, muteController: mute)
        // Do not depend on or rewrite the runner's stored shortcut.
        controller.hotKeyConfiguration = .default
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        defer {
            controller.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
            NSStatusBar.system.removeStatusItem(controller.statusItem)
        }
        controller.toggleMicrophoneMute()
        guard controller.statusSymbol == "mic.slash.circle.fill",
              let mutedImage = controller.statusItem.button?.image, !mutedImage.isTemplate,
              let data = mutedImage.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
              (0..<bitmap.pixelsWide).contains(where: { x in
                  (0..<bitmap.pixelsHigh).contains(where: { y in
                      guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
                      return c.alphaComponent > 0.8 && c.redComponent > 0.8 && c.greenComponent < 0.4 && c.blueComponent < 0.4
                  })
              }) else { throw NSError(domain: "MuteIconRedPixels", code: 1) }
        controller.toggleMicrophoneMute()
        guard controller.statusSymbol == "mic.circle.fill", controller.statusItem.button?.image?.isTemplate == true,
              controller.statusItem.button?.contentTintColor == nil else { throw NSError(domain: "MuteIcon", code: 2) }
        controller.toggleMicrophoneMute()
        device.muted = false // External unmute revokes restoration.
        mute.refresh(); controller.updateStatusAppearance()
        guard controller.statusSymbol == "mic.circle.fill" else { throw NSError(domain: "MuteIcon", code: 3) }
        device.muted = true
        mute.refresh(); controller.updateStatusAppearance()
        controller.toggleMicrophoneMute() // Must not unmute the external owner's mute.
        controller.muteHotKey = nil
        let collision = HotKeyConfiguration(keyCode: MicrophoneMuteShortcut.keyCode,
            carbonModifiers: MicrophoneMuteShortcut.modifiers, displayName: "⌘M")
        controller.hotKeyConfiguration = collision
        controller.registerMuteHotKey()
        guard controller.muteHotKey == nil,
              controller.hotKeyConfiguration == collision,
              controller.isReserved(collision),
              log.events.contains(where: { $0.stage == .hotkeyMute && $0.outcome == .shortcutConflict }) else {
            throw NSError(domain: "MuteShortcutConflict", code: 1)
        }
        guard controller.statusSymbol == "mic.slash.circle.fill",
              device.writes == [true, false, true],
              controller.statusItem.button?.toolTip == nil,
              NSApp.modalWindow == nil,
              !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeKey }),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == frontmost,
              log.events.contains(where: { $0.outcome == .inputMuted }),
              log.events.contains(where: { $0.outcome == .inputRestored }) else {
            throw NSError(domain: "MuteIconQuietSmoke", code: 1)
        }
    }

    /// Packaged acceptance: real launch/collision and recovery-save failure,
    /// followed by metadata-only error routing. No microphone or HTTP fixture.
    static func quietSmoke(logURL: URL) throws {
        let log = Diagnostics(file: logURL)
        let controller = AppDelegate(log: log)
        // Force an actual launch configuration failure without changing defaults.
        controller.hotKeyConfiguration = HotKeyConfiguration(
            keyCode: 17, carbonModifiers: 4096, displayName: "⌃T")
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        controller.transcribe(logURL.deletingLastPathComponent().appendingPathComponent("missing-fixture.wav"))
        for stage in [DiagnosticStage.recording, .stopAudio, .stopText, .hotkeyAudio, .hotkeyText, .hotkeyCancel, .network, .recovery] {
            controller.recordFailure(stage, code: 503)
        }
        controller.cancelRecording() // Idle cancel must remain idle.
        controller.runtime.activateApplication(pid: nil) // Legacy hook cannot steal focus.
        do {
            try controller.runtime.pasteAudioFile(logURL)
            throw NSError(domain: "QuietSmokeUnexpectedPaste", code: 1)
        } catch MacRecordingRuntime.RuntimeError.targetChanged { }
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        guard !controller.machine.isRecording,
              controller.statusItem.button?.toolTip == nil,
              NSApp.modalWindow == nil,
              !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeKey }),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == frontmost,
              log.events.contains(where: { $0.stage == .hotkeyAudio && $0.outcome == .failed && $0.code == 1 }),
              log.events.contains(where: { $0.stage == .recovery && $0.outcome == .failed }),
              Diagnostics(file: logURL).events.count == log.events.count else {
            throw NSError(domain: "QuietSmoke", code: 1)
        }
        controller.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        NSStatusBar.system.removeStatusItem(controller.statusItem)
    }

    private func recordFailure(_ stage: DiagnosticStage, code: Int? = nil) {
        log.record(stage, .failed, code: code)
        refreshMenu()
    }

}
