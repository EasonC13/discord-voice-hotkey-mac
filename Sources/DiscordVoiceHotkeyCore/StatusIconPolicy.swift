public enum StatusIconPolicy {
    public static func symbolName(isRecording: Bool, isInputMuted: Bool = false) -> String {
        if isInputMuted { return "mic.slash.circle.fill" }
        return isRecording ? "record.circle.fill" : "mic.circle.fill"
    }

    public enum Tint: Equatable { case adaptive, red, orange }

    public static func tint(isRecording: Bool, isInputMuted: Bool) -> Tint {
        if isInputMuted { return .red }
        return isRecording ? .orange : .adaptive
    }
}
