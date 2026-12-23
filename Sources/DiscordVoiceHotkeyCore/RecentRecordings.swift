import Foundation

/// Finished recordings kept in memory only, newest first. Nothing is persisted;
/// quitting the app clears the list.
public struct RecentRecording: Equatable {
    public let id: UUID
    public let createdAt: Date
    public let duration: TimeInterval
    public let fileExtension: String
    public let data: Data
    public var cancelled: Bool = false
}

public final class RecentRecordingStore {
    public static let capacity = 10
    public private(set) var items: [RecentRecording] = []
    public init() {}

    public var latest: RecentRecording? { items.first }

    @discardableResult
    public func add(data: Data, fileExtension: String, duration: TimeInterval, at date: Date = Date(),
                    cancelled: Bool = false) -> RecentRecording? {
        guard !data.isEmpty else { return nil }
        let item = RecentRecording(id: UUID(), createdAt: date, duration: max(0, duration),
                                   fileExtension: fileExtension.isEmpty ? "m4a" : fileExtension, data: data,
                                   cancelled: cancelled)
        items.insert(item, at: 0)
        if items.count > Self.capacity { items.removeLast(items.count - Self.capacity) }
        return item
    }

    public func item(id: UUID) -> RecentRecording? { items.first { $0.id == id } }
    public func removeAll() { items.removeAll() }

    public static func menuTitle(for item: RecentRecording, calendar: Calendar = .current) -> String {
        let f = DateFormatter(); f.calendar = calendar; f.timeZone = calendar.timeZone; f.dateFormat = "HH:mm:ss"
        let seconds = Int(item.duration.rounded())
        let length = seconds >= 60 ? "\(seconds / 60)m \(seconds % 60)s" : "\(seconds)s"
        return "\(f.string(from: item.createdAt)) · \(length)" + (item.cancelled ? " · cancelled" : "")
    }
}

/// Ctrl+Command+R pastes the most recent finished recording again.
public enum PasteLastRecordingShortcut {
    public static let keyCode: UInt32 = 15 // R
    public static let modifiers: UInt32 = 4096 | 256 // control | command
    public static let displayName = "⌃⌘R"
    public static func matches(keyCode: UInt32, modifiers: UInt32) -> Bool {
        keyCode == Self.keyCode && modifiers == Self.modifiers
    }
}
