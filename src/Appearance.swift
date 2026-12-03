// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import SwiftUI

enum Mode: Int, CaseIterable {
    case english, vietnamese
    var glyph: String { self == .english ? "E" : "V" }
    var title: String { self == .english ? "Tiếng Anh" : "Tiếng Việt" }
    var iconKey: String { "icon." + glyph }
    func menuTitle(_ choice: MenuMark) -> String {
        guard choice == .language else { return glyph }
        return self == .english ? "EN" : "VI"
    }
}

struct RGB: Codable, Equatable {
    var red: Double
    var green: Double
    var blue: Double

    init(_ hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255,
                  green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }

    init(red: Double, green: Double, blue: Double) {
        self.red = Self.channel(red)
        self.green = Self.channel(green)
        self.blue = Self.channel(blue)
    }

    private static func channel(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 0
    }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: 1) }

    var foreground: Color {
        let channels = [red, green, blue].map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        let luminance = channels[0] * 0.2126 + channels[1] * 0.7152 + channels[2] * 0.0722
        return luminance > 0.179 ? .black : .white
    }

    var clamped: RGB { RGB(red: red, green: green, blue: blue) }
}

enum WindowAppearance: Int, Codable, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: return "Hệ thống"
        case .light: return "Sáng"
        case .dark: return "Tối"
        }
    }

    var native: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum HUDStyle: String, Codable, CaseIterable {
    case capsule, tile, banner

    var title: String {
        switch self {
        case .capsule: return "Viên nang"
        case .tile: return "Ô phím"
        case .banner: return "Thẻ ngang"
        }
    }

    var size: CGSize {
        switch self {
        case .capsule: return CGSize(width: 182, height: 50)
        case .tile: return CGSize(width: 80, height: 72)
        case .banner: return CGSize(width: 202, height: 66)
        }
    }

    var symbol: String {
        switch self {
        case .capsule: return "capsule"
        case .tile: return "square"
        case .banner: return "rectangle"
        }
    }
}

enum HUDPosition: String, Codable, CaseIterable {
    case top, center, bottom

    var title: String {
        switch self {
        case .top: return "Phía trên"
        case .center: return "Chính giữa"
        case .bottom: return "Phía dưới"
        }
    }

    func origin(size: CGSize, in frame: CGRect, margin: CGFloat) -> CGPoint {
        let middle = frame.midY - size.height / 2
        let y: CGFloat
        switch self {
        case .top: y = max(middle, frame.maxY - size.height - margin)
        case .center: y = middle
        case .bottom: y = min(middle, frame.minY + margin)
        }
        return CGPoint(x: frame.midX - size.width / 2, y: y)
    }
}

enum MenuMark: String, Codable, CaseIterable {
    case image, letter, language

    var title: String {
        switch self {
        case .image: return "Ảnh riêng"
        case .letter: return "V / E"
        case .language: return "VI / EN"
        }
    }
}

struct ThemePalette: Codable, Equatable {
    var accent: RGB
    var vietnamese: RGB
    var english: RGB

    var clamped: Self {
        Self(accent: accent.clamped, vietnamese: vietnamese.clamped, english: english.clamped)
    }
}

struct ThemePreset: Identifiable {
    let name: String
    let palette: ThemePalette
    var id: String { name }

    init(_ name: String, _ accent: UInt32, _ vietnamese: UInt32, _ english: UInt32) {
        self.name = name
        self.palette = ThemePalette(accent: RGB(accent), vietnamese: RGB(vietnamese), english: RGB(english))
    }

    static let all = [
        ThemePreset("Bạc hà", 0x167C65, 0x174C42, 0x243847),
        ThemePreset("Lam", 0x4266D4, 0x293E8D, 0x25486D),
        ThemePreset("Hổ phách", 0xB0572E, 0x6F3826, 0x3B3432),
        ThemePreset("Than chì", 0x646775, 0x353744, 0x20232D)
    ]
}

struct SavedPalette: Codable, Identifiable {
    let id: UUID
    let name: String
    let palette: ThemePalette
}

struct HUDOptions: Codable, Equatable {
    var enabled = true
    var style: HUDStyle = .capsule
    var position: HUDPosition = .center
    var scale = 1.0
    var duration = 0.9
    var fade = true
}

struct AppearanceSettings: Codable, Equatable {
    var window: WindowAppearance = .system
    var palette = ThemePreset.all[0].palette
    var hud = HUDOptions()
    var showHUDIcon = true
    var menuMark: MenuMark = .image
    var vietnameseLabel = ""
    var englishLabel = ""

    func background(_ mode: Mode) -> RGB { mode == .english ? palette.english : palette.vietnamese }

    func label(_ mode: Mode) -> String {
        let custom = mode == .english ? englishLabel : vietnameseLabel
        let trimmed = custom.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? mode.title : trimmed
    }

    static func load(_ defaults: UserDefaults) -> AppearanceSettings {
        if let data = defaults.data(forKey: AppearanceStore.key),
           var saved = try? JSONDecoder().decode(Self.self, from: data) {
            saved.palette = saved.palette.clamped
            saved.hud.scale = min(max(saved.hud.scale, 0.75), 1.5)
            saved.hud.duration = min(max(saved.hud.duration, 0.4), 3)
            return saved
        }
        var migrated = Self()
        migrated.window = WindowAppearance(rawValue: defaults.integer(forKey: "theme")) ?? .system
        if let values = defaults.array(forKey: "hudColor") as? [Double], values.count == 3,
           values.allSatisfy({ (0...1).contains($0) }) {
            let background = RGB(red: values[0], green: values[1], blue: values[2])
            migrated.palette.english = background
            migrated.palette.vietnamese = background
        }
        return migrated
    }
}

final class AppearanceStore: ObservableObject {
    static let key = "appearanceSettings"
    private static let palettesKey = "savedPalettes"
    private let defaults: UserDefaults
    var onChange: (() -> Void)?

    @Published var settings: AppearanceSettings {
        didSet {
            guard oldValue != settings else { return }
            if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Self.key) }
            onChange?()
        }
    }
    @Published private(set) var icons: [Mode: Data]
    @Published private(set) var savedPalettes: [SavedPalette] {
        didSet {
            if let data = try? JSONEncoder().encode(savedPalettes) { defaults.set(data, forKey: Self.palettesKey) }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.settings = AppearanceSettings.load(defaults)
        self.savedPalettes = defaults.data(forKey: Self.palettesKey).flatMap {
            try? JSONDecoder().decode([SavedPalette].self, from: $0)
        } ?? []
        self.icons = Dictionary(uniqueKeysWithValues: Mode.allCases.compactMap { mode in
            defaults.data(forKey: mode.iconKey).map { (mode, $0) }
        })
    }

    func savePalette(named name: String) {
        let title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
        guard !title.isEmpty else { return }
        savedPalettes.append(SavedPalette(id: UUID(), name: title, palette: settings.palette))
    }

    func removePalette(id: UUID) {
        savedPalettes.removeAll { $0.id == id }
    }

    private var decoded: [Mode: NSImage] = [:]

    func icon(_ mode: Mode) -> NSImage? {
        if let cached = decoded[mode] { return cached.copy() as? NSImage }
        guard let image = icons[mode].flatMap(NSImage.init(data:)) else { return nil }
        decoded[mode] = image
        return image.copy() as? NSImage
    }

    func setIcon(_ data: Data?, for mode: Mode) {
        defaults.set(data, forKey: mode.iconKey)
        decoded[mode] = nil
        icons[mode] = data
        onChange?()
    }
}

struct HUDBadge: View {
    let settings: AppearanceSettings
    let mode: Mode
    let icon: NSImage?
    var scale: CGFloat = 1

    var body: some View {
        let shape = settings.hud.style
        let color = settings.background(mode)
        Group {
            if shape == .tile {
                VStack(spacing: 3 * scale) {
                    mark(size: 30)
                    caption(size: 10)
                }
                .padding(.horizontal, 5 * scale)
            } else {
                HStack(spacing: 10 * scale) {
                    mark(size: shape == .banner ? 38 : 26)
                        .background(color.foreground.opacity(0.11), in: RoundedRectangle(cornerRadius: 8 * scale))
                    caption(size: 13)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12 * scale)
            }
        }
        .frame(width: shape.size.width * scale, height: shape.size.height * scale)
        .foregroundColor(color.foreground)
        .background(color.color, in: RoundedRectangle(cornerRadius: radius * scale, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(settings.label(mode))
    }

    private var radius: CGFloat {
        switch settings.hud.style {
        case .capsule: return 25
        case .tile: return 18
        case .banner: return 13
        }
    }

    private func mark(size: CGFloat) -> some View {
        Group {
            if settings.showHUDIcon, let icon {
                Image(nsImage: icon).resizable().scaledToFit().padding(3 * scale)
            } else {
                Text(mode.glyph).font(.system(size: size * 0.58 * scale, weight: .bold, design: .rounded))
            }
        }
        .frame(width: size * scale, height: size * scale)
    }

    private func caption(size: CGFloat) -> some View {
        Text(settings.label(mode))
            .font(.system(size: size * scale, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

final class HUD {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private var dismissal: Timer?
    private var generation = 0
    private var badge: NSHostingView<HUDBadge>?

    init() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }

    func hide() {
        generation += 1
        dismissal?.invalidate()
        panel.orderOut(nil)
    }

    func show(_ mode: Mode, using appearance: AppearanceStore) {
        let settings = appearance.settings
        guard settings.hud.enabled else { hide(); return }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }

        let scale = CGFloat(settings.hud.scale)
        let size = settings.hud.style.size
        let panelSize = CGSize(width: size.width * scale, height: size.height * scale)
        let position = settings.hud.position.origin(size: panelSize, in: screen.visibleFrame, margin: 40)
        let content = HUDBadge(settings: settings, mode: mode, icon: appearance.icon(mode), scale: scale)
        if let badge {
            badge.rootView = content
        } else {
            let view = NSHostingView(rootView: content)
            badge = view
            panel.contentView = view
        }
        panel.setFrame(CGRect(origin: position, size: panelSize), display: true)
        dismissal?.invalidate()
        generation += 1
        let current = generation
        // Stop a fade still running from the previous switch, or it would carry on and hide this one.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.animator().alphaValue = 1
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        let fade = settings.hud.fade && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        dismissal = Timer.scheduledTimer(withTimeInterval: settings.hud.duration, repeats: false) { [weak self] _ in
            guard let self, self.generation == current else { return }
            guard fade else { self.hide(); return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.16
                self.panel.animator().alphaValue = 0
            } completionHandler: { [weak self] in
                guard let self, self.generation == current else { return }
                self.hide()
            }
        }
    }
}
