public enum StatusIconPolicy {
    public static func symbolName(isRecording: Bool, isInputMuted: Bool = false) -> String {
        if isInputMuted { return "mic.slash.circle.fill" }
        return isRecording ? "record.circle.fill" : "mic.circle.fill"
    }

    public static func usesExplicitTint(isRecording: Bool) -> Bool {
        isRecording
    }
}
