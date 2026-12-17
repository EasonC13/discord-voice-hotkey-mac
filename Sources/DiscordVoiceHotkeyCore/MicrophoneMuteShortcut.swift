public enum MicrophoneMuteShortcut {
    public static let keyCode: UInt32 = 46 // physical M
    public static let modifiers: UInt32 = 1 << 8 // Carbon cmdKey
    public static let displayName = "⌘M"
    public static func matches(keyCode: UInt32, modifiers: UInt32) -> Bool {
        keyCode == Self.keyCode && modifiers == Self.modifiers
    }
}
