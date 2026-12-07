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
    case capsule, tile, banner, custom

    var title: String {
        switch self {
        case .capsule: return "Viên nang"
        case .tile: return "Ô phím"
        case .banner: return "Thẻ ngang"
        case .custom: return "Tự thiết kế"
        }
    }

    var size: CGSize {
        switch self {
        case .capsule: return CGSize(width: 182, height: 50)
        case .tile: return CGSize(width: 80, height: 72)
        case .banner: return CGSize(width: 202, height: 66)
        case .custom: return CGSize(width: 200, height: 64)
        }
    }

    var symbol: String {
        switch self {
        case .capsule: return "capsule"
        case .tile: return "square"
        case .banner: return "rectangle"
        case .custom: return "paintbrush.pointed"
        }
    }
}

enum HUDPosition: String, Codable, CaseIterable {
    case topLeft, top, topRight, left, center, right, bottomLeft, bottom, bottomRight

    var title: String {
        switch self {
        case .topLeft: return "Trên trái"
        case .top: return "Phía trên"
        case .topRight: return "Trên phải"
        case .left: return "Bên trái"
        case .center: return "Chính giữa"
        case .right: return "Bên phải"
        case .bottomLeft: return "Dưới trái"
        case .bottom: return "Phía dưới"
        case .bottomRight: return "Dưới phải"
        }
    }

    var symbol: String {
        switch self {
        case .topLeft: return "arrow.up.left"
        case .top: return "arrow.up"
        case .topRight: return "arrow.up.right"
        case .left: return "arrow.left"
        case .center: return "circle.fill"
        case .right: return "arrow.right"
        case .bottomLeft: return "arrow.down.left"
        case .bottom: return "arrow.down"
        case .bottomRight: return "arrow.down.right"
        }
    }

    func origin(size: CGSize, in frame: CGRect, margin: CGFloat) -> CGPoint {
        let middleX = frame.midX - size.width / 2
        let middleY = frame.midY - size.height / 2
        let x: CGFloat
        let y: CGFloat
        switch self {
        case .topLeft, .left, .bottomLeft: x = min(middleX, frame.minX + margin)
        case .topRight, .right, .bottomRight: x = max(middleX, frame.maxX - size.width - margin)
        default: x = middleX
        }
        switch self {
        case .topLeft, .top, .topRight: y = max(middleY, frame.maxY - size.height - margin)
        case .bottomLeft, .bottom, .bottomRight: y = min(middleY, frame.minY + margin)
        default: y = middleY
        }
        return CGPoint(x: x, y: y)
    }
}

enum HUDContent: String, Codable, CaseIterable {
    case both, icon, label

    var title: String {
        switch self {
        case .both: return "Ảnh và chữ"
        case .icon: return "Chỉ biểu tượng"
        case .label: return "Chỉ chữ"
        }
    }
}

enum HUDScreen: String, Codable, CaseIterable {
    case pointer, primary
    var title: String { self == .pointer ? "Theo con trỏ" : "Màn hình chính" }
}

enum DashboardDensity: String, Codable, CaseIterable {
    case compact, standard, spacious

    var title: String {
        switch self {
        case .compact: return "Gọn"
        case .standard: return "Chuẩn"
        case .spacious: return "Rộng"
        }
    }

    var sidebarWidth: CGFloat {
        switch self {
        case .compact: return 148
        case .standard: return 170
        case .spacious: return 184
        }
    }

    var previewWidth: CGFloat {
        switch self {
        case .compact: return 226
        case .standard: return 254
        case .spacious: return 266
        }
    }

    var editorInset: CGFloat {
        switch self {
        case .compact: return 20
        case .standard: return 27
        case .spacious: return 31
        }
    }
}

enum IconDestination: String, CaseIterable {
    case menu, notification

    var title: String { self == .menu ? "Thanh menu" : "Thông báo" }

    func key(_ mode: Mode) -> String {
        self == .menu ? mode.iconKey : "hud." + mode.iconKey
    }
}

enum MenuMark: String, Codable, CaseIterable {
    case image, imageAndText, letter, language

    var title: String {
        switch self {
        case .image: return "Ảnh"
        case .imageAndText: return "Ảnh + chữ"
        case .letter: return "V / E"
        case .language: return "Chữ"
        }
    }
}

enum AppIconChoice: String, Codable, CaseIterable {
    case standard, vietnamese, english, custom

    var title: String {
        switch self {
        case .standard: return "Mặc định"
        case .vietnamese: return "Ảnh tiếng Việt"
        case .english: return "Ảnh tiếng Anh"
        case .custom: return "Ảnh riêng"
        }
    }
}

/// Where each language image is used. One image per language is shared everywhere unless split.
struct IconPreferences: Codable, Equatable {
    var separateNotification = false
    var appIcon: AppIconChoice = .standard
    var menuVietnamese = "VI"
    var menuEnglish = "EN"
}

extension IconPreferences {
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        let base = IconPreferences()
        separateNotification = (try? saved.decodeIfPresent(Bool.self, forKey: .separateNotification)) ?? base.separateNotification
        appIcon = (try? saved.decodeIfPresent(AppIconChoice.self, forKey: .appIcon)) ?? base.appIcon
        menuVietnamese = (try? saved.decodeIfPresent(String.self, forKey: .menuVietnamese)) ?? base.menuVietnamese
        menuEnglish = (try? saved.decodeIfPresent(String.self, forKey: .menuEnglish)) ?? base.menuEnglish
    }
}

enum HUDFont: String, Codable, CaseIterable {
    case standard, rounded, serif, monospaced

    var title: String {
        switch self {
        case .standard: return "Mặc định"
        case .rounded: return "Tròn"
        case .serif: return "Có chân"
        case .monospaced: return "Đơn cách"
        }
    }

    var design: Font.Design {
        switch self {
        case .standard: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        case .monospaced: return .monospaced
        }
    }
}

enum HUDWeight: String, Codable, CaseIterable {
    case regular, medium, semibold, bold, heavy

    var title: String {
        switch self {
        case .regular: return "Thường"
        case .medium: return "Vừa"
        case .semibold: return "Đậm vừa"
        case .bold: return "Đậm"
        case .heavy: return "Rất đậm"
        }
    }

    var weight: Font.Weight {
        switch self {
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        }
    }
}

enum HUDTextColor: String, Codable, CaseIterable {
    case automatic, white, black, custom

    var title: String {
        switch self {
        case .automatic: return "Tự động"
        case .white: return "Trắng"
        case .black: return "Đen"
        case .custom: return "Tùy chỉnh"
        }
    }
}

struct HUDTypography: Codable, Equatable {
    var font: HUDFont = .standard
    var weight: HUDWeight = .semibold
    var textColor: HUDTextColor = .automatic
    var customText = RGB(0xFFFFFF)
    var opacity = 1.0
    var shadow = true
}

extension HUDTypography {
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        let base = HUDTypography()
        font = (try? saved.decodeIfPresent(HUDFont.self, forKey: .font)) ?? base.font
        weight = (try? saved.decodeIfPresent(HUDWeight.self, forKey: .weight)) ?? base.weight
        textColor = (try? saved.decodeIfPresent(HUDTextColor.self, forKey: .textColor)) ?? base.textColor
        customText = ((try? saved.decodeIfPresent(RGB.self, forKey: .customText)) ?? base.customText).clamped
        opacity = min(max((try? saved.decodeIfPresent(Double.self, forKey: .opacity)) ?? base.opacity, 0.4), 1)
        shadow = (try? saved.decodeIfPresent(Bool.self, forKey: .shadow)) ?? base.shadow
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

struct HUDPresentation: Codable, Equatable {
    var content: HUDContent = .both
    var screen: HUDScreen = .pointer
    var edgeMargin = 40.0
    var iconScale = 1.0
    var cornerScale = 1.0

    mutating func normalize() {
        edgeMargin = min(max(edgeMargin, 0), 120)
        iconScale = min(max(iconScale, 0.7), 1.3)
        cornerScale = min(max(cornerScale, 0), 1.5)
    }
}

struct HUDOptions: Codable, Equatable {
    var enabled = true
    var style: HUDStyle = .capsule
    var position: HUDPosition = .center
    var scale = 1.0
    var duration = 0.9
    var fade = true
    private var custom: HUDPresentation?
    private var type: HUDTypography?
    private var fx: HUDEffect?
    private var library: HUDDesignLibrary?

    /// Notifications the user drew, used when the style is "Tự thiết kế".
    var designs: HUDDesignLibrary {
        get { library ?? HUDDesignLibrary() }
        set { library = newValue.designs.isEmpty ? nil : newValue }
    }

    func design(for mode: Mode) -> HUDDesign? { designs.design(for: mode) }

    var effect: HUDEffect {
        get { fx ?? HUDEffect() }
        set { fx = newValue == HUDEffect() ? nil : newValue }
    }

    var typography: HUDTypography {
        get { type ?? HUDTypography() }
        set { type = newValue == HUDTypography() ? nil : newValue }
    }

    var presentation: HUDPresentation {
        get { custom ?? HUDPresentation() }
        set { custom = newValue == HUDPresentation() ? nil : newValue }
    }

    var badgeSize: CGSize {
        guard presentation.content == .icon else { return style.size }
        return CGSize(width: style.size.height, height: style.size.height)
    }

    mutating func normalize() {
        scale = min(max(scale, 0.65), 1.75)
        duration = min(max(duration, 0.4), 3)
        var options = presentation
        options.normalize()
        presentation = options
        var entrance = effect
        entrance.normalize()
        effect = entrance
        var drawn = designs
        drawn.normalize()
        designs = drawn
        if style == .custom && drawn.designs.isEmpty { style = .capsule }
    }
}

struct AppearanceSettings: Codable, Equatable {
    var window: WindowAppearance = .system
    var palette = ThemePreset.all[0].palette
    var hud = HUDOptions()
    var showHUDIcon = true
    var menuMark: MenuMark = .image
    var vietnameseLabel = ""
    var englishLabel = ""
    private var customDensity: DashboardDensity?
    private var iconOptions: IconPreferences?

    var icons: IconPreferences {
        get { iconOptions ?? IconPreferences() }
        set { iconOptions = newValue == IconPreferences() ? nil : newValue }
    }

    func menuText(_ mode: Mode) -> String {
        let custom = (mode == .english ? icons.menuEnglish : icons.menuVietnamese)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? (mode == .english ? "EN" : "VI") : String(custom.prefix(6))
    }

    func menuTitle(_ mode: Mode) -> String {
        switch menuMark {
        case .letter: return mode.glyph
        case .language, .imageAndText: return menuText(mode)
        case .image: return mode.glyph
        }
    }

    var usesMenuImage: Bool { menuMark == .image || menuMark == .imageAndText }

    var density: DashboardDensity {
        get { customDensity ?? .standard }
        set { customDensity = newValue == .standard ? nil : newValue }
    }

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
            saved.hud.normalize()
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
    @Published private var iconAssets: [String: Data]
    private(set) var iconRevision = 0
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
        let keys = IconDestination.allCases.flatMap { destination in Mode.allCases.map { destination.key($0) } } +
            [Self.appIconKey, Self.effectAnimationKey, Self.effectSoundKey]
        self.iconAssets = Dictionary(uniqueKeysWithValues: keys.compactMap { key in
            defaults.data(forKey: key).map { (key, $0) }
        })
        self.designImageData = defaults.dictionary(forKey: Self.designImagesKey)?
            .compactMapValues { $0 as? Data } ?? [:]
        pruneDesignImages()
    }

    func savePalette(named name: String) {
        let title = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
        guard !title.isEmpty else { return }
        savedPalettes.append(SavedPalette(id: UUID(), name: title, palette: settings.palette))
    }

    func removePalette(id: UUID) {
        savedPalettes.removeAll { $0.id == id }
    }

    private var decoded: [String: NSImage] = [:]

    private static let appIconKey = "app.icon"

    func hasIcon(_ mode: Mode, for destination: IconDestination) -> Bool {
        iconAssets[destination.key(mode)] != nil
    }

    /// The shared image is used everywhere. The notification override only counts when the user split them.
    private func resolvedKey(_ mode: Mode, for destination: IconDestination) -> String? {
        let shared = IconDestination.menu.key(mode)
        let notification = IconDestination.notification.key(mode)
        if destination == .notification, settings.icons.separateNotification, iconAssets[notification] != nil {
            return notification
        }
        // An image picked under the old "notification" tab still counts as the language image.
        if iconAssets[shared] != nil { return shared }
        return iconAssets[notification] != nil ? notification : nil
    }

    private func image(forKey key: String?) -> NSImage? {
        guard let key else { return nil }
        if let cached = decoded[key] { return cached.copy() as? NSImage }
        guard let image = iconAssets[key].flatMap(NSImage.init(data:)) else { return nil }
        decoded[key] = image
        return image.copy() as? NSImage
    }

    func icon(_ mode: Mode, for destination: IconDestination = .menu) -> NSImage? {
        image(forKey: resolvedKey(mode, for: destination))
    }

    func hasAnyIcon(_ mode: Mode) -> Bool { resolvedKey(mode, for: .menu) != nil }

    func setIcon(_ data: Data?, for mode: Mode, destination: IconDestination = .menu) {
        var keys = [destination.key(mode)]
        // Removing the shared image must not let an old notification image take its place.
        if data == nil, destination == .menu, !settings.icons.separateNotification {
            keys.append(IconDestination.notification.key(mode))
        }
        store(data, keys: keys)
    }

    var customAppIcon: NSImage? { image(forKey: iconAssets[Self.appIconKey] == nil ? nil : Self.appIconKey) }

    func setAppIcon(_ data: Data?) { store(data, keys: [Self.appIconKey]) }

    private static let effectAnimationKey = "hud.effect.animation"
    private static let effectSoundKey = "hud.effect.sound"

    /// A GIF the user chose to play behind the notification.
    var effectAnimation: Data? { iconAssets[Self.effectAnimationKey] }
    var effectSound: Data? { iconAssets[Self.effectSoundKey] }
    func setEffectAnimation(_ data: Data?) { store(data, keys: [Self.effectAnimationKey]) }
    func setEffectSound(_ data: Data?) { store(data, keys: [Self.effectSoundKey]) }

    /// The notification plays the user's GIF behind it.
    var hasEffect: Bool { effectAnimation != nil }

    func stage(_ mode: Mode, scale: CGFloat, start: Date, motion: Bool, design trial: HUDDesign? = nil) -> HUDStage {
        let size = badgeSize(mode, design: trial)
        return HUDStage(badge: badge(mode, scale: scale, design: trial), animation: motion ? effectAnimation : nil, start: start,
                        scale: scale, badgeSize: CGSize(width: size.width * scale, height: size.height * scale),
                        shadow: settings.hud.typography.shadow)
    }

    private func store(_ data: Data?, keys: [String]) {
        guard keys.contains(where: { iconAssets[$0] != data }) else { return }
        for key in keys {
            defaults.set(data, forKey: key)
            decoded[key] = nil
            iconAssets[key] = data
        }
        iconRevision &+= 1
        onChange?()
    }

    /// The image SKey shows as its own icon, or nil for the bundled icon.
    var appIconImage: NSImage? {
        switch settings.icons.appIcon {
        case .standard: return nil
        case .vietnamese: return icon(.vietnamese)
        case .english: return icon(.english)
        case .custom: return customAppIcon
        }
    }

    /// Changes whenever the chosen app icon would look different.
    var appIconSignature: String {
        let key: String?
        switch settings.icons.appIcon {
        case .standard: key = nil
        case .vietnamese: key = resolvedKey(.vietnamese, for: .menu)
        case .english: key = resolvedKey(.english, for: .menu)
        case .custom: key = iconAssets[Self.appIconKey] == nil ? nil : Self.appIconKey
        }
        guard let key, let data = iconAssets[key] else { return "standard" }
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in data { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return key + ":" + String(hash, radix: 16)
    }

    func badge(_ mode: Mode, scale: CGFloat, design trial: HUDDesign? = nil) -> HUDBadge {
        let design = activeDesign(mode, trial: trial)
        return HUDBadge(settings: settings, mode: mode, icon: icon(mode, for: .notification),
                        iconRevision: iconRevision, scale: scale, design: design, images: designImages(for: design))
    }

    // MARK: Drawn notifications

    private static let designImagesKey = "hud.design.images"
    static let maxDesignImages = 24
    @Published private var designImageData: [String: Data]
    private var decodedDesignImages: [String: NSImage] = [:]

    func design(_ id: UUID?) -> HUDDesign? { settings.hud.designs.design(id) }

    /// The drawn design a notification shows: one being tried out, or the language's own when "Tự thiết kế" is on.
    func activeDesign(_ mode: Mode, trial: HUDDesign? = nil) -> HUDDesign? {
        trial ?? (settings.hud.style == .custom ? settings.hud.design(for: mode) : nil)
    }

    func badgeSize(_ mode: Mode, design trial: HUDDesign? = nil) -> CGSize {
        activeDesign(mode, trial: trial)?.size ?? settings.hud.badgeSize
    }

    func designImages(for design: HUDDesign?) -> [String: NSImage] {
        guard let design else { return [:] }
        var images: [String: NSImage] = [:]
        for id in Set(design.layers.compactMap(\.imageID)) {
            if let cached = decodedDesignImages[id] {
                images[id] = cached
            } else if let image = designImageData[id].flatMap(NSImage.init(data:)) {
                decodedDesignImages[id] = image
                images[id] = image
            }
        }
        return images
    }

    /// Keeps a picture for drawn notifications and returns its name, or nil when there are too many.
    func addDesignImage(_ png: Data) -> String? {
        guard designImageData.count < Self.maxDesignImages else { return nil }
        let id = UUID().uuidString
        designImageData[id] = png
        saveDesignImages()
        return id
    }

    /// Forgets pictures that no drawn notification uses any more.
    func pruneDesignImages() {
        let used = settings.hud.designs.imageIDs
        let unused = designImageData.keys.filter { !used.contains($0) }
        guard !unused.isEmpty else { return }
        for id in unused {
            designImageData[id] = nil
            decodedDesignImages[id] = nil
        }
        saveDesignImages()
    }

    private func saveDesignImages() {
        if designImageData.isEmpty {
            defaults.removeObject(forKey: Self.designImagesKey)
        } else {
            defaults.set(designImageData, forKey: Self.designImagesKey)
        }
    }

    func updateDesign(_ design: HUDDesign) {
        var library = settings.hud.designs
        guard let index = library.designs.firstIndex(where: { $0.id == design.id }) else { return }
        var clean = design
        clean.normalize()
        library.designs[index] = clean
        settings.hud.designs = library
    }

    /// Adds a copy of the design under a new ID. nil when the library is full.
    @discardableResult
    func addDesign(_ design: HUDDesign) -> UUID? {
        var library = settings.hud.designs
        guard library.designs.count < HUDDesignLibrary.maxDesigns else { return nil }
        var fresh = design
        fresh.id = UUID()
        fresh.normalize()
        library.designs.append(fresh)
        if library.design(library.vietnamese) == nil { library.vietnamese = fresh.id }
        if library.design(library.english) == nil { library.english = fresh.id }
        settings.hud.designs = library
        return fresh.id
    }

    @discardableResult
    func duplicateDesign(_ id: UUID) -> UUID? {
        guard var copy = design(id) else { return nil }
        copy.name = String(copy.name.prefix(30)) + " (bản sao)"
        return addDesign(copy)
    }

    func removeDesign(_ id: UUID) {
        var hud = settings.hud
        var library = hud.designs
        library.designs.removeAll { $0.id == id }
        if library.vietnamese == id { library.vietnamese = library.designs.first?.id }
        if library.english == id { library.english = library.designs.first?.id }
        hud.designs = library
        if library.designs.isEmpty && hud.style == .custom { hud.style = .capsule }
        settings.hud = hud
        pruneDesignImages()
    }

    /// Shows this design when switching to the language, and turns on "Tự thiết kế".
    func assignDesign(_ id: UUID, to mode: Mode) {
        var hud = settings.hud
        var library = hud.designs
        guard library.design(id) != nil else { return }
        if mode == .english { library.english = id } else { library.vietnamese = id }
        hud.designs = library
        hud.style = .custom
        settings.hud = hud
    }

    /// The design and its pictures as a file to share.
    func exportDesign(_ id: UUID) -> Data? {
        guard let design = design(id) else { return nil }
        var images: [String: Data] = [:]
        for name in Set(design.layers.compactMap(\.imageID)) { images[name] = designImageData[name] }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(HUDDesignFile(design: design, images: images))
    }

    enum DesignImportError: Error { case unreadable, full }

    /// Adds a shared design. Its pictures get new names so they never replace the user's own.
    func importDesign(_ data: Data) throws -> UUID {
        guard let file = try? JSONDecoder().decode(HUDDesignFile.self, from: data),
              file.format == HUDDesignFile.formatName else { throw DesignImportError.unreadable }
        guard settings.hud.designs.designs.count < HUDDesignLibrary.maxDesigns else { throw DesignImportError.full }
        var design = file.design
        var renamed: [String: String] = [:]
        for (name, png) in file.images where design.layers.contains(where: { $0.imageID == name }) {
            guard png.count <= 3_000_000, NSImage(data: png) != nil, let id = addDesignImage(png) else { continue }
            renamed[name] = id
        }
        for index in design.layers.indices {
            if let name = design.layers[index].imageID { design.layers[index].imageID = renamed[name] }
        }
        design.layers.removeAll { $0.kind == .image && $0.imageID == nil }
        guard let id = addDesign(design) else {
            pruneDesignImages()
            throw DesignImportError.full
        }
        return id
    }
}

struct HUDBadge: View {
    let settings: AppearanceSettings
    let mode: Mode
    let icon: NSImage?
    let iconRevision: Int
    var scale: CGFloat = 1
    var design: HUDDesign?
    var images: [String: NSImage] = [:]

    var body: some View {
        if let design {
            HUDDesignView(design: design, settings: settings, mode: mode, icon: icon, images: images, scale: scale)
        } else {
            standard
        }
    }

    @ViewBuilder
    private var standard: some View {
        let shape = settings.hud.style
        let color = settings.background(mode)
        Group {
            if settings.hud.presentation.content == .icon {
                mark(size: shape.size.height * 0.56)
            } else if settings.hud.presentation.content == .label {
                caption(size: shape == .tile ? 12 : 14)
                    .padding(.horizontal, 6 * scale)
            } else if shape == .tile {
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
        .frame(width: settings.hud.badgeSize.width * scale, height: settings.hud.badgeSize.height * scale)
        .foregroundColor(textColor)
        .background(color.color.opacity(settings.hud.typography.opacity),
                    in: RoundedRectangle(cornerRadius: radius * scale * settings.hud.presentation.cornerScale, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(settings.label(mode))
    }

    private var textColor: Color {
        let typography = settings.hud.typography
        switch typography.textColor {
        case .automatic: return settings.background(mode).foreground
        case .white: return .white
        case .black: return .black
        case .custom: return typography.customText.color
        }
    }

    private var radius: CGFloat {
        switch settings.hud.style {
        case .capsule: return 25
        case .tile: return 18
        case .banner, .custom: return 13
        }
    }

    private func mark(size: CGFloat) -> some View {
        let markScale = scale * settings.hud.presentation.iconScale
        return Group {
            if settings.showHUDIcon, let icon {
                Image(nsImage: icon).resizable().scaledToFit()
                    .id("\(mode.rawValue)-\(iconRevision)")
                    .padding(3 * markScale)
            } else {
                Text(mode.glyph).font(.system(size: size * 0.58 * markScale, weight: .bold,
                                              design: settings.hud.typography.font == .standard ? .rounded
                                                  : settings.hud.typography.font.design))
            }
        }
        .frame(width: size * markScale, height: size * markScale)
    }

    private func caption(size: CGFloat) -> some View {
        Text(settings.label(mode))
            .font(.system(size: size * scale, weight: settings.hud.typography.weight.weight,
                          design: settings.hud.typography.font.design))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

final class HUD {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private var dismissal: Timer?
    private var generation = 0
    private var badge: NSHostingView<HUDStage>?
    private var visibleMode: Mode?
    private var shownAt = Date()
    /// A design being tried from the designer, shown instead of the language's own.
    private var trial: HUDDesign?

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
        visibleMode = nil
        // Stop the GIF while nothing is on screen.
        if let badge { badge.rootView = badge.rootView.stopped() }
        panel.orderOut(nil)
    }

    private var motionAllowed: Bool { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func refresh(using appearance: AppearanceStore) {
        guard let mode = visibleMode else { return }
        if (!appearance.settings.hud.enabled && trial == nil) || !render(mode, using: appearance) { hide() }
    }

    private func render(_ mode: Mode, using appearance: AppearanceStore) -> Bool {
        let settings = appearance.settings
        let mouse = NSEvent.mouseLocation
        let screens = NSScreen.screens
        let pointerScreen = screens.first { $0.frame.contains(mouse) }
        guard let screen = (settings.hud.presentation.screen == .pointer ? pointerScreen : screens.first)
                           ?? screens.first else { return false }
        let scale = CGFloat(settings.hud.scale)
        let size = appearance.badgeSize(mode, design: trial)
        let badgeSize = CGSize(width: size.width * scale, height: size.height * scale)
        let position = settings.hud.position.origin(size: badgeSize, in: screen.visibleFrame,
                                                    margin: settings.hud.presentation.edgeMargin)
        let motion = appearance.hasEffect && motionAllowed
        // The GIF spills around the badge, so the panel grows while the badge keeps its place.
        let padding = motion ? HUDStage.padding * scale : 0
        let content = appearance.stage(mode, scale: scale, start: shownAt, motion: motion, design: trial)
        if let badge {
            badge.rootView = content
        } else {
            let view = NSHostingView(rootView: content)
            if #available(macOS 13, *) { view.sizingOptions = [] }
            badge = view
            panel.contentView = view
        }
        panel.hasShadow = settings.hud.typography.shadow && !motion
        panel.setFrame(CGRect(origin: position, size: badgeSize).insetBy(dx: -padding, dy: -padding), display: true)
        return true
    }

    func show(_ mode: Mode, using appearance: AppearanceStore, design: HUDDesign? = nil) {
        let settings = appearance.settings
        trial = design
        guard settings.hud.enabled || design != nil else { hide(); return }
        shownAt = Date()
        guard render(mode, using: appearance) else { hide(); return }
        visibleMode = mode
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

        if settings.hud.effect.sound != .none {
            EffectSoundPlayer.shared.play(settings.hud.effect, custom: appearance.effectSound)
        }
        let fade = settings.hud.fade && motionAllowed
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
