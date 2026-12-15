public enum CancelShortcut {
    public static let keyCode: UInt32 = 14
    public static let modifiers: UInt32 = 1 << 12
    public static func matches(keyCode: UInt32, modifiers: UInt32) -> Bool {
        keyCode == self.keyCode && modifiers == self.modifiers
    }
}

/// Carbon can repeat pressed events. Only a release admits the next press.
public struct HotKeyPressGate {
    private var held = false
    public init() {}
    public var isHeld: Bool { held }
    /// Recover only after observed physical key-up, never a debounce timeout.
    /// A held key stays gated even if Carbon repeats for minutes.
    public mutating func observePhysicalKey(isDown: Bool) {
        if !isDown { held = false }
    }
    public mutating func handle(isPressed: Bool) -> Bool {
        if !isPressed { held = false; return false }
        guard !held else { return false }
        held = true
        return true
    }
}
