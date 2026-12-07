// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

final class Dashboard {
    private static let appliedIconKey = "appliedAppIcon"
    private let hud = HUD()
    let appearance = AppearanceStore()
    private let status = SettingsStatus()
    private let input: InputPreferencesStore
    private var window: NSWindow?
    private var designerWindow: NSWindow?
    private var designerObserver: NSObjectProtocol?
    private weak var menuButton: NSStatusBarButton?
    private let requestTypingPermission: () -> Void
    private let repairTypingPermission: () -> Void
    /// Called when anything shown in the status menu changes.
    var onMenuChange: (() -> Void)?
    /// Why typing is blocked right now, shown under the menu bar mark's tooltip.
    var typingBlocker: String? {
        didSet { if oldValue != typingBlocker { updateMenuButton() } }
    }

    init(input: InputPreferencesStore, requestTypingPermission: @escaping () -> Void,
         repairTypingPermission: @escaping () -> Void) {
        self.input = input
        self.requestTypingPermission = requestTypingPermission
        self.repairTypingPermission = repairTypingPermission
        appearance.onChange = { [weak self] in self?.appearanceChanged() }
        applyAppIcon()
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
        let settings = appearance.settings
        if settings.usesMenuImage, let icon = sized(appearance.icon(mode), to: 16) {
            button.image = icon
            button.imagePosition = settings.menuMark == .imageAndText ? .imageLeading : .imageOnly
            button.title = settings.menuMark == .imageAndText ? settings.menuText(mode) : ""
        } else {
            button.image = nil
            button.title = settings.menuTitle(mode)
        }
        button.toolTip = "SKey · " + mode.title + (typingBlocker.map { "\n" + $0 } ?? "")
        button.setAccessibilityLabel("SKey · " + mode.title)
    }

    /// The language image for status menu items, or nil when that language has none.
    func menuItemIcon(_ mode: Mode) -> NSImage? { sized(appearance.icon(mode), to: 16) }

    private func sized(_ image: NSImage?, to side: CGFloat) -> NSImage? {
        guard let image else { return nil }
        let scale = side / max(image.size.width, image.size.height, 1)
        image.size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        return image
    }

    private func appearanceChanged() {
        let newAppearance = appearance.settings.window.native
        if window?.appearance?.name != newAppearance?.name { window?.appearance = newAppearance }
        updateMenuButton()
        hud.refresh(using: appearance)
        applyAppIcon()
        onMenuChange?()
    }

    /// Uses the chosen image inside SKey and, when the app bundle is writable, as its Finder icon.
    private func applyAppIcon() {
        let image = appearance.appIconImage
        NSApp.applicationIconImage = image
        let signature = appearance.appIconSignature
        let defaults = UserDefaults.standard
        let path = Bundle.main.bundlePath
        // A reinstalled bundle loses the Finder icon even though the setting did not change.
        let hasCustomIcon = FileManager.default.fileExists(atPath: path + "/Icon\r")
        let current = defaults.string(forKey: Self.appliedIconKey) == signature && hasCustomIcon == (image != nil)
        guard path.hasSuffix(".app"), !current else { return }
        if image == nil && !hasCustomIcon {
            // Nothing to remove: leave the bundle untouched.
            defaults.set(signature, forKey: Self.appliedIconKey)
            return
        }
        guard FileManager.default.isWritableFile(atPath: path) else { return }
        if NSWorkspace.shared.setIcon(image, forFile: path, options: []) {
            defaults.set(signature, forKey: Self.appliedIconKey)
        }
    }

    func updateKeyboardStatus(ready: Bool, trusted: Bool, layoutActive: Bool) {
        if status.shortcutReady != ready { status.shortcutReady = ready }
        if status.permissionGranted != trusted { status.permissionGranted = trusted }
        if status.layoutActive != layoutActive { status.layoutActive = layoutActive }
    }

    func openSettings(page: SettingsPage? = nil) {
        if let page { status.page = page }
        if window == nil {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
                                 styleMask: [.titled, .closable, .resizable, .miniaturizable],
                                 backing: .buffered, defer: false)
            panel.title = "Cài đặt SKey"
            panel.identifier = NSUserInterfaceItemIdentifier("SKeyDashboard")
            panel.isReleasedWhenClosed = false
            panel.contentMinSize = NSSize(width: 800, height: 500)
            panel.appearance = appearance.settings.window.native
            let container = NSView(frame: panel.contentView?.bounds ?? .zero)
            let hosting = NSHostingView(rootView: SettingsView(
                appearance: appearance, input: input, status: status,
                previewHUD: { [weak self] mode in
                    guard let self else { return }
                    self.hud.show(mode, using: self.appearance)
                },
                chooseIcon: { [weak self] mode, destination in self?.chooseIcon(mode, destination: destination) },
                chooseAppIcon: { [weak self] in self?.chooseAppIcon() },
                chooseEffectFile: { [weak self] asset in self?.chooseEffectFile(asset) },
                addApp: { [weak self] in self?.chooseApp() },
                enableShortcut: requestTypingPermission,
                repairPermission: repairTypingPermission,
                openDesigner: { [weak self] id in self?.openDesigner(id) },
                importDesign: { [weak self] in self?.importDesign() },
                exportDesign: { [weak self] id in self?.exportDesign(id) }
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

    private func chooseIcon(_ mode: Mode, destination: IconDestination) {
        chooseImage { [weak self] png in
            guard let self else { return }
            self.appearance.setIcon(png, for: mode, destination: destination)
            // A language image is meant for the menu bar too, so stop showing only text there.
            if destination == .menu, !self.appearance.settings.usesMenuImage {
                self.appearance.settings.menuMark = .image
            }
        }
    }

    private func chooseAppIcon() {
        chooseImage { [weak self] png in
            guard let self else { return }
            self.appearance.setAppIcon(png)
            self.appearance.settings.icons.appIcon = .custom
        }
    }

    /// A GIF to play behind the notification, or a short sound to play with it.
    private func chooseEffectFile(_ asset: EffectAsset) {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = asset == .animation ? [.gif] : [.audio]
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            guard let data = try? Data(contentsOf: url), data.count <= asset.maxBytes else {
                self.status.error = asset == .animation ? "Ảnh GIF phải nhỏ hơn 3 MB." : "Tệp âm thanh phải nhỏ hơn 1,5 MB."
                return
            }
            switch asset {
            case .animation:
                guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
                      NSImage(data: data) != nil else {
                    self.status.error = "Không mở được ảnh GIF này. Hãy chọn ảnh khác."
                    return
                }
                self.status.error = nil
                self.appearance.setEffectAnimation(data)
            case .sound:
                guard let sound = NSSound(data: data), sound.duration > 0, sound.duration <= 6 else {
                    self.status.error = "Không phát được tệp này. Hãy chọn âm thanh MP3, M4A, WAV hoặc AIFF dài tối đa 6 giây."
                    return
                }
                self.status.error = nil
                self.appearance.setEffectSound(data)
                self.appearance.settings.hud.effect.sound = .custom
                EffectSoundPlayer.shared.play(self.appearance.settings.hud.effect, custom: data)
            }
        }
    }

    // MARK: Drawn notifications

    private static let designFileType = UTType(filenameExtension: "skeyhud", conformingTo: .json) ?? .json

    /// Opens the designer on one drawn notification. Pictures no design uses are dropped when it closes.
    func openDesigner(_ id: UUID) {
        guard let design = appearance.design(id) else { return }
        let view = HUDDesigner(
            appearance: appearance, design: design,
            preview: { [weak self] mode, design in
                guard let self else { return }
                self.hud.show(mode, using: self.appearance, design: design)
            },
            chooseImage: { [weak self] completion in
                guard let self, let window = self.designerWindow else { return }
                self.chooseImage(in: window, completion)
            })
        let hosting = NSHostingView(rootView: view.id(id))
        if #available(macOS 13, *) { hosting.sizingOptions = [] }
        if designerWindow == nil {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 660),
                                 styleMask: [.titled, .closable, .resizable, .miniaturizable],
                                 backing: .buffered, defer: false)
            panel.identifier = NSUserInterfaceItemIdentifier("SKeyDesigner")
            panel.isReleasedWhenClosed = false
            panel.contentMinSize = NSSize(width: 880, height: 560)
            panel.center()
            designerObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: panel, queue: .main
            ) { [weak self] _ in self?.appearance.pruneDesignImages() }
            designerWindow = panel
        }
        designerWindow?.appearance = appearance.settings.window.native
        designerWindow?.title = "Thiết kế thông báo"
        designerWindow?.contentView = hosting
        NSApp.activate(ignoringOtherApps: true)
        designerWindow?.makeKeyAndOrderFront(nil)
    }

    private func exportDesign(_ id: UUID) {
        guard let window, let design = appearance.design(id), let data = appearance.exportDesign(id) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Self.designFileType]
        panel.nameFieldStringValue = design.name
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                self?.status.error = "Không lưu được mẫu thông báo. Hãy chọn thư mục khác."
            }
        }
    }

    private func importDesign() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.designFileType, .json]
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= 20_000_000, let data = try? Data(contentsOf: url) else {
                self.status.error = "Không mở được tệp này."
                return
            }
            do {
                let id = try self.appearance.importDesign(data)
                self.status.error = nil
                self.status.focusedDesign = id
            } catch AppearanceStore.DesignImportError.full {
                self.status.error = "Đã đủ \(HUDDesignLibrary.maxDesigns) mẫu. Hãy xoá bớt một mẫu rồi nhập lại."
            } catch {
                self.status.error = "Tệp này không phải mẫu thông báo của SKey."
            }
        }
    }

    private func chooseImage(_ completion: @escaping (Data) -> Void) {
        guard let window else { return }
        chooseImage(in: window, completion)
    }

    private func chooseImage(in window: NSWindow, _ completion: @escaping (Data) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .gif, .heic, .icns]
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                      kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true,
                      kCGImageSourceThumbnailMaxPixelSize: 512
                  ] as CFDictionary),
                  let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                self.status.error = "Không mở được ảnh. Hãy chọn một ảnh PNG, JPEG, TIFF, HEIC hoặc GIF khác."
                return
            }
            self.status.error = nil
            completion(png)
        }
    }

    private func chooseApp() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self else { return }
            for url in panel.urls {
                guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { continue }
                self.input.addRule(bundleID: id, name: FileManager.default.displayName(atPath: url.path)
                    .replacingOccurrences(of: ".app", with: ""))
            }
        }
    }
}
