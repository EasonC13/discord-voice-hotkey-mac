import AppKit
import DiscordVoiceHotkeyCore

final class DiagnosticsWindow: NSWindowController {
    private let textView = NSTextView()
    private var timer: Timer?
    private let status: () -> String
    private let log: Diagnostics

    init(log: Diagnostics = .shared, status: @escaping () -> String) {
        self.log = log
        self.status = status
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 480),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Voice Hotkey Diagnostics"
        super.init(window: window)
        let content = NSView(frame: window.contentView!.bounds)
        content.autoresizingMask = [.width, .height]
        let scroll = NSScrollView(frame: NSRect(x: 16, y: 64, width: 748, height: 400))
        scroll.autoresizingMask = [.width, .height]
        scroll.hasVerticalScroller = true
        textView.frame = scroll.contentView.bounds
        textView.minSize = NSSize(width: 0, height: 400)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        scroll.documentView = textView
        content.addSubview(scroll)
        for (title, action, x) in [("Copy Diagnostics", #selector(copyDiagnostics), 16.0),
                                   ("Export Diagnostics…", #selector(exportDiagnostics), 200.0)] {
            let button = NSButton(title: title, target: self, action: action)
            button.frame = NSRect(x: x, y: 18, width: 180, height: 32)
            content.addSubview(button)
        }
        window.contentView = content
        window.center()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    func present() {
        refresh()
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        if timer == nil {
            let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.refresh() }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }
    private var report: String {
        let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0")
            .filter { $0.isNumber || $0 == "." }
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return "Voice Hotkey \(version); macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)\n"
            + "Local, bounded metadata only (latest 256 events). No transcript, audio, credentials, URLs, input or clipboard contents. Nothing is uploaded automatically.\n"
            + (log.persistenceFailed ? "WARNING: Log persistence failed; in-memory evidence is still available.\n" : "Logs persist locally across relaunches.\n")
            + "Status: \(status())\n\n" + log.text
    }
    private func refresh() { textView.string = report }
    @objc func copyDiagnostics() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if pasteboard.setString(report, forType: .string) { log.record(.diagnostics, .copied) }
    }
    @objc func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Voice-Hotkey-Diagnostics.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try export(to: url)
        } catch {
            log.record(.diagnostics, .failed)
            let alert = NSAlert()
            alert.messageText = "Could not export diagnostics"
            alert.informativeText = "Choose another writable location or use Copy Diagnostics."
            alert.runModal()
        }
    }
    private func export(to url: URL) throws {
        try report.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        log.record(.diagnostics, .exported)
    }

    /// Installed-bundle smoke uses the actual window, Copy action and export
    /// writer with isolated synthetic metadata. No recording/HTTP is started.
    static func smoke(exportURL: URL) throws {
        let logURL = exportURL.deletingLastPathComponent().appendingPathComponent("events.json")
        let log = Diagnostics(file: logURL)
        log.record(.network, .httpResponse, code: 503)
        let controller = DiagnosticsWindow(log: log, status: { "Synthetic diagnostic status" })
        controller.present()
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        guard controller.window?.isVisible == true, controller.textView.frame.width > 0,
              controller.textView.string.contains("httpResponse code=503") else {
            throw NSError(domain: "DiagnosticsSmoke", code: 1)
        }
        let beforeCopy = controller.report
        controller.copyDiagnostics()
        guard NSPasteboard.general.string(forType: .string) == beforeCopy else {
            throw NSError(domain: "DiagnosticsSmoke", code: 2)
        }
        let beforeExport = controller.report
        try controller.export(to: exportURL)
        guard try String(contentsOf: exportURL, encoding: .utf8) == beforeExport,
              Diagnostics(file: logURL).events.count == 3 else {
            throw NSError(domain: "DiagnosticsSmoke", code: 3)
        }
        controller.window?.close()
    }
    deinit { timer?.invalidate() }
}
