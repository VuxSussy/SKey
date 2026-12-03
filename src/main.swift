// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import Carbon
import UniformTypeIdentifiers
import ImageIO

enum Mode: Int, CaseIterable {
    case english, vietnamese
    var glyph: String { self == .english ? "E" : "V" }
    var title: String { self == .english ? "Tiếng Anh" : "Tiếng Việt" }
    var iconKey: String { "icon." + glyph }
}

enum Sources {
    static let english = "com.apple.keylayout.ABC"
    static let vietnamese = "com.apple.inputmethod.VietnameseIM.VietnameseSimpleTelex"

    static func identifier(_ source: TISInputSource) -> String {
        guard let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return "" }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
    }

    static var mode: Mode {
        guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return .english }
        return identifier(current).hasPrefix("com.apple.inputmethod.Vietnamese") ? .vietnamese : .english
    }

    static func lookup(_ id: String, includingDisabled: Bool = true) -> TISInputSource? {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        let matches = TISCreateInputSourceList(filter, includingDisabled)?.takeRetainedValue() as? [TISInputSource]
        if let source = matches?.first { return source }
        let available = TISCreateInputSourceList(nil, includingDisabled)?.takeRetainedValue() as? [TISInputSource]
        return available?.first { identifier($0) == id }
    }

    static func select(_ mode: Mode) -> Bool {
        let id = mode == .english ? english : vietnamese
        if let enabled = lookup(id, includingDisabled: false) {
            return TISSelectInputSource(enabled) == noErr
        }
        guard let source = lookup(id), TISEnableInputSource(source) == noErr else { return false }
        return TISSelectInputSource(source) == noErr
    }
}

struct ModifierChord {
    private var armed = false
    private var cancelled = false

    mutating func update(_ type: CGEventType, flags: CGEventFlags) -> Bool {
        let modifiers = flags.intersection([.maskCommand, .maskShift, .maskControl, .maskAlternate, .maskSecondaryFn])
        if type == .keyDown {
            if !modifiers.isEmpty { cancelled = true }
            return false
        }
        if modifiers.isEmpty {
            let shouldToggle = armed && !cancelled
            self = ModifierChord()
            return shouldToggle
        }
        if !modifiers.intersection([.maskControl, .maskAlternate, .maskSecondaryFn]).isEmpty { cancelled = true }
        if modifiers == [.maskCommand, .maskShift] && !cancelled { armed = true }
        return false
    }
}

private let preferences = UserDefaults.standard

func customIcon(_ mode: Mode) -> NSImage? {
    preferences.data(forKey: mode.iconKey).flatMap(NSImage.init(data:))
}

func hudBackground() -> NSColor {
    let rgb = preferences.array(forKey: "hudColor") as? [Double]
    guard let rgb, rgb.count == 3, rgb.allSatisfy({ (0...1).contains($0) }) else {
        return NSColor(srgbRed: 0.10, green: 0.12, blue: 0.15, alpha: 1)
    }
    return NSColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
}

final class HUD {
    private let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 168, height: 54),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private var dismissal: Timer?

    init() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hasShadow = true
    }

    func show(_ mode: Mode) {
        let point = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main else { return }
        let backdrop = NSView(frame: NSRect(x: 0, y: 0, width: 168, height: 54))
        backdrop.wantsLayer = true
        let color = hudBackground()
        backdrop.layer?.backgroundColor = color.cgColor
        backdrop.layer?.cornerRadius = 15
        let foreground: NSColor = color.redComponent * 0.21 + color.greenComponent * 0.72 + color.blueComponent * 0.07 > 0.53
            ? .black : .white

        if let image = customIcon(mode) {
            let mark = NSImageView(frame: NSRect(x: 12, y: 13, width: 28, height: 28))
            mark.image = image
            mark.imageScaling = .scaleProportionallyUpOrDown
            backdrop.addSubview(mark)
        } else {
            let mark = NSTextField(labelWithString: mode.glyph)
            mark.frame = NSRect(x: 12, y: 16, width: 28, height: 22)
            mark.font = .monospacedSystemFont(ofSize: 18, weight: .semibold)
            mark.alignment = .center
            mark.textColor = foreground
            backdrop.addSubview(mark)
        }
        let caption = NSTextField(labelWithString: mode.title)
        caption.frame = NSRect(x: 48, y: 18, width: 108, height: 19)
        caption.font = .systemFont(ofSize: 14, weight: .medium)
        caption.textColor = foreground
        backdrop.addSubview(caption)
        panel.contentView = backdrop
        panel.setFrameOrigin(NSPoint(x: screen.frame.midX - 84, y: screen.frame.midY - 27))
        dismissal?.invalidate()
        panel.orderFrontRegardless()
        dismissal = Timer.scheduledTimer(withTimeInterval: 0.9, repeats: false) { [weak self] _ in
            self?.panel.orderOut(nil)
        }
    }
}

final class SKeyApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let hud = HUD()
    private var window: NSWindow?
    private var tap: CFMachPort?
    private var listener: CFRunLoopSource?
    private var sourceObserver: NSObjectProtocol?
    private var chord = ModifierChord()
    private var lastMode = Sources.mode
    private var permissionLabel: NSTextField?
    private var statusMessage: NSTextField?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        for mode in Mode.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(selectMode(_:)), keyEquivalent: "")
            item.tag = mode.rawValue
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        for (title, action) in [("Cài đặt SKey…", #selector(showSettings)), ("Thoát SKey", #selector(quit))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        status.menu = menu
        refreshMode()
        sourceObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, queue: .main
        ) { [weak self] _ in self?.refreshMode() }
        startShortcutIfAllowed()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        startShortcutIfAllowed()
        for item in menu.items.prefix(2) {
            item.state = item.tag == Sources.mode.rawValue ? .on : .off
        }
    }

    private func refreshMode() {
        let mode = Sources.mode
        if let button = status.button {
            if let icon = customIcon(mode) {
                let scale = 16 / max(icon.size.width, icon.size.height, 1)
                icon.size = NSSize(width: icon.size.width * scale, height: icon.size.height * scale)
                button.title = ""
                button.image = icon
            } else {
                button.image = nil
                button.title = mode.glyph
            }
            button.toolTip = "SKey · " + mode.title
            button.setAccessibilityLabel("SKey · " + mode.title)
        }
        if lastMode != mode { hud.show(mode) }
        lastMode = mode
    }

    private func apply(_ mode: Mode) {
        guard Sources.select(mode) else {
            showSettings()
            statusMessage?.stringValue = "Mở Cài đặt hệ thống → Bàn phím và thêm ABC hoặc Telex đơn giản."
            return
        }
        refreshMode()
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        if let mode = Mode(rawValue: sender.tag) { apply(mode) }
    }

    private func startShortcutIfAllowed() {
        guard tap == nil, CGPreflightListenEventAccess() else { return }
        let mask = (CGEventMask(1) << CGEventType.flagsChanged.rawValue) |
                   (CGEventMask(1) << CGEventType.keyDown.rawValue)
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                eventsOfInterest: mask, callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let app = Unmanaged<SKeyApp>.fromOpaque(context).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                app.chord = ModifierChord()
                if let tap = app.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            } else if app.chord.update(type, flags: event.flags) {
                DispatchQueue.main.async { app.apply(Sources.mode == .english ? .vietnamese : .english) }
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { return }
        listener = CFMachPortCreateRunLoopSource(nil, tap, 0)
        if let listener { CFRunLoopAddSource(CFRunLoopGetMain(), listener, .commonModes) }
        CGEvent.tapEnable(tap: tap, enable: true)
        permissionLabel?.stringValue = "Phím tắt ⌘⇧ đã sẵn sàng."
    }

    @objc private func enableShortcut() {
        _ = CGRequestListenEventAccess()
        startShortcutIfAllowed()
        if tap == nil {
            permissionLabel?.stringValue = "Bật SKey trong Giám sát đầu vào, rồi mở lại SKey."
        }
    }

    @objc private func showSettings() {
        if window == nil {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 398),
                                 styleMask: [.titled, .closable], backing: .buffered, defer: false)
            panel.title = "Cài đặt SKey"
            panel.isReleasedWhenClosed = false
            let title = NSTextField(labelWithString: "SKey")
            title.font = .systemFont(ofSize: 26, weight: .semibold)
            let mark = NSImageView(image: NSImage(named: "SussyDev") ?? NSApplication.shared.applicationIconImage)
            mark.imageScaling = .scaleProportionallyUpOrDown
            mark.widthAnchor.constraint(equalToConstant: 34).isActive = true
            mark.heightAnchor.constraint(equalToConstant: 34).isActive = true
            let heading = row([mark, title])
            let permission = NSTextField(labelWithString: tap != nil ? "Phím tắt ⌘⇧ đã sẵn sàng." :
                "Cấp quyền Giám sát đầu vào để dùng phím ⌘⇧.")
            permissionLabel = permission
            let message = NSTextField(wrappingLabelWithString: "")
            message.textColor = .secondaryLabelColor
            statusMessage = message

            let themes = NSPopUpButton()
            themes.addItems(withTitles: ["Theo hệ thống", "Sáng", "Tối"])
            let savedTheme = preferences.integer(forKey: "theme")
            themes.selectItem(at: (0...2).contains(savedTheme) ? savedTheme : 0)
            themes.target = self
            themes.action = #selector(changeTheme(_:))
            themes.setAccessibilityLabel("Chế độ màu")
            let color = NSColorWell()
            color.color = hudBackground()
            color.target = self
            color.action = #selector(changeHUDColor(_:))
            color.setAccessibilityLabel("Màu nền thông báo")
            color.widthAnchor.constraint(equalToConstant: 42).isActive = true
            color.heightAnchor.constraint(equalToConstant: 24).isActive = true

            let iconRows = Mode.allCases.map { mode in
                let name = NSTextField(labelWithString: mode.title)
                name.widthAnchor.constraint(equalToConstant: 80).isActive = true
                let choose = NSButton(title: "Chọn ảnh…", target: self, action: #selector(chooseIcon(_:)))
                let reset = NSButton(title: "Dùng mặc định", target: self, action: #selector(resetIcon(_:)))
                choose.tag = mode.rawValue
                reset.tag = mode.rawValue
                choose.setAccessibilityLabel("Chọn ảnh " + mode.title)
                reset.setAccessibilityLabel("Đặt lại ảnh " + mode.title)
                return row([name, choose, reset])
            }
            let views = [
                heading, section("Phím tắt và bàn phím"), permission,
                NSButton(title: "Bật phím tắt", target: self, action: #selector(enableShortcut)),
                section("Giao diện"),
                row([themes, NSTextField(labelWithString: "Nền thông báo"), color,
                     NSButton(title: "Xem thử", target: self, action: #selector(previewHUD))]),
                section("Biểu tượng V / E")
            ] + iconRows + [message]
            let content = NSStackView(views: views)
            content.orientation = .vertical
            content.alignment = .leading
            content.spacing = 11
            panel.contentView?.addSubview(content)
            content.translatesAutoresizingMaskIntoConstraints = false
            if let root = panel.contentView {
                NSLayoutConstraint.activate([
                    content.topAnchor.constraint(equalTo: root.topAnchor, constant: 22),
                    content.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
                    content.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -24)
                ])
            }
            window = panel
            changeTheme(themes)
            panel.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        startShortcutIfAllowed()
    }

    private func row(_ views: [NSView]) -> NSStackView {
        let row = NSStackView(views: views)
        row.spacing = 9
        row.alignment = .centerY
        return row
    }

    private func section(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        return label
    }

    @objc private func changeTheme(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        preferences.set(index, forKey: "theme")
        window?.appearance = index == 0 ? nil : NSAppearance(named: index == 1 ? .aqua : .darkAqua)
    }

    @objc private func changeHUDColor(_ sender: NSColorWell) {
        guard let rgb = sender.color.usingColorSpace(.sRGB) else { return }
        preferences.set([rgb.redComponent, rgb.greenComponent, rgb.blueComponent], forKey: "hudColor")
    }

    @objc private func chooseIcon(_ sender: NSButton) {
        guard let mode = Mode(rawValue: sender.tag), let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .gif]
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url,
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: 64
                  ] as CFDictionary),
                  let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
            preferences.set(png, forKey: mode.iconKey)
            self?.refreshMode()
        }
    }

    @objc private func resetIcon(_ sender: NSButton) {
        guard let mode = Mode(rawValue: sender.tag) else { return }
        preferences.removeObject(forKey: mode.iconKey)
        refreshMode()
    }

    @objc private func previewHUD() { hud.show(Sources.mode) }
    @objc private func quit() { NSApp.terminate(nil) }
}

if CommandLine.arguments.contains("--self-test") {
    _ = NSApplication.shared
    var chord = ModifierChord()
    precondition(!chord.update(.flagsChanged, flags: .maskCommand))
    precondition(!chord.update(.flagsChanged, flags: [.maskCommand, .maskShift]))
    precondition(!chord.update(.flagsChanged, flags: .maskShift))
    precondition(chord.update(.flagsChanged, flags: []))
    precondition(!chord.update(.flagsChanged, flags: []))
    precondition(!chord.update(.flagsChanged, flags: [.maskCommand, .maskShift]))
    precondition(!chord.update(.keyDown, flags: [.maskCommand, .maskShift]))
    precondition(!chord.update(.flagsChanged, flags: []))
    print("Shortcut state checks passed.")
    print("ABC available: \(Sources.lookup(Sources.english) != nil)")
    print("Simple Telex available: \(Sources.lookup(Sources.vietnamese) != nil)")
} else {
    let application = NSApplication.shared
    let delegate = SKeyApp()
    application.setActivationPolicy(.accessory)
    application.delegate = delegate
    application.run()
}
