// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import ApplicationServices

final class SKeyApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let keyboard = KeyboardInput()
    private lazy var dashboard = Dashboard { [weak self] in self?.requestPermission() }
    private var permissionRefresh: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(item("Cài đặt SKey…", action: #selector(showSettings), key: ","))
        for mode in [Mode.vietnamese, .english] {
            let entry = item(mode.title, action: #selector(selectMode(_:)))
            entry.tag = mode.rawValue
            menu.addItem(entry)
        }
        menu.addItem(.separator())
        menu.addItem(item("Thoát SKey", action: #selector(quit), key: "q"))
        statusItem.menu = menu

        keyboard.onToggle = { [weak self] mode in
            guard let self else { return }
            if mode == nil {
                self.updateKeyboardStatus()
                self.dashboard.openSettings(page: .shortcut)
            } else {
                self.syncMode(announce: true)
            }
        }
        keyboard.onStateChange = { [weak self] in self?.updateKeyboardStatus() }
        keyboard.start()
        syncMode(announce: false)
        updateKeyboardStatus()
        if CommandLine.arguments.contains("--show-settings") { showSettings() }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        keyboard.refreshTap()
        updateKeyboardStatus()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        keyboard.refreshTap()
        updateKeyboardStatus()
        for item in menu.items where item.action == #selector(selectMode(_:)) {
            item.state = item.tag == keyboard.mode.rawValue ? .on : .off
        }
    }

    private func item(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func apply(_ mode: Mode) {
        if mode == .vietnamese {
            keyboard.refreshTap()
            updateKeyboardStatus()
            guard keyboard.isReady, keyboard.keyboardLayoutActive else {
                dashboard.openSettings(page: .shortcut)
                return
            }
        }
        guard keyboard.mode != mode else { return }
        keyboard.mode = mode
        syncMode(announce: true)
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
        }
    }

    private func requestPermission() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) {
            if !CGPreflightPostEventAccess() { _ = CGRequestPostEventAccess() }
            if !CGPreflightListenEventAccess() { _ = CGRequestListenEventAccess() }
        }
        keyboard.refreshTap()
        updateKeyboardStatus()

        permissionRefresh?.invalidate()
        guard !keyboard.isReady else { return }
        var remaining = 45
        permissionRefresh = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            remaining -= 1
            self.keyboard.refreshTap()
            self.updateKeyboardStatus()
            if self.keyboard.isReady || remaining == 0 { timer.invalidate() }
        }
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        if let mode = Mode(rawValue: sender.tag) { apply(mode) }
    }

    @objc private func showSettings() {
        keyboard.refreshTap()
        updateKeyboardStatus()
        dashboard.openSettings()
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
