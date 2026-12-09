public enum CancelShortcut {
    public static let keyCode: UInt32 = 18
    public static let modifiers: UInt32 = 1 << 12
    public static func matches(keyCode: UInt32, modifiers: UInt32) -> Bool {
        keyCode == self.keyCode && modifiers == self.modifiers
    }
}

/// Carbon can repeat pressed events. Only a release admits the next press.
public struct HotKeyPressGate {
    private var held = false
    public init() {}
    public mutating func handle(isPressed: Bool) -> Bool {
        if !isPressed { held = false; return false }
        guard !held else { return false }
        held = true
        return true
    }
}
