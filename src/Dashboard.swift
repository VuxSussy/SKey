// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

final class Dashboard {
    private let hud = HUD()
    private let appearance = AppearanceStore()
    private let status = SettingsStatus()
    private var window: NSWindow?
    private weak var menuButton: NSStatusBarButton?
    private let requestTypingPermission: () -> Void

    init(requestTypingPermission: @escaping () -> Void) {
        self.requestTypingPermission = requestTypingPermission
        appearance.onChange = { [weak self] in self?.appearanceChanged() }
    }

    func synchronize(mode: Mode, button: NSStatusBarButton?, announce: Bool) {
        menuButton = button
        status.mode = mode
        updateMenuButton()
        if announce { hud.show(mode, using: appearance) }
    }

    private func updateMenuButton() {
        guard let button = menuButton else { return }
        let mode = status.mode
        let style = appearance.settings.menuMark
        if style == .image, let icon = appearance.icon(mode) {
            let scale = 16 / max(icon.size.width, icon.size.height, 1)
            icon.size = NSSize(width: icon.size.width * scale, height: icon.size.height * scale)
            button.title = ""
            button.image = icon
        } else {
            button.image = nil
            button.title = mode.menuTitle(style)
        }
        button.toolTip = "SKey · " + mode.title
        button.setAccessibilityLabel("SKey · " + mode.title)
    }

    private func appearanceChanged() {
        let newAppearance = appearance.settings.window.native
        if window?.appearance?.name != newAppearance?.name { window?.appearance = newAppearance }
        updateMenuButton()
        if !appearance.settings.hud.enabled { hud.hide() }
    }

    func updateKeyboardStatus(ready: Bool, trusted: Bool, layoutActive: Bool) {
        if status.shortcutReady != ready { status.shortcutReady = ready }
        if status.permissionGranted != trusted { status.permissionGranted = trusted }
        if status.layoutActive != layoutActive { status.layoutActive = layoutActive }
    }

    func openSettings(page: SettingsPage? = nil) {
        if let page { status.page = page }
        if window == nil {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 882, height: 560),
                                 styleMask: [.titled, .closable, .resizable, .miniaturizable],
                                 backing: .buffered, defer: false)
            panel.title = "Cài đặt SKey"
            panel.identifier = NSUserInterfaceItemIdentifier("SKeyDashboard")
            panel.isReleasedWhenClosed = false
            panel.contentMinSize = NSSize(width: 790, height: 460)
            panel.appearance = appearance.settings.window.native
            let container = NSView(frame: panel.contentView?.bounds ?? .zero)
            let hosting = NSHostingView(rootView: SettingsView(
                appearance: appearance, status: status,
                previewHUD: { [weak self] mode in
                    guard let self else { return }
                    self.hud.show(mode, using: self.appearance)
                },
                chooseIcon: { [weak self] mode in self?.chooseIcon(mode) },
                enableShortcut: requestTypingPermission
            ))
            if #available(macOS 13, *) { hosting.sizingOptions = [] }
            hosting.frame = container.bounds
            hosting.autoresizingMask = [.width, .height]
            container.addSubview(hosting)
            panel.contentView = container
            window = panel
            panel.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
    }

    private func chooseIcon(_ mode: Mode) {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .gif]
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: 128
                  ] as CFDictionary),
                  let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                self.status.error = "Không mở được ảnh. Hãy chọn một ảnh PNG, JPEG, TIFF hoặc GIF khác."
                return
            }
            self.status.error = nil
            self.appearance.setIcon(png, for: mode)
        }
    }

}
