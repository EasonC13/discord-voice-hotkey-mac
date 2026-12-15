import AppKit
import Carbon
import DiscordVoiceHotkeyCore

struct HotKeyConfiguration: Equatable {
    let keyCode: UInt32
    let carbonModifiers: UInt32
    let displayName: String

    static let `default` = HotKeyConfiguration(
        keyCode: DefaultShortcut.keyCode,
        carbonModifiers: DefaultShortcut.carbonModifiers,
        displayName: DefaultShortcut.displayName
    )

    static func load() -> HotKeyConfiguration {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: "hotKey.keyCode") != nil,
              defaults.object(forKey: "hotKey.modifiers") != nil,
              let displayName = defaults.string(forKey: "hotKey.displayName") else {
            return .default
        }
        return HotKeyConfiguration(
            keyCode: UInt32(defaults.integer(forKey: "hotKey.keyCode")),
            carbonModifiers: UInt32(defaults.integer(forKey: "hotKey.modifiers")),
            displayName: displayName
        )
    }

    func save() {
        let defaults = UserDefaults.standard
        defaults.set(Int(keyCode), forKey: "hotKey.keyCode")
        defaults.set(Int(carbonModifiers), forKey: "hotKey.modifiers")
        defaults.set(displayName, forKey: "hotKey.displayName")
    }

    static func from(event: NSEvent) -> HotKeyConfiguration? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var carbon: UInt32 = 0
        var glyphs = ""

        if flags.contains(.control) { carbon |= UInt32(controlKey); glyphs += "⌃" }
        if flags.contains(.option) { carbon |= UInt32(optionKey); glyphs += "⌥" }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey); glyphs += "⇧" }
        if flags.contains(.command) { carbon |= UInt32(cmdKey); glyphs += "⌘" }

        guard carbon != 0,
              let characters = event.charactersIgnoringModifiers,
              !characters.isEmpty else { return nil }

        let key = characters.uppercased()
        return HotKeyConfiguration(
            keyCode: UInt32(event.keyCode),
            carbonModifiers: carbon,
            displayName: glyphs + key
        )
    }
}

final class GlobalHotKey {
    enum RegistrationError: LocalizedError {
        case installHandler(OSStatus)
        case register(OSStatus)

        var errorDescription: String? {
            switch self {
            case .installHandler(let status):
                return "Could not install the shortcut handler (\(status))."
            case .register(let status):
                return "That shortcut could not be registered (\(status)). It may be used by another app."
            }
        }
    }

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let callback: () -> Void
    private var pressGate = HotKeyPressGate()
    private static var nextID: UInt32 = 0
    private let identifierID: UInt32
    private let stage: DiagnosticStage
    private var releaseTimer: Timer?
    private var loggedRepeat = false

    init(configuration: HotKeyConfiguration, stage: DiagnosticStage = .hotkeyAudio, callback: @escaping () -> Void) throws {
        self.stage = stage
        self.callback = callback
        Self.nextID += 1
        identifierID = Self.nextID

        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
                var identifier = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &identifier) == noErr,
                    identifier.signature == OSType(0x4456484B),
                    identifier.id == hotKey.identifierID else { return OSStatus(eventNotHandledErr) }
                let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                if hotKey.pressGate.handle(isPressed: pressed) {
                    hotKey.loggedRepeat = false
                    Diagnostics.shared.record(hotKey.stage, .accepted)
                    DispatchQueue.main.async { hotKey.callback() }
                } else if !pressed {
                    Diagnostics.shared.record(hotKey.stage, .released)
                } else if !hotKey.loggedRepeat {
                    hotKey.loggedRepeat = true
                    Diagnostics.shared.record(hotKey.stage, .repeatSuppressed)
                }
                return noErr
            },
            2,
            &eventTypes,
            pointer,
            &handlerRef
        )
        guard handlerStatus == noErr else {
            throw RegistrationError.installHandler(handlerStatus)
        }

        let identifier = EventHotKeyID(signature: OSType(0x4456484B), id: identifierID) // DVHK
        let registerStatus = RegisterEventHotKey(
            configuration.keyCode,
            configuration.carbonModifiers,
            identifier,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        guard registerStatus == noErr else {
            if let handlerRef { RemoveEventHandler(handlerRef) }
            throw RegistrationError.register(registerStatus)
        }
        Diagnostics.shared.record(stage, .registered)
        // Read only this registered shortcut's key state. No event tap, ordinary
        // typing capture, timeout-based rearming or extra permission prompt.
        let timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
            guard let self, self.pressGate.isHeld else { return }
            let down = CGEventSource.keyState(.hidSystemState, key: CGKeyCode(configuration.keyCode))
            self.pressGate.observePhysicalKey(isDown: down)
            if !down { Diagnostics.shared.record(self.stage, .physicalRelease) }
        }
        releaseTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    deinit {
        releaseTimer?.invalidate()
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
