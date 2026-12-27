import AppKit
import AVFoundation
import QuartzCore

final class IntroWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class IntroView: NSView {
    let playerLayer = AVPlayerLayer()
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        playerLayer.videoGravity = .resizeAspectFill
        layer?.addSublayer(playerLayer)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) unavailable") }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }
}

final class Launcher: NSObject, NSApplicationDelegate {
    private var window: IntroWindow?
    private var player: AVPlayer?
    private var keyMonitor: Any?
    private var endObserver: NSObjectProtocol?
    private var failObserver: NSObjectProtocol?
    private var watchdog: DispatchWorkItem?
    private var finishing = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let external = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies/ChatGPT-Bloom/opening.mp4")
        let chosen = FileManager.default.isReadableFile(atPath: external.path) ? external : Bundle.main.url(forResource: "Bloom", withExtension: "mp4")
        guard let url = chosen,
              let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        else { finish(); return }

        let intro = IntroView(frame: NSRect(origin: .zero, size: screen.frame.size))
        let win = IntroWindow(contentRect: screen.frame, styleMask: .borderless,
                              backing: .buffered, defer: false, screen: screen)
        win.setFrame(screen.frame, display: true)
        win.isReleasedWhenClosed = false
        win.contentView = intro
        win.backgroundColor = .black
        win.isOpaque = true
        win.hasShadow = false
        win.level = .screenSaver
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        win.ignoresMouseEvents = false
        window = win

        let item = AVPlayerItem(url: url)
        let video = AVPlayer(playerItem: item)
        player = video
        video.actionAtItemEnd = .pause
        intro.playerLayer.player = video
        intro.needsLayout = true
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in self?.finish() }
        failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in self?.finish() }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            if event.type != .keyDown || event.keyCode == 53 || event.keyCode == 49 {
                self?.finish()
                return nil
            }
            return event
        }
        let timeout = DispatchWorkItem { [weak self] in self?.finish() }
        watchdog = timeout
        let duration = CMTimeGetSeconds(item.asset.duration)
        DispatchQueue.main.asyncAfter(deadline: .now() + (duration.isFinite && duration > 0 ? duration + 15 : 30), execute: timeout)
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        video.play()
    }

    // Do not use the legacy com.openai.chat identifier: it can resolve to Classic.
    // Let the owner explicitly select the already-installed official app once.
    private func officialAppURL() -> URL? {
        let defaults = UserDefaults.standard
        if let path = defaults.string(forKey: "OfficialChatGPTPath"),
           let expectedID = defaults.string(forKey: "OfficialChatGPTBundleID") {
            let url = URL(fileURLWithPath: path)
            if isEligible(url), Bundle(url: url)?.bundleIdentifier == expectedID {
                return url
            }
        }

        window?.orderOut(nil)
        NSApp.activate(ignoringOtherApps: true)
        let picker = NSOpenPanel()
        picker.title = "选择官方新版 ChatGPT"
        picker.message = "请先确认官方新版 ChatGPT 可以独立打开，再选择「应用程序」中的 ChatGPT.app。不要选择 ChatGPT Classic 或 Bloom。"
        picker.prompt = "选择 ChatGPT"
        picker.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        picker.canChooseFiles = true
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = false
        picker.treatsFilePackagesAsDirectories = false
        guard picker.runModal() == .OK, let url = picker.url else { return nil }
        guard isEligible(url), let identifier = Bundle(url: url)?.bundleIdentifier else {
            showSelectionError("请选择官方新版 ChatGPT.app，而不是 Classic、Bloom 或其他应用。")
            return nil
        }
        // Standard macOS policy assessment; never remove quarantine or bypass Gatekeeper.
        let verifier = Process()
        verifier.executableURL = URL(fileURLWithPath: "/usr/sbin/spctl")
        verifier.arguments = ["--assess", "--type", "execute", url.path]
        verifier.standardOutput = FileHandle.nullDevice
        verifier.standardError = FileHandle.nullDevice
        do {
            try verifier.run()
            verifier.waitUntilExit()
            guard verifier.terminationStatus == 0 else {
                showSelectionError("macOS 未通过该应用的安全检查。请从 ChatGPT 官方网站重新下载安装，不要绕过系统防护。")
                return nil
            }
        } catch {
            showSelectionError("无法完成 macOS 安全检查，请先确认官方客户端可以正常打开。")
            return nil
        }
        defaults.set(url.path, forKey: "OfficialChatGPTPath")
        defaults.set(identifier, forKey: "OfficialChatGPTBundleID")
        return url
    }

    private func isEligible(_ url: URL) -> Bool {
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        guard resolved.lastPathComponent.caseInsensitiveCompare("ChatGPT.app") == .orderedSame,
              resolved != Bundle.main.bundleURL.resolvingSymlinksInPath().standardizedFileURL,
              let bundle = Bundle(url: resolved),
              let identifier = bundle.bundleIdentifier,
              identifier != Bundle.main.bundleIdentifier,
              FileManager.default.fileExists(atPath: resolved.path)
        else { return false }
        return bundle.executableURL != nil
    }

    private func showSelectionError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "无法选择该应用"
        alert.informativeText = message
        alert.runModal()
    }

    private func finish() {
        guard !finishing else { return }
        finishing = true
        watchdog?.cancel()
        if let monitor = keyMonitor { NSEvent.removeMonitor(monitor); keyMonitor = nil }
        if let observer = endObserver { NotificationCenter.default.removeObserver(observer); endObserver = nil }
        if let observer = failObserver { NotificationCenter.default.removeObserver(observer); failObserver = nil }
        player?.pause()

        guard let url = officialAppURL() else {
            window?.orderOut(nil)
            NSApp.terminate(nil)
            return
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.createsNewApplicationInstance = false
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            DispatchQueue.main.async {
                if let error = error {
                    self.window?.orderOut(nil)
                    let alert = NSAlert()
                    alert.messageText = "无法打开 ChatGPT"
                    alert.informativeText = error.localizedDescription
                    NSApp.activate(ignoringOtherApps: true)
                    alert.runModal()
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { NSApp.terminate(nil) }
            }
        }
        if let win = window {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.65
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                win.animator().alphaValue = 0
            }, completionHandler: { win.orderOut(nil) })
        }
        // Leave the desktop usable even if launch services does not answer.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { NSApp.terminate(nil) }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = Launcher()
app.delegate = delegate
app.run()
