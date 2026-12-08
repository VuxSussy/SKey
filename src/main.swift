// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import ApplicationServices
import os

private let diagnosticsLog = Logger(subsystem: "com.sussydev.skey", category: "keyboard")

final class SKeyApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let keyboard = KeyboardInput()
    private let input = InputPreferencesStore()
    private lazy var dashboard = Dashboard(
        input: input,
        requestTypingPermission: { [weak self] in self?.requestPermission() },
        repairTypingPermission: { [weak self] in self?.repairPermission() }
    )
    private var watchdog: Timer?
    /// Keeps macOS from napping SKey: a napped event tap answers late, and macOS then turns it off.
    private var typingActivity: NSObjectProtocol?
    private let blockerItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let blockerSeparator = NSMenuItem.separator()
    private var wasReady = false
    private var frontBundleID: String?
    private var observers: [NSObjectProtocol] = []
    private var diagnosticsMonitor: Any?
    private var diagnosticsEnd: DispatchWorkItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        typingActivity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Gõ tiếng Việt")
        let menu = NSMenu()
        menu.delegate = self
        blockerItem.isEnabled = false
        blockerItem.isHidden = true
        blockerSeparator.isHidden = true
        menu.addItem(blockerItem)
        menu.addItem(blockerSeparator)
        menu.addItem(item("Cài đặt SKey…", action: #selector(showSettings), key: ","))
        menu.addItem(.separator())
        for mode in [Mode.vietnamese, .english] {
            let entry = item(mode.title, action: #selector(selectMode(_:)))
            entry.tag = mode.rawValue
            menu.addItem(entry)
        }
        menu.addItem(.separator())
        menu.addItem(item("Chẩn đoán mất chữ (2 phút)", action: #selector(diagnoseTyping)))
        menu.addItem(item("Thoát SKey", action: #selector(quit), key: "q"))
        statusItem.menu = menu

        keyboard.configure(input.preferences)
        input.onChange = { [weak self] in
            guard let self else { return }
            self.keyboard.configure(self.input.preferences)
        }
        input.onRecordingChange = { [weak self] recording in self?.keyboard.shortcutSuspended = recording }
        keyboard.onToggle = { [weak self] mode in
            guard let self else { return }
            if let mode {
                self.modeChanged(to: mode, announce: true)
            } else {
                self.updateKeyboardStatus()
                self.dashboard.openSettings(page: .shortcut)
            }
        }
        keyboard.onStateChange = { [weak self] in self?.updateKeyboardStatus() }
        keyboard.start()

        let workspace = NSWorkspace.shared.notificationCenter
        frontBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        observers.append(workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                               object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.applicationActivated(app?.bundleIdentifier)
        })
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification,
                     NSWorkspace.screensDidWakeNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.recheckKeyboard()
            })
        }

        syncMode(announce: false)
        recheckKeyboard()
        startWatchdog()
        if CommandLine.arguments.contains("--diagnose") { diagnoseTyping() }
        if CommandLine.arguments.contains("--show-settings") {
            showSettings()
        } else if !AXIsProcessTrusted() {
            // Without the permission the shortcut cannot work, so say so instead of failing silently.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self, !AXIsProcessTrusted() else { return }
                self.dashboard.openSettings(page: .shortcut)
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        recheckKeyboard()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        recheckKeyboard()
        updateBlocker()
        for item in menu.items where item.action == #selector(selectMode(_:)) {
            guard let mode = Mode(rawValue: item.tag) else { continue }
            item.state = mode == keyboard.mode ? .on : .off
            item.image = dashboard.menuItemIcon(mode)
        }
    }

    private func item(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    /// The event tap can fail at login or after an update until macOS grants access, and it can stop
    /// getting keys while still listed as enabled; keep checking quietly and rebuild it when needed.
    private func startWatchdog() {
        watchdog?.invalidate()
        watchdog = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            if self.keyboard.isReady { self.keyboard.reviveIfStalled() }
            if !self.keyboard.isReady { self.recheckKeyboard() }
            self.updateBlocker()
        }
        watchdog?.tolerance = 0.5
    }

    /// Says in the status menu why Vietnamese typing cannot work right now (Secure Input, a second input method).
    private func updateBlocker() {
        let reason = keyboard.mode == .vietnamese ? KeyboardInput.typingBlocker() : nil
        if blockerItem.title != reason ?? "" { blockerItem.title = reason ?? "" }
        blockerItem.isHidden = reason == nil
        blockerSeparator.isHidden = reason == nil
        dashboard.typingBlocker = reason
    }

    private func recheckKeyboard() {
        keyboard.refreshTap()
        updateKeyboardStatus()
    }

    private func applicationActivated(_ bundleID: String?) {
        frontBundleID = bundleID
        defer { updateBlocker() }
        guard let bundleID else { return }
        let preferences = input.preferences
        var target: Mode?
        switch preferences.rule(for: bundleID)?.language {
        case .vietnamese: target = .vietnamese
        case .english: target = .english
        default: if preferences.rememberPerApp { target = input.rememberedMode(for: bundleID) }
        }
        if let target, target != keyboard.mode { apply(target, interactive: false) }
    }

    private func apply(_ mode: Mode, interactive: Bool = true) {
        if mode == .vietnamese {
            recheckKeyboard()
            guard keyboard.isReady, keyboard.keyboardLayoutActive else {
                if interactive { dashboard.openSettings(page: .shortcut) }
                return
            }
        }
        guard keyboard.mode != mode else { return }
        keyboard.mode = mode
        modeChanged(to: mode, announce: true)
    }

    private func modeChanged(to mode: Mode, announce: Bool) {
        input.lastMode = mode
        if input.preferences.rememberPerApp, let id = frontBundleID { input.remember(mode, for: id) }
        syncMode(announce: announce)
    }

    private func syncMode(announce: Bool) {
        dashboard.synchronize(mode: keyboard.mode, button: statusItem.button, announce: announce)
    }

    private func updateKeyboardStatus() {
        let ready = keyboard.isReady
        let layout = keyboard.keyboardLayoutActive
        dashboard.updateKeyboardStatus(ready: ready, trusted: AXIsProcessTrusted(), layoutActive: layout)
        if keyboard.mode == .vietnamese && (!ready || !layout) {
            keyboard.mode = .english
            syncMode(announce: true)
        } else if ready && !wasReady && layout && input.lastMode == .vietnamese && keyboard.mode == .english {
            // Typing just became possible: continue in the language used last time.
            keyboard.mode = .vietnamese
            syncMode(announce: false)
        }
        wasReady = ready
    }

    private func requestPermission() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) {
            if !CGPreflightPostEventAccess() { _ = CGRequestPostEventAccess() }
            if !CGPreflightListenEventAccess() { _ = CGRequestListenEventAccess() }
        }
        recheckKeyboard()
    }

    /// A rebuilt SKey keeps a stale Accessibility entry that looks enabled but no longer applies.
    /// Clearing SKey's own entry lets macOS ask again for this copy.
    private func repairPermission() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        for service in ["Accessibility"] {
            let reset = Process()
            reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            reset.arguments = ["reset", service, id]
            try? reset.run()
            reset.waitUntilExit()
        }
        requestPermission()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        if let mode = Mode(rawValue: sender.tag) { apply(mode) }
    }

    @objc private func showSettings() {
        recheckKeyboard()
        dashboard.openSettings()
    }

    /// Two minutes of timing logs from the event tap and from SKey's own test field; no key names or text.
    @objc private func diagnoseTyping() {
        let seconds = 120.0
        keyboard.startDiagnostics(seconds: seconds)
        if let diagnosticsMonitor { NSEvent.removeMonitor(diagnosticsMonitor) }
        var last: TimeInterval = 0
        diagnosticsMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { event in
            let generated = event.cgEvent?.getIntegerValueField(.eventSourceUserData) == KeyboardInput.generated
            let kind = event.keyCode == 51 ? "backspace" : event.keyCode == 49 ? "space"
                : event.characters?.first?.isLetter == true ? "letter" : "other"
            let gap = last == 0 ? 0 : (event.timestamp - last) * 1000
            last = event.timestamp
            let line = "app \(event.type == .keyDown ? "down" : "up") \(kind) +\(String(format: "%.1f", gap))ms src=\(generated ? "skey" : "hw")"
            diagnosticsLog.notice("\(line, privacy: .public)")
            return event
        }
        diagnosticsEnd?.cancel()
        let end = DispatchWorkItem { [weak self] in
            if let monitor = self?.diagnosticsMonitor { NSEvent.removeMonitor(monitor) }
            self?.diagnosticsMonitor = nil
            diagnosticsLog.notice("diagnostics ended")
        }
        diagnosticsEnd = end
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: end)
        dashboard.openSettings(page: .typing)
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

if CommandLine.arguments.contains("--self-test") {
    runSelfTests()
} else {
    let application = NSApplication.shared
    let delegate = SKeyApp()
    application.setActivationPolicy(.accessory)
    application.delegate = delegate
    application.run()
}
