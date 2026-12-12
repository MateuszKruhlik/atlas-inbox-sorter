import AppKit
import Foundation

private let support = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/Atlas Inbox Sorter/history", isDirectory: true)

final class Notice: NSPanel {
    let titleLine = NSTextField(labelWithString: "")
    let detail = NSTextField(wrappingLabelWithString: "")
    let picture = NSImageView()
    let activity = NSProgressIndicator()
    let report = NSButton(title: "Wynik", target: nil, action: nil)
    let dismiss = NSButton()
    private var reportURL: URL?
    var onDismiss: (() -> Void)?

    init() {
        let w: CGFloat = 385
        let h: CGFloat = 96
        super.init(contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Atlas Inbox Sorter"
        setAccessibilityLabel(title)
        isFloatingPanel = true
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        hasShadow = true
        backgroundColor = .clear
        isMovableByWindowBackground = true
        let shell = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        shell.material = .popover
        shell.blendingMode = .behindWindow
        shell.state = .active
        shell.wantsLayer = true
        shell.layer?.cornerRadius = 21
        shell.layer?.cornerCurve = .continuous
        shell.layer?.masksToBounds = true
        contentView = shell
        picture.frame = NSRect(x: 16, y: 25, width: 46, height: 46)
        picture.image = NSApp.applicationIconImage
        picture.imageScaling = .scaleProportionallyUpOrDown
        titleLine.frame = NSRect(x: 76, y: 56, width: 271, height: 21)
        titleLine.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLine.lineBreakMode = .byTruncatingTail
        detail.frame = NSRect(x: 76, y: 15, width: 267, height: 37)
        detail.font = .systemFont(ofSize: 13)
        detail.textColor = .labelColor.withAlphaComponent(0.84)
        detail.maximumNumberOfLines = 2
        detail.lineBreakMode = .byWordWrapping
        activity.style = .spinning
        activity.controlSize = .small
        activity.isDisplayedWhenStopped = false
        activity.frame = NSRect(x: 343, y: 23, width: 17, height: 17)
        report.bezelStyle = .rounded
        report.controlSize = .small
        report.frame = NSRect(x: 304, y: 19, width: 68, height: 27)
        report.target = self
        report.action = #selector(showReport)
        report.isHidden = true
        dismiss.bezelStyle = .inline
        dismiss.isBordered = false
        dismiss.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Zamknij")
        dismiss.contentTintColor = .labelColor.withAlphaComponent(0.62)
        dismiss.target = self
        dismiss.action = #selector(hideNotice)
        dismiss.frame = NSRect(x: 344, y: 57, width: 23, height: 23)
        [picture, titleLine, detail, report, activity, dismiss].forEach { shell.addSubview($0) }
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        setFrameTopLeftPoint(NSPoint(x: visible.maxX - w - 18, y: visible.maxY - 18))
    }

    @objc func hideNotice() { onDismiss?() }
    @objc func showReport() {
        if let url = reportURL { NSWorkspace.shared.open(url) }
        onDismiss?()
    }

    func display(_ headline: String, _ description: String, running: Bool, file: String? = nil) {
        titleLine.stringValue = headline
        detail.stringValue = description
        reportURL = nil
        if let file, !file.isEmpty {
            let url = URL(fileURLWithPath: file).resolvingSymlinksInPath()
            let safeRoot = support.resolvingSymlinksInPath().path + "/"
            if url.path.hasPrefix(safeRoot), url.pathExtension == "txt", FileManager.default.fileExists(atPath: url.path) {
                reportURL = url
            }
        }
        report.isHidden = reportURL == nil
        detail.frame.size.width = reportURL == nil ? 261 : 222
        dismiss.toolTip = running ? "Ukryj okno. Praca będzie trwała do końca tej partii." : "Zamknij"
        if running { activity.startAnimation(self) } else { activity.stopAnimation(self) }
    }
}

final class Launcher: NSObject, NSApplicationDelegate {
    private var child: Process?
    private var done = false
    private var hidden = false
    private var serial = 0
    private var panel: Notice!
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = Notice()
        panel.onDismiss = { [weak self] in
            guard let self else { return }
            self.hidden = true
            self.panel.orderOut(nil)
            if self.done { NSApp.terminate(nil) }
        }
        start()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if done { start() }
        else { hidden = false; panel.orderFrontRegardless() }
        return true
    }

    private func start() {
        timer?.invalidate()
        done = false
        hidden = false
        serial += 1
        let run = serial
        panel.display("Sprawdzam Inbox", "Atlas Inbox Sorter", running: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, self.serial == run, !self.done, !self.hidden else { return }
            self.panel.orderFrontRegardless()
        }
        let profile = support.deletingLastPathComponent()
        let files = ["binding.json", "model/weights.json", "model/weights.bin"]
        guard files.allSatisfy({ FileManager.default.isReadableFile(atPath: profile.appendingPathComponent($0).path) }) else {
            fail("Brak konfiguracji. Sprawdź instrukcję instalacji w README.")
            return
        }
        if NSRunningApplication.runningApplications(withBundleIdentifier: "com.asekachov.Atlas").isEmpty {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            config.addsToRecentItems = false
            let url = URL(fileURLWithPath: "/Applications/Atlas.app")
            NSWorkspace.shared.openApplication(at: url, configuration: config) { [weak self] _, error in
                DispatchQueue.main.async {
                    guard let self, self.serial == run else { return }
                    if error != nil { self.fail("Otwórz Atlas i ponów próbę.") }
                    else { self.execute(run) }
                }
            }
        } else { execute(run) }
    }

    private func execute(_ run: Int) {
        guard let resources = Bundle.main.resourceURL else { fail("Brakuje plików skrótu."); return }
        let python = URL(fileURLWithPath: "/opt/homebrew/bin/python3")
        let process = Process()
        process.executableURL = python
        process.arguments = ["-I", "-B", "-S", resources.appendingPathComponent("atlas_inbox/main.py").path]
        process.currentDirectoryURL = resources
        process.environment = ["HOME": FileManager.default.homeDirectoryForCurrentUser.path,
                               "PATH": "/usr/bin:/bin:/opt/homebrew/bin", "LANG": "en_US.UTF-8"]
        process.qualityOfService = .utility
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        child = process
        do { try process.run() }
        catch { fail("Nie udało się uruchomić lokalnego Pythona."); return }
        let input = pipe.fileHandleForReading
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var lines = Data()
            while true {
                let chunk = input.availableData
                if chunk.isEmpty { break }
                lines.append(chunk)
                while let split = lines.firstIndex(of: 10) {
                    let part = Data(lines[..<split])
                    lines.removeSubrange(lines.startIndex...split)
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.serial == run else { return }
                        self.handle(part)
                    }
                }
            }
            process.waitUntilExit()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.serial == run else { return }
                self.child = nil
                if !self.done { self.fail("Sprawdź pliki skrótu w folderze Aplikacje.") }
            }
        }
    }

    private func handle(_ data: Data) {
        guard !done, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = object["status"] as? String else { return }
        let text = object["message"] as? String ?? ""
        func n(_ key: String) -> Int { object[key] as? Int ?? 0 }
        switch status {
        case "progress":
            let line = n("count") > 0 ? "\(n("count")) z \(n("total"))" : "Atlas Inbox Sorter"
            panel.display(text, line, running: true)
        case "empty":
            if let report = object["report"] as? String {
                finish("Inbox jest pusty", "Możesz wrócić do ostatniego podsumowania.", 5, report)
            } else {
                finish("Inbox jest pusty", "Wszystko na miejscu.", 2.4)
            }
        case "busy":
            finish("Porządkowanie już trwa", "Nie trzeba uruchamiać skrótu ponownie.", 3)
        case "done":
            let title = n("remaining") == 0 ? "Inbox jest pusty" : "Nowe w Inboxie: \(n("remaining"))"
            let detail = "Z Inboxu \(n("incoming"))  ·  Nowe pliki \(n("imported"))\nKopie \(n("duplicates"))  ·  Do przejrzenia \(n("review"))"
            finish(title, detail, n("review") > 0 || n("remaining") > 0 ? 13 : 7, object["report"] as? String)
        default:
            finish("Porządkowanie wstrzymane", text, 0, object["report"] as? String)
        }
    }

    private func fail(_ message: String) { finish("Atlas Inbox Sorter", message, 0) }
    private func finish(_ headline: String, _ detail: String, _ seconds: Double, _ file: String? = nil) {
        done = true
        if hidden && seconds > 0 { NSApp.terminate(nil); return }
        panel.display(headline, detail, running: false, file: file)
        panel.orderFrontRegardless()
        if seconds > 0 {
            timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in NSApp.terminate(nil) }
        }
    }
}

let app = NSApplication.shared
let launcher = Launcher()
app.setActivationPolicy(.accessory)
app.delegate = launcher
app.run()
