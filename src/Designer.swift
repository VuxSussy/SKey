// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import SwiftUI

// MARK: - Drawn notification model

fileprivate extension KeyedDecodingContainer {
    /// A saved value, or the fallback when it is missing or unreadable.
    func saved<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
}

/// Where a layer of a drawn notification takes its color from.
enum HUDPaintSource: String, Codable, CaseIterable {
    case language, contrast, accent, fixed

    var title: String {
        switch self {
        case .language: return "Màu ngôn ngữ"
        case .contrast: return "Đen hoặc trắng"
        case .accent: return "Màu nhấn"
        case .fixed: return "Màu riêng"
        }
    }
}

struct HUDPaint: Codable, Equatable {
    var source: HUDPaintSource
    var color: RGB

    init(_ source: HUDPaintSource, _ color: RGB = RGB(0xFFFFFF)) {
        self.source = source
        self.color = color
    }

    static func fixed(_ hex: UInt32) -> HUDPaint { HUDPaint(.fixed, RGB(hex)) }

    /// The language color follows the palette, and "black or white" stays readable on it.
    func resolved(_ settings: AppearanceSettings, _ mode: Mode) -> Color {
        switch source {
        case .language: return settings.background(mode).color
        case .contrast: return settings.background(mode).foreground
        case .accent: return settings.palette.accent.color
        case .fixed: return color.color
        }
    }
}

extension HUDPaint {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        source = values.saved(.source, .fixed)
        color = values.saved(.color, RGB(0xFFFFFF)).clamped
    }
}

enum HUDTextContent: String, Codable, CaseIterable {
    case label, short, custom

    var title: String {
        switch self {
        case .label: return "Tên ngôn ngữ"
        case .short: return "Chữ ở thanh menu"
        case .custom: return "Chữ riêng"
        }
    }
}

enum HUDTextAlignment: String, Codable, CaseIterable {
    case leading, center, trailing

    var title: String {
        switch self {
        case .leading: return "Trái"
        case .center: return "Giữa"
        case .trailing: return "Phải"
        }
    }

    var symbol: String {
        switch self {
        case .leading: return "text.alignleft"
        case .center: return "text.aligncenter"
        case .trailing: return "text.alignright"
        }
    }

    var text: TextAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    var frame: Alignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

struct HUDText: Codable, Equatable {
    var content: HUDTextContent = .label
    var vietnamese = "Tiếng Việt"
    var english = "English"
    var font: HUDFont = .standard
    var weight: HUDWeight = .semibold
    var size = 14.0
    var alignment: HUDTextAlignment = .center

    func string(_ settings: AppearanceSettings, _ mode: Mode) -> String {
        switch content {
        case .label: return settings.label(mode)
        case .short: return settings.menuText(mode)
        case .custom: return mode == .english ? english : vietnamese
        }
    }
}

extension HUDText {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let base = HUDText()
        content = values.saved(.content, base.content)
        vietnamese = String(values.saved(.vietnamese, base.vietnamese).prefix(80))
        english = String(values.saved(.english, base.english).prefix(80))
        font = values.saved(.font, base.font)
        weight = values.saved(.weight, base.weight)
        size = values.saved(.size, base.size)
        alignment = values.saved(.alignment, base.alignment)
    }
}

/// Which language a layer shows in, so one design can differ between Vietnamese and English.
enum HUDLanguages: String, Codable, CaseIterable {
    case both, vietnamese, english

    var title: String {
        switch self {
        case .both: return "Cả hai"
        case .vietnamese: return "Tiếng Việt"
        case .english: return "Tiếng Anh"
        }
    }

    func includes(_ mode: Mode) -> Bool {
        switch self {
        case .both: return true
        case .vietnamese: return mode == .vietnamese
        case .english: return mode == .english
        }
    }
}

/// Points of a drawn line inside its layer, from 0 to 1 on each side, saved compactly.
struct HUDPoints: Codable, Equatable {
    static let limit = 1_000
    var points: [CGPoint]

    init(_ points: [CGPoint]) { self.points = Array(points.prefix(Self.limit)) }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(points.flatMap { [Int(($0.x * 10_000).rounded()), Int(($0.y * 10_000).rounded())] })
    }

    init(from decoder: Decoder) throws {
        let flat = try decoder.singleValueContainer().decode([Int].self)
        let pairs = stride(from: 0, to: flat.count - 1, by: 2).map {
            CGPoint(x: Double(flat[$0]) / 10_000, y: Double(flat[$0 + 1]) / 10_000)
        }
        self.init(pairs)
    }
}

struct HUDLayer: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable {
        case rectangle, ellipse, path, text, icon, image

        var title: String {
            switch self {
            case .rectangle: return "Hình chữ nhật"
            case .ellipse: return "Hình tròn"
            case .path: return "Nét vẽ"
            case .text: return "Chữ"
            case .icon: return "Biểu tượng ngôn ngữ"
            case .image: return "Ảnh"
            }
        }

        var symbol: String {
            switch self {
            case .rectangle: return "rectangle"
            case .ellipse: return "circle"
            case .path: return "scribble"
            case .text: return "textformat"
            case .icon: return "flag"
            case .image: return "photo"
            }
        }

        var hasFill: Bool { self != .image }
        var hasStroke: Bool { self == .rectangle || self == .ellipse || self == .path }
        var hasCorner: Bool { self == .rectangle || self == .image }
    }

    var id = UUID()
    var kind: Kind
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var rotation = 0.0
    var opacity = 1.0
    var fill: HUDPaint?
    var stroke: HUDPaint?
    var lineWidth = 2.0
    var corner = 0.0
    var points: HUDPoints?
    var text: HUDText?
    var imageID: String?
    var languages: HUDLanguages = .both
    var shadow = false

    init(kind: Kind, frame: CGRect) {
        self.kind = kind
        x = frame.minX
        y = frame.minY
        width = frame.width
        height = frame.height
    }

    var frame: CGRect {
        get { CGRect(x: x, y: y, width: width, height: height) }
        set {
            x = newValue.minX
            y = newValue.minY
            width = newValue.width
            height = newValue.height
        }
    }

    var center: CGPoint { CGPoint(x: x + width / 2, y: y + height / 2) }

    mutating func normalize() {
        func finite(_ value: Double, _ fallback: Double) -> Double { value.isFinite ? value : fallback }
        x = min(max(finite(x, 0), -2_000), 2_000)
        y = min(max(finite(y, 0), -2_000), 2_000)
        width = min(max(finite(width, 1), 1), 2_000)
        height = min(max(finite(height, 1), 1), 2_000)
        rotation = finite(rotation, 0).truncatingRemainder(dividingBy: 360)
        if rotation > 180 { rotation -= 360 }
        if rotation <= -180 { rotation += 360 }
        opacity = min(max(finite(opacity, 1), 0), 1)
        lineWidth = min(max(finite(lineWidth, 2), 0), 40)
        corner = min(max(finite(corner, 0), 0), 1_000)
        if var text {
            text.size = min(max(finite(text.size, 14), 6), 160)
            self.text = text
        }
        if let points {
            let clean = points.points.filter { $0.x.isFinite && $0.y.isFinite }
                .map { CGPoint(x: min(max($0.x, 0), 1), y: min(max($0.y, 0), 1)) }
            self.points = HUDPoints(clean)
        }
    }
}

extension HUDLayer {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(kind: try values.decode(Kind.self, forKey: .kind),
                  frame: CGRect(x: values.saved(.x, 0.0), y: values.saved(.y, 0.0),
                                width: values.saved(.width, 40.0), height: values.saved(.height, 40.0)))
        id = values.saved(.id, UUID())
        rotation = values.saved(.rotation, 0.0)
        opacity = values.saved(.opacity, 1.0)
        fill = values.saved(.fill, HUDPaint?.none)
        stroke = values.saved(.stroke, HUDPaint?.none)
        lineWidth = values.saved(.lineWidth, 2.0)
        corner = values.saved(.corner, 0.0)
        points = values.saved(.points, HUDPoints?.none)
        text = values.saved(.text, HUDText?.none)
        imageID = values.saved(.imageID, String?.none)
        languages = values.saved(.languages, HUDLanguages.both)
        shadow = values.saved(.shadow, false)
        normalize()
    }

    static func box(_ frame: CGRect, corner: Double, fill: HUDPaint, opacity: Double = 1) -> HUDLayer {
        var layer = HUDLayer(kind: .rectangle, frame: frame)
        layer.corner = corner
        layer.fill = fill
        layer.opacity = opacity
        return layer
    }

    static func oval(_ frame: CGRect, fill: HUDPaint) -> HUDLayer {
        var layer = HUDLayer(kind: .ellipse, frame: frame)
        layer.fill = fill
        return layer
    }

    static func languageIcon(_ frame: CGRect) -> HUDLayer {
        var layer = HUDLayer(kind: .icon, frame: frame)
        layer.fill = HUDPaint(.contrast)
        return layer
    }

    static func caption(_ frame: CGRect, size: Double, alignment: HUDTextAlignment,
                        weight: HUDWeight = .semibold, paint: HUDPaint = HUDPaint(.contrast)) -> HUDLayer {
        var layer = HUDLayer(kind: .text, frame: frame)
        layer.text = HUDText(weight: weight, size: size, alignment: alignment)
        layer.fill = paint
        return layer
    }
}

struct HUDDesign: Codable, Equatable, Identifiable {
    static let widths = 40.0...480.0
    static let heights = 30.0...320.0
    static let maxLayers = 60

    var id = UUID()
    var name: String
    var width: Double
    var height: Double
    var layers: [HUDLayer] = []

    init(name: String, width: Double, height: Double, layers: [HUDLayer] = []) {
        self.name = name
        self.width = width
        self.height = height
        self.layers = layers
    }

    var size: CGSize { CGSize(width: width, height: height) }

    mutating func normalize() {
        name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        if name.isEmpty { name = "Thông báo của tôi" }
        width = width.isFinite ? min(max(width, Self.widths.lowerBound), Self.widths.upperBound) : 200
        height = height.isFinite ? min(max(height, Self.heights.lowerBound), Self.heights.upperBound) : 64
        layers = Array(layers.prefix(Self.maxLayers))
        for index in layers.indices { layers[index].normalize() }
        var seen = Set<UUID>()
        for index in layers.indices where !seen.insert(layers[index].id).inserted { layers[index].id = UUID() }
    }
}

extension HUDDesign {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: values.saved(.name, "Thông báo của tôi"), width: values.saved(.width, 200.0),
                  height: values.saved(.height, 64.0), layers: values.saved(.layers, [HUDLayer]()))
        id = values.saved(.id, UUID())
        normalize()
    }
}

/// The user's drawn notifications, and which one each language shows.
struct HUDDesignLibrary: Codable, Equatable {
    static let maxDesigns = 24
    var designs: [HUDDesign] = []
    var vietnamese: UUID?
    var english: UUID?

    func design(_ id: UUID?) -> HUDDesign? { designs.first { $0.id == id } }

    func design(for mode: Mode) -> HUDDesign? {
        design(mode == .english ? english : vietnamese) ?? designs.first
    }

    var imageIDs: Set<String> { Set(designs.flatMap { $0.layers.compactMap(\.imageID) }) }

    mutating func normalize() {
        designs = Array(designs.prefix(Self.maxDesigns))
        var seen = Set<UUID>()
        for index in designs.indices {
            designs[index].normalize()
            if !seen.insert(designs[index].id).inserted { designs[index].id = UUID() }
        }
        if design(vietnamese) == nil { vietnamese = designs.first?.id }
        if design(english) == nil { english = designs.first?.id }
    }
}

extension HUDDesignLibrary {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        designs = values.saved(.designs, [HUDDesign]())
        vietnamese = values.saved(.vietnamese, UUID?.none)
        english = values.saved(.english, UUID?.none)
        normalize()
    }
}

/// A design saved to share, with the pictures it uses.
struct HUDDesignFile: Codable {
    static let formatName = "skey.notification"
    var format = HUDDesignFile.formatName
    var version = 1
    var design: HUDDesign
    var images: [String: Data]
}

/// Starting points for a drawn notification. The first three match the built-in styles.
enum HUDTemplate: String, CaseIterable, Identifiable {
    case capsule, tile, banner, floating, outline, blank

    var id: String { rawValue }

    var title: String {
        switch self {
        case .capsule: return "Viên nang"
        case .tile: return "Ô phím"
        case .banner: return "Thẻ ngang"
        case .floating: return "Chữ nổi"
        case .outline: return "Viền mảnh"
        case .blank: return "Trang trống"
        }
    }

    static func matching(_ style: HUDStyle) -> HUDTemplate {
        switch style {
        case .tile: return .tile
        case .banner: return .banner
        case .capsule, .custom: return .capsule
        }
    }

    func design() -> HUDDesign {
        switch self {
        case .capsule:
            return HUDDesign(name: title, width: 182, height: 50, layers: [
                .box(CGRect(x: 0, y: 0, width: 182, height: 50), corner: 25, fill: HUDPaint(.language)),
                .languageIcon(CGRect(x: 12, y: 12, width: 26, height: 26)),
                .caption(CGRect(x: 48, y: 0, width: 122, height: 50), size: 13, alignment: .leading)
            ])
        case .tile:
            return HUDDesign(name: title, width: 80, height: 72, layers: [
                .box(CGRect(x: 0, y: 0, width: 80, height: 72), corner: 18, fill: HUDPaint(.language)),
                .languageIcon(CGRect(x: 25, y: 9, width: 30, height: 30)),
                .caption(CGRect(x: 4, y: 43, width: 72, height: 20), size: 10, alignment: .center)
            ])
        case .banner:
            return HUDDesign(name: title, width: 202, height: 66, layers: [
                .box(CGRect(x: 0, y: 0, width: 202, height: 66), corner: 13, fill: HUDPaint(.language)),
                .box(CGRect(x: 12, y: 14, width: 38, height: 38), corner: 8, fill: HUDPaint(.contrast), opacity: 0.11),
                .languageIcon(CGRect(x: 12, y: 14, width: 38, height: 38)),
                .caption(CGRect(x: 60, y: 0, width: 130, height: 66), size: 13, alignment: .leading)
            ])
        case .floating:
            var caption = HUDLayer.caption(CGRect(x: 0, y: 0, width: 220, height: 56), size: 24,
                                           alignment: .center, paint: .fixed(0xFFFFFF))
            caption.shadow = true
            return HUDDesign(name: title, width: 220, height: 56, layers: [caption])
        case .outline:
            var frame = HUDLayer.box(CGRect(x: 0, y: 0, width: 176, height: 46), corner: 23,
                                     fill: .fixed(0x16191B), opacity: 0.92)
            frame.stroke = HUDPaint(.accent)
            frame.lineWidth = 1.5
            return HUDDesign(name: title, width: 176, height: 46, layers: [
                frame,
                .oval(CGRect(x: 19, y: 19, width: 8, height: 8), fill: HUDPaint(.accent)),
                .caption(CGRect(x: 36, y: 0, width: 128, height: 46), size: 13, alignment: .leading,
                         weight: .medium, paint: .fixed(0xF1F3F2))
            ])
        case .blank:
            return HUDDesign(name: title, width: 200, height: 64)
        }
    }
}

// MARK: - Drawing a design

/// A smooth line through the points, for drawn strokes.
enum HUDStrokePath {
    static func path(_ points: [CGPoint], closed: Bool = false) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 2 else {
            path.addLine(to: points.count == 2 ? points[1] : first)
            return path
        }
        for index in 1..<(points.count - 1) {
            let next = points[index + 1]
            let middle = CGPoint(x: (points[index].x + next.x) / 2, y: (points[index].y + next.y) / 2)
            path.addQuadCurve(to: middle, control: points[index])
        }
        path.addLine(to: points[points.count - 1])
        if closed { path.closeSubpath() }
        return path
    }
}

struct HUDStrokeShape: Shape {
    let points: [CGPoint]
    var closed = false

    func path(in rect: CGRect) -> Path {
        HUDStrokePath.path(points.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) },
                           closed: closed)
    }
}

/// One layer of a drawn notification, filling the frame it is given.
struct HUDLayerView: View {
    let layer: HUDLayer
    let settings: AppearanceSettings
    let mode: Mode
    let icon: NSImage?
    let image: NSImage?
    let scale: CGFloat

    var body: some View {
        switch layer.kind {
        case .rectangle: rectangle
        case .ellipse: ellipse
        case .path: stroke
        case .text: caption
        case .icon: languageMark
        case .image: picture
        }
    }

    private func paint(_ paint: HUDPaint?) -> Color { paint?.resolved(settings, mode) ?? .clear }
    private var strokeWidth: CGFloat { layer.stroke == nil ? 0 : layer.lineWidth * scale }
    private var radius: CGFloat { min(layer.corner, min(layer.width, layer.height) / 2) * scale }
    /// Fully rounded ends need circular corners; continuous ones leave flat bits on a pill.
    private var cornerStyle: RoundedCornerStyle {
        layer.corner >= min(layer.width, layer.height) / 2 - 0.01 ? .circular : .continuous
    }

    private var rectangle: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: cornerStyle)
        return shape.fill(paint(layer.fill)).overlay(shape.strokeBorder(paint(layer.stroke), lineWidth: strokeWidth))
    }

    private var ellipse: some View {
        Ellipse().fill(paint(layer.fill)).overlay(Ellipse().strokeBorder(paint(layer.stroke), lineWidth: strokeWidth))
    }

    private var stroke: some View {
        let points = layer.points?.points ?? []
        return ZStack {
            if layer.fill != nil { HUDStrokeShape(points: points, closed: true).fill(paint(layer.fill)) }
            if layer.stroke != nil {
                HUDStrokeShape(points: points).stroke(paint(layer.stroke),
                    style: StrokeStyle(lineWidth: layer.lineWidth * scale, lineCap: .round, lineJoin: .round))
            }
        }
    }

    private var caption: some View {
        let text = layer.text ?? HUDText()
        return Text(text.string(settings, mode))
            .font(.system(size: text.size * scale, weight: text.weight.weight, design: text.font.design))
            .multilineTextAlignment(text.alignment.text)
            .lineLimit(3)
            .minimumScaleFactor(0.5)
            .foregroundColor(paint(layer.fill ?? HUDPaint(.contrast)))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: text.alignment.frame)
    }

    private var languageMark: some View {
        Group {
            if settings.showHUDIcon, let icon {
                Image(nsImage: icon).resizable().scaledToFit().padding(min(layer.width, layer.height) * 0.08 * scale)
            } else {
                Text(mode.glyph)
                    .font(.system(size: min(layer.width, layer.height) * 0.62 * scale, weight: .bold, design: .rounded))
                    .foregroundColor(paint(layer.fill ?? HUDPaint(.contrast)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var picture: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: layer.width * scale, height: layer.height * scale)
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: cornerStyle))
            } else {
                Color.clear
            }
        }
    }
}

/// A drawn notification, at the given scale, as it shows on screen.
struct HUDDesignView: View {
    let design: HUDDesign
    let settings: AppearanceSettings
    let mode: Mode
    let icon: NSImage?
    let images: [String: NSImage]
    var scale: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(design.layers.filter { $0.languages.includes(mode) }) { layer in
                HUDLayerView(layer: layer, settings: settings, mode: mode, icon: icon,
                             image: layer.imageID.flatMap { images[$0] }, scale: scale)
                    .frame(width: layer.width * scale, height: layer.height * scale)
                    .rotationEffect(.degrees(layer.rotation))
                    .opacity(layer.opacity)
                    .shadow(color: .black.opacity(layer.shadow ? 0.4 : 0), radius: 4 * scale, x: 0, y: 1.5 * scale)
                    .position(x: layer.center.x * scale, y: layer.center.y * scale)
            }
        }
        .frame(width: design.width * scale, height: design.height * scale, alignment: .topLeading)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(settings.label(mode))
    }
}

// MARK: - Designer geometry

/// A resize handle, as a side of the layer box: -1, 0 or 1 across and down.
struct HUDHandle: Hashable {
    let dx: Int
    let dy: Int

    static let all = [(-1, -1), (0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0)]
        .map { HUDHandle(dx: $0.0, dy: $0.1) }
}

/// The designer's geometry, apart from the view so the self-test can check it.
enum HUDGeometry {
    static func rotate(_ point: CGPoint, by degrees: Double) -> CGPoint {
        let radians = degrees * .pi / 180
        return CGPoint(x: point.x * cos(radians) - point.y * sin(radians),
                       y: point.x * sin(radians) + point.y * cos(radians))
    }

    /// The point relative to the layer's center, with the layer's rotation undone.
    static func local(_ point: CGPoint, in layer: HUDLayer) -> CGPoint {
        rotate(CGPoint(x: point.x - layer.center.x, y: point.y - layer.center.y), by: -layer.rotation)
    }

    static func contains(_ layer: HUDLayer, _ point: CGPoint, slop: Double) -> Bool {
        let inside = local(point, in: layer)
        return abs(inside.x) <= layer.width / 2 + slop && abs(inside.y) <= layer.height / 2 + slop
    }

    /// A point on the layer box, given in halves of its size from the center, in design coordinates.
    static func point(of layer: HUDLayer, dx: Double, dy: Double, outset: Double = 0) -> CGPoint {
        let offset = rotate(CGPoint(x: dx * layer.width / 2, y: dy * (layer.height / 2 + outset)), by: layer.rotation)
        return CGPoint(x: layer.center.x + offset.x, y: layer.center.y + offset.y)
    }

    /// Drags one handle to the point; the opposite side stays where it was, also on a rotated layer.
    static func resized(_ start: HUDLayer, handle: HUDHandle, to point: CGPoint,
                        keepAspect: Bool, minimum: Double = 2) -> HUDLayer {
        let width = max(start.width, 0.001), height = max(start.height, 0.001)
        let inside = local(point, in: start)
        var minX = -width / 2, maxX = width / 2, minY = -height / 2, maxY = height / 2
        if handle.dx < 0 { minX = min(inside.x, maxX - minimum) }
        if handle.dx > 0 { maxX = max(inside.x, minX + minimum) }
        if handle.dy < 0 { minY = min(inside.y, maxY - minimum) }
        if handle.dy > 0 { maxY = max(inside.y, minY + minimum) }
        if keepAspect, handle.dx != 0, handle.dy != 0 {
            let factor = max((maxX - minX) / width, (maxY - minY) / height)
            if handle.dx < 0 { minX = maxX - width * factor } else { maxX = minX + width * factor }
            if handle.dy < 0 { minY = maxY - height * factor } else { maxY = minY + height * factor }
        }
        let shift = rotate(CGPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2), by: start.rotation)
        var layer = start
        layer.width = maxX - minX
        layer.height = maxY - minY
        layer.x = start.center.x + shift.x - layer.width / 2
        layer.y = start.center.y + shift.y - layer.height / 2
        return layer
    }

    /// The rotation that points the layer's top toward the point. step snaps it, as with Shift held.
    static func rotation(of layer: HUDLayer, toward point: CGPoint, step: Double?) -> Double {
        var degrees = atan2(point.y - layer.center.y, point.x - layer.center.x) * 180 / .pi + 90
        if let step {
            degrees = (degrees / step).rounded() * step
        } else if let target = [-180.0, -90, 0, 90, 180, 270].first(where: { abs(degrees - $0) < 3 }) {
            degrees = target
        }
        while degrees > 180 { degrees -= 360 }
        while degrees <= -180 { degrees += 360 }
        return degrees
    }

    private static func distance(_ point: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = dx * dx + dy * dy
        guard length > 0 else { return hypot(point.x - a.x, point.y - a.y) }
        let t = min(max(((point.x - a.x) * dx + (point.y - a.y) * dy) / length, 0), 1)
        return hypot(point.x - (a.x + t * dx), point.y - (a.y + t * dy))
    }

    /// Fewer points along the same line (Ramer–Douglas–Peucker), so drawings stay small.
    static func simplify(_ points: [CGPoint], tolerance: Double) -> [CGPoint] {
        guard points.count > 2 else { return points }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var spans = [(0, points.count - 1)]
        while let (first, last) = spans.popLast() {
            var farthest = 0.0
            var index = first
            for candidate in (first + 1)..<last {
                let gap = distance(points[candidate], toSegment: points[first], points[last])
                if gap > farthest { farthest = gap; index = candidate }
            }
            if farthest > tolerance {
                keep[index] = true
                spans.append((first, index))
                spans.append((index, last))
            }
        }
        return points.indices.filter { keep[$0] }.map { points[$0] }
    }

    /// A drawn line as a layer whose box wraps it; its points are kept relative to that box.
    static func stroke(_ points: [CGPoint], paint: HUDPaint, width: Double) -> HUDLayer {
        let xs = points.map(\.x), ys = points.map(\.y)
        var box = CGRect(x: xs.min() ?? 0, y: ys.min() ?? 0,
                         width: (xs.max() ?? 0) - (xs.min() ?? 0), height: (ys.max() ?? 0) - (ys.min() ?? 0))
        if box.width < 1 { box = box.insetBy(dx: -(1 - box.width) / 2, dy: 0) }
        if box.height < 1 { box = box.insetBy(dx: 0, dy: -(1 - box.height) / 2) }
        var layer = HUDLayer(kind: .path, frame: box)
        layer.points = HUDPoints(points.map { CGPoint(x: ($0.x - box.minX) / box.width, y: ($0.y - box.minY) / box.height) })
        layer.stroke = paint
        layer.lineWidth = width
        return layer
    }
}

// MARK: - Designer

enum HUDTool: String, CaseIterable, Identifiable {
    case select, pen, line, rectangle, ellipse, text, icon, image

    var id: String { rawValue }

    var title: String {
        switch self {
        case .select: return "Chọn và di chuyển"
        case .pen: return "Bút vẽ"
        case .line: return "Đường thẳng"
        case .rectangle: return "Hình chữ nhật"
        case .ellipse: return "Hình tròn"
        case .text: return "Chữ"
        case .icon: return "Biểu tượng ngôn ngữ"
        case .image: return "Ảnh"
        }
    }

    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .pen: return "pencil.tip"
        case .line: return "line.diagonal"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .text: return "textformat"
        case .icon: return "flag"
        case .image: return "photo"
        }
    }

    var hint: String {
        switch self {
        case .select: return "Bấm để chọn, kéo để di chuyển. Kéo ô vuông để đổi cỡ, chấm tròn phía trên để xoay. Giữ ⇧ để giữ tỉ lệ."
        case .pen: return "Kéo để vẽ tự do."
        case .line: return "Kéo để vẽ đường thẳng. Giữ ⇧ để thẳng theo góc 45°."
        case .rectangle, .ellipse: return "Kéo để vẽ hình. Giữ ⇧ để vẽ hình vuông hoặc hình tròn."
        case .text: return "Bấm hoặc kéo để đặt chữ. Sửa chữ ở cột bên phải."
        case .icon: return "Bấm hoặc kéo để đặt ảnh của ngôn ngữ (hoặc chữ V/E khi chưa có ảnh)."
        case .image: return "Bấm vào khung rồi chọn một ảnh."
        }
    }
}

/// Edits one drawn notification. Changes are saved as you go, and ⌘Z undoes them.
struct HUDDesigner: View {
    @ObservedObject var appearance: AppearanceStore
    let preview: (Mode, HUDDesign) -> Void
    let chooseImage: (@escaping (Data) -> Void) -> Void

    private enum Drag {
        case idle
        case move(UUID, HUDLayer, CGPoint, HUDDesign)
        case resize(UUID, HUDHandle, HUDLayer, HUDDesign)
        case rotate(UUID, HUDLayer, HUDDesign)
        case shape(UUID, CGPoint, HUDDesign)
        case line(UUID, CGPoint, HUDDesign)
        case draw([CGPoint], HUDDesign)
        case place(CGPoint)
    }

    @Environment(\.colorScheme) private var colorScheme
    @State private var draft: HUDDesign
    @State private var selection: UUID?
    @State private var tool: HUDTool = .select
    @State private var mode: Mode = .vietnamese
    @State private var undoStack: [HUDDesign] = []
    @State private var redoStack: [HUDDesign] = []
    @State private var lastEdit = Date.distantPast
    @State private var drag: Drag?
    @State private var guideX = false
    @State private var guideY = false
    @State private var penPaint = HUDPaint(.contrast)
    @State private var penWidth = 3.0
    @State private var darkBackdrop = true

    init(appearance: AppearanceStore, design: HUDDesign, preview: @escaping (Mode, HUDDesign) -> Void,
         chooseImage: @escaping (@escaping (Data) -> Void) -> Void) {
        self.appearance = appearance
        self.preview = preview
        self.chooseImage = chooseImage
        _draft = State(initialValue: design)
        // Open on the language this design is shown for.
        let library = appearance.settings.hud.designs
        let englishOnly = library.design(for: .english)?.id == design.id && library.design(for: .vietnamese)?.id != design.id
        _mode = State(initialValue: englishOnly ? .english : .vietnamese)
    }

    private var dark: Bool { colorScheme == .dark }
    private var accent: Color { appearance.settings.palette.accent.color }
    private var muted: Color { RGB(dark ? 0xB0B9B7 : 0x525C59).color }
    private var rule: Color { Color.primary.opacity(dark ? 0.12 : 0.1) }
    private var panel: Color { RGB(dark ? 0x202627 : 0xEDF1ED).color }
    private var library: HUDDesignLibrary { appearance.settings.hud.designs }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            HStack(spacing: 0) {
                toolPalette
                Divider()
                canvasArea
                Divider()
                inspector.frame(width: 272)
            }
        }
        .frame(minWidth: 880, minHeight: 560)
        .background(RGB(dark ? 0x181D1E : 0xFAFBF9).color)
        .tint(accent)
        .background(hiddenShortcuts)
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: 10) {
            TextField("Tên mẫu", text: Binding(get: { draft.name }, set: { name in edit { $0.name = name } }))
                .textFieldStyle(.roundedBorder)
                .frame(width: 190)
            Picker("Xem theo ngôn ngữ", selection: $mode) {
                Text("Tiếng Việt").tag(Mode.vietnamese)
                Text("Tiếng Anh").tag(Mode.english)
            }
            .labelsHidden().pickerStyle(.segmented).frame(width: 190)
            Spacer(minLength: 8)
            Button(action: undo) { Image(systemName: "arrow.uturn.backward") }
                .help("Hoàn tác (⌘Z)").accessibilityLabel("Hoàn tác")
                .keyboardShortcut("z", modifiers: .command).disabled(undoStack.isEmpty)
            Button(action: redo) { Image(systemName: "arrow.uturn.forward") }
                .help("Làm lại (⇧⌘Z)").accessibilityLabel("Làm lại")
                .keyboardShortcut("z", modifiers: [.command, .shift]).disabled(redoStack.isEmpty)
            Divider().frame(height: 18)
            Text("Dùng cho").font(.system(size: 12)).foregroundColor(muted)
            usageChip(.vietnamese)
            usageChip(.english)
            Button { preview(mode, draft) } label: { Label("Thử trên màn hình", systemImage: "display") }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func usageChip(_ language: Mode) -> some View {
        let id = language == .english ? library.english : library.vietnamese
        let used = appearance.settings.hud.style == .custom && id == draft.id
        return Button {
            appearance.assignDesign(draft.id, to: language)
        } label: {
            Text(language == .english ? "EN" : "VI")
                .font(.system(size: 11, weight: .bold))
                .frame(width: 30, height: 22)
                .foregroundColor(used ? appearance.settings.palette.accent.foreground : .primary)
                .background(used ? accent : panel, in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(used ? accent : rule))
        }
        .buttonStyle(.plain)
        .help(used ? "Đang dùng khi chuyển sang \(language.title.lowercased())" : "Dùng mẫu này khi chuyển sang \(language.title.lowercased())")
        .accessibilityLabel("Dùng cho \(language.title)")
        .accessibilityAddTraits(used ? .isSelected : [])
    }

    private var hiddenShortcuts: some View {
        Button("Bỏ chọn") {
            selection = nil
            tool = .select
        }
        .keyboardShortcut(.cancelAction)
        .opacity(0)
        .accessibilityHidden(true)
    }

    // MARK: Tools

    private var toolPalette: some View {
        VStack(spacing: 4) {
            ForEach(HUDTool.allCases) { item in
                let selected = tool == item
                Button {
                    tool = item
                    if item != .select { selection = nil }
                } label: {
                    Image(systemName: item.symbol)
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: 36, height: 34)
                        .foregroundColor(selected ? accent : .primary)
                        .background(selected ? accent.opacity(0.16) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(item.title)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer()
            Button { darkBackdrop.toggle() } label: {
                Image(systemName: darkBackdrop ? "moon" : "sun.max").frame(width: 36, height: 30)
            }
            .buttonStyle(.plain)
            .help("Đổi nền thử: sáng hoặc tối")
            .accessibilityLabel("Đổi nền thử")
        }
        .padding(.vertical, 12)
        .frame(width: 52)
        .background(panel)
    }

    // MARK: Canvas

    private var canvasArea: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                let zoom = fitZoom(geometry.size)
                let origin = CGPoint(x: (geometry.size.width - draft.width * zoom) / 2,
                                     y: (geometry.size.height - draft.height * zoom) / 2)
                ZStack(alignment: .topLeading) {
                    backdrop
                    Rectangle()
                        .strokeBorder(Color.white.opacity(darkBackdrop ? 0.35 : 0), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .background(Rectangle().strokeBorder(Color.black.opacity(darkBackdrop ? 0 : 0.3),
                                                             style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                        .frame(width: draft.width * zoom + 2, height: draft.height * zoom + 2)
                        .position(x: origin.x + draft.width * zoom / 2, y: origin.y + draft.height * zoom / 2)
                    HUDDesignView(design: draft, settings: appearance.settings, mode: mode,
                                  icon: appearance.icon(mode, for: .notification),
                                  images: appearance.designImages(for: draft), scale: zoom)
                        .position(x: origin.x + draft.width * zoom / 2, y: origin.y + draft.height * zoom / 2)
                    liveStroke(zoom: zoom, origin: origin)
                    guides(zoom: zoom, origin: origin)
                    selectionOverlay(zoom: zoom, origin: origin)
                    if draft.layers.isEmpty && drag == nil {
                        Text("Chọn bút vẽ, một hình hoặc chữ ở cột bên trái, rồi kéo trên khung để vẽ.")
                            .font(.system(size: 12))
                            .foregroundColor(darkBackdrop ? .white.opacity(0.75) : .black.opacity(0.6))
                            .position(x: geometry.size.width / 2, y: origin.y + draft.height * zoom + 24)
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { dragChanged($0, zoom: zoom, origin: origin) }
                    .onEnded { dragEnded($0, zoom: zoom, origin: origin) })
            }
            .clipped()
            Divider()
            HStack {
                Text(tool.hint).font(.system(size: 11)).foregroundColor(muted).lineLimit(1)
                Spacer()
                Text("\(Int(draft.width)) × \(Int(draft.height)) pt")
                    .font(.system(size: 11).monospacedDigit()).foregroundColor(muted)
            }
            .padding(.horizontal, 12)
            .frame(height: 28)
        }
    }

    private var backdrop: some View {
        ZStack {
            LinearGradient(colors: darkBackdrop ? [RGB(0x1F2A2C).color, RGB(0x2E2A33).color]
                                                : [RGB(0xE8EEEC).color, RGB(0xF6F1EA).color],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [accent.opacity(darkBackdrop ? 0.35 : 0.18), .clear],
                           center: .bottomTrailing, startRadius: 4, endRadius: 520)
        }
    }

    private func fitZoom(_ size: CGSize) -> CGFloat {
        let fit = min((size.width - 96) / draft.width, (size.height - 110) / draft.height)
        return max(0.25, min(fit, 3.5))
    }

    private func designPoint(_ location: CGPoint, zoom: CGFloat, origin: CGPoint) -> CGPoint {
        CGPoint(x: (location.x - origin.x) / zoom, y: (location.y - origin.y) / zoom)
    }

    private func canvasPoint(_ point: CGPoint, zoom: CGFloat, origin: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + point.x * zoom, y: origin.y + point.y * zoom)
    }

    @ViewBuilder
    private func liveStroke(zoom: CGFloat, origin: CGPoint) -> some View {
        if case let .draw(points, _) = drag {
            HUDStrokePath.path(points.map { canvasPoint($0, zoom: zoom, origin: origin) })
                .stroke(penPaint.resolved(appearance.settings, mode),
                        style: StrokeStyle(lineWidth: penWidth * zoom, lineCap: .round, lineJoin: .round))
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func guides(zoom: CGFloat, origin: CGPoint) -> some View {
        if guideX {
            Rectangle().fill(accent).frame(width: 1, height: draft.height * zoom + 24)
                .position(x: origin.x + draft.width * zoom / 2, y: origin.y + draft.height * zoom / 2)
        }
        if guideY {
            Rectangle().fill(accent).frame(width: draft.width * zoom + 24, height: 1)
                .position(x: origin.x + draft.width * zoom / 2, y: origin.y + draft.height * zoom / 2)
        }
    }

    private var selectedLayer: HUDLayer? {
        guard let selection else { return nil }
        return draft.layers.first { $0.id == selection }
    }

    @ViewBuilder
    private func selectionOverlay(zoom: CGFloat, origin: CGPoint) -> some View {
        if let layer = selectedLayer, layer.languages.includes(mode), !isDrawing {
            let corners = [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map {
                canvasPoint(HUDGeometry.point(of: layer, dx: $0.0, dy: $0.1), zoom: zoom, origin: origin)
            }
            let top = canvasPoint(HUDGeometry.point(of: layer, dx: 0, dy: -1), zoom: zoom, origin: origin)
            let knob = rotationKnob(layer, zoom: zoom, origin: origin)
            ZStack(alignment: .topLeading) {
                Path { path in
                    path.addLines(corners)
                    path.closeSubpath()
                    path.move(to: top)
                    path.addLine(to: knob)
                }
                .stroke(accent, lineWidth: 1)
                ForEach(HUDHandle.all, id: \.self) { handle in
                    Rectangle().fill(Color.white)
                        .overlay(Rectangle().strokeBorder(accent, lineWidth: 1))
                        .frame(width: 8, height: 8)
                        .position(handlePoint(layer, handle, zoom: zoom, origin: origin))
                }
                Circle().fill(Color.white).overlay(Circle().strokeBorder(accent, lineWidth: 1))
                    .frame(width: 10, height: 10)
                    .position(knob)
            }
            .allowsHitTesting(false)
        }
    }

    private var isDrawing: Bool {
        switch drag {
        case .draw, .shape, .line: return true
        default: return false
        }
    }

    private func handlePoint(_ layer: HUDLayer, _ handle: HUDHandle, zoom: CGFloat, origin: CGPoint) -> CGPoint {
        canvasPoint(HUDGeometry.point(of: layer, dx: Double(handle.dx), dy: Double(handle.dy)), zoom: zoom, origin: origin)
    }

    private func rotationKnob(_ layer: HUDLayer, zoom: CGFloat, origin: CGPoint) -> CGPoint {
        canvasPoint(HUDGeometry.point(of: layer, dx: 0, dy: -1, outset: 22 / zoom), zoom: zoom, origin: origin)
    }

    // MARK: Canvas gestures

    private var shiftHeld: Bool { NSEvent.modifierFlags.contains(.shift) }

    private func dragChanged(_ value: DragGesture.Value, zoom: CGFloat, origin: CGPoint) {
        let point = designPoint(value.location, zoom: zoom, origin: origin)
        if drag == nil {
            drag = begin(at: designPoint(value.startLocation, zoom: zoom, origin: origin),
                         canvas: value.startLocation, zoom: zoom, origin: origin)
        }
        guard let drag else { return }
        switch drag {
        case .idle, .place:
            break
        case let .move(id, start, from, _):
            var x = start.x + point.x - from.x
            var y = start.y + point.y - from.y
            let snap = 5 / zoom
            guideX = abs(x + start.width / 2 - draft.width / 2) < snap
            guideY = abs(y + start.height / 2 - draft.height / 2) < snap
            if guideX { x = draft.width / 2 - start.width / 2 }
            if guideY { y = draft.height / 2 - start.height / 2 }
            update(id) { $0.x = x; $0.y = y }
        case let .resize(id, handle, start, _):
            update(id) { $0 = HUDGeometry.resized(start, handle: handle, to: point, keepAspect: shiftHeld) }
        case let .rotate(id, start, _):
            update(id) { $0.rotation = HUDGeometry.rotation(of: start, toward: point, step: shiftHeld ? 15 : nil) }
        case let .shape(id, anchor, _):
            var dx = point.x - anchor.x, dy = point.y - anchor.y
            if shiftHeld {
                let side = max(abs(dx), abs(dy))
                dx = dx < 0 ? -side : side
                dy = dy < 0 ? -side : side
            }
            update(id) { $0.frame = CGRect(x: min(anchor.x, anchor.x + dx), y: min(anchor.y, anchor.y + dy),
                                           width: max(abs(dx), 1), height: max(abs(dy), 1)) }
        case let .line(id, anchor, _):
            var end = point
            if shiftHeld {
                let angle = (atan2(end.y - anchor.y, end.x - anchor.x) / (.pi / 4)).rounded() * (.pi / 4)
                let length = hypot(end.x - anchor.x, end.y - anchor.y)
                end = CGPoint(x: anchor.x + cos(angle) * length, y: anchor.y + sin(angle) * length)
            }
            update(id) { layer in
                var line = HUDGeometry.stroke([anchor, end], paint: layer.stroke ?? penPaint, width: layer.lineWidth)
                line.id = layer.id
                layer = line
            }
        case let .draw(points, before):
            guard let last = points.last, hypot(point.x - last.x, point.y - last.y) >= 1.2 / zoom,
                  points.count < HUDPoints.limit * 4 else { return }
            self.drag = .draw(points + [point], before)
        }
    }

    private func begin(at point: CGPoint, canvas: CGPoint, zoom: CGFloat, origin: CGPoint) -> Drag {
        switch tool {
        case .select:
            if let layer = selectedLayer, layer.languages.includes(mode) {
                if hypot(canvas.x - rotationKnob(layer, zoom: zoom, origin: origin).x,
                         canvas.y - rotationKnob(layer, zoom: zoom, origin: origin).y) <= 8 {
                    return .rotate(layer.id, layer, draft)
                }
                if let handle = HUDHandle.all.first(where: {
                    let spot = handlePoint(layer, $0, zoom: zoom, origin: origin)
                    return hypot(canvas.x - spot.x, canvas.y - spot.y) <= 7
                }) {
                    return .resize(layer.id, handle, layer, draft)
                }
            }
            let slop = 4 / zoom
            if let hit = draft.layers.last(where: {
                $0.languages.includes(mode) && HUDGeometry.contains($0, point, slop: $0.kind == .path ? max(slop, $0.lineWidth) : slop)
            }) {
                selection = hit.id
                return .move(hit.id, hit, point, draft)
            }
            selection = nil
            return .idle
        case .pen:
            return .draw([point], draft)
        case .line:
            let before = draft
            let layer = HUDGeometry.stroke([point, point], paint: penPaint, width: penWidth)
            draft.layers.append(layer)
            selection = layer.id
            return .line(layer.id, point, before)
        case .rectangle, .ellipse, .text, .icon:
            let before = draft
            let layer = newLayer(tool, frame: CGRect(origin: point, size: CGSize(width: 1, height: 1)))
            draft.layers.append(layer)
            selection = layer.id
            return .shape(layer.id, point, before)
        case .image:
            return .place(point)
        }
    }

    private func newLayer(_ tool: HUDTool, frame: CGRect) -> HUDLayer {
        switch tool {
        case .ellipse:
            return .oval(frame, fill: HUDPaint(.accent))
        case .text:
            return .caption(frame, size: 14, alignment: .center)
        case .icon:
            return .languageIcon(frame)
        default:
            return .box(frame, corner: 8, fill: HUDPaint(.language))
        }
    }

    private func dragEnded(_ value: DragGesture.Value, zoom: CGFloat, origin: CGPoint) {
        let point = designPoint(value.location, zoom: zoom, origin: origin)
        defer {
            drag = nil
            guideX = false
            guideY = false
        }
        guard let drag else { return }
        switch drag {
        case .idle:
            break
        case let .move(_, _, _, before), let .resize(_, _, _, before), let .rotate(_, _, before):
            finish(from: before)
        case let .shape(id, anchor, before):
            if let layer = draft.layers.first(where: { $0.id == id }), layer.width < 6 && layer.height < 6 {
                let size = defaultSize(layer.kind)
                update(id) { $0.frame = CGRect(x: anchor.x - size.width / 2, y: anchor.y - size.height / 2,
                                               width: size.width, height: size.height) }
            }
            tool = .select
            finish(from: before)
        case let .line(id, anchor, before):
            if hypot(point.x - anchor.x, point.y - anchor.y) < 2 {
                draft = before
                selection = nil
            } else {
                selection = id
                finish(from: before)
            }
        case let .draw(points, before):
            guard points.count > 0 else { return }
            let layer = HUDGeometry.stroke(HUDGeometry.simplify(points, tolerance: 0.35 / max(zoom, 1)),
                                           paint: penPaint, width: penWidth)
            draft.layers.append(layer)
            finish(from: before)
        case let .place(spot):
            chooseImage { png in
                guard let id = appearance.addDesignImage(png), let picture = NSImage(data: png) else { return }
                let before = draft
                let longest = max(picture.size.width, picture.size.height, 1)
                let size = CGSize(width: 64 * picture.size.width / longest, height: 64 * picture.size.height / longest)
                var layer = HUDLayer(kind: .image, frame: CGRect(x: spot.x - size.width / 2, y: spot.y - size.height / 2,
                                                                 width: size.width, height: size.height))
                layer.imageID = id
                draft.layers.append(layer)
                selection = layer.id
                tool = .select
                finish(from: before)
            }
        }
    }

    private func defaultSize(_ kind: HUDLayer.Kind) -> CGSize {
        switch kind {
        case .text: return CGSize(width: 120, height: 28)
        case .icon: return CGSize(width: 30, height: 30)
        case .ellipse: return CGSize(width: 36, height: 36)
        default: return CGSize(width: 80, height: 40)
        }
    }

    // MARK: Editing and history

    private func update(_ id: UUID, _ change: (inout HUDLayer) -> Void) {
        guard let index = draft.layers.firstIndex(where: { $0.id == id }) else { return }
        change(&draft.layers[index])
    }

    /// Ends a gesture: one undo step for the whole drag, then save.
    private func finish(from before: HUDDesign) {
        draft.normalize()
        guard draft != before else { return }
        undoStack.append(before)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
        lastEdit = .distantPast
        appearance.updateDesign(draft)
    }

    /// An edit from the inspector. Quick successive edits (a slider, typing) undo together.
    private func edit(_ change: (inout HUDDesign) -> Void) {
        var next = draft
        change(&next)
        guard next != draft else { return }
        let now = Date()
        if now.timeIntervalSince(lastEdit) > 0.6 {
            undoStack.append(draft)
            if undoStack.count > 200 { undoStack.removeFirst() }
            redoStack.removeAll()
        }
        lastEdit = now
        draft = next
        appearance.updateDesign(next)
    }

    private func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(draft)
        restore(previous)
    }

    private func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(draft)
        restore(next)
    }

    private func restore(_ design: HUDDesign) {
        draft = design
        lastEdit = .distantPast
        if let selection, !design.layers.contains(where: { $0.id == selection }) { self.selection = nil }
        appearance.updateDesign(design)
    }

    private func editLayer(_ id: UUID, _ change: @escaping (inout HUDLayer) -> Void) {
        edit { design in
            guard let index = design.layers.firstIndex(where: { $0.id == id }) else { return }
            change(&design.layers[index])
        }
    }

    private func layerValue<Value>(_ id: UUID, _ keyPath: WritableKeyPath<HUDLayer, Value>, _ fallback: Value) -> Binding<Value> {
        Binding(get: { draft.layers.first { $0.id == id }?[keyPath: keyPath] ?? fallback },
                set: { value in editLayer(id) { $0[keyPath: keyPath] = value } })
    }

    private func textValue<Value>(_ id: UUID, _ keyPath: WritableKeyPath<HUDText, Value>) -> Binding<Value> {
        Binding(get: { (draft.layers.first { $0.id == id }?.text ?? HUDText())[keyPath: keyPath] },
                set: { value in editLayer(id) { layer in
                    var text = layer.text ?? HUDText()
                    text[keyPath: keyPath] = value
                    layer.text = text
                } })
    }

    private func optionalPaint(_ id: UUID, _ keyPath: WritableKeyPath<HUDLayer, HUDPaint?>,
                               fallback: HUDPaint) -> (on: Binding<Bool>, paint: Binding<HUDPaint>) {
        let on = Binding(get: { draft.layers.first { $0.id == id }?[keyPath: keyPath] != nil },
                         set: { enabled in editLayer(id) { $0[keyPath: keyPath] = enabled ? fallback : nil } })
        let paint = Binding(get: { draft.layers.first { $0.id == id }?[keyPath: keyPath] ?? fallback },
                            set: { value in editLayer(id) { $0[keyPath: keyPath] = value } })
        return (on, paint)
    }

    private func deleteSelection() {
        guard let selection else { return }
        edit { $0.layers.removeAll { $0.id == selection } }
        lastEdit = .distantPast
        self.selection = nil
    }

    private func duplicateSelection() {
        guard var copy = selectedLayer else { return }
        copy.id = UUID()
        copy.x += 8
        copy.y += 8
        lastEdit = .distantPast
        edit { design in
            guard design.layers.count < HUDDesign.maxLayers else { return }
            design.layers.append(copy)
        }
        selection = copy.id
    }

    private func moveSelection(by step: Int) {
        guard let selection else { return }
        lastEdit = .distantPast
        edit { design in
            guard let index = design.layers.firstIndex(where: { $0.id == selection }) else { return }
            let target = min(max(index + step, 0), design.layers.count - 1)
            guard target != index else { return }
            design.layers.swapAt(index, target)
        }
    }

    // MARK: Inspector

    private var inspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let layer = selectedLayer {
                    layerInspector(layer)
                } else {
                    designInspector
                }
                Divider()
                layerList
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(panel.opacity(0.55))
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
    }

    private var designInspector: some View {
        VStack(alignment: .leading, spacing: 12) {
            header("Khung thông báo")
            HStack(spacing: 10) {
                numberField("R", Binding(get: { draft.width }, set: { value in edit { $0.width = value; $0.normalize() } }),
                            help: "Rộng")
                numberField("C", Binding(get: { draft.height }, set: { value in edit { $0.height = value; $0.normalize() } }),
                            help: "Cao")
            }
            Text("Rộng 40–480 pt, cao 30–320 pt. Phần vẽ ra ngoài khung sẽ bị cắt.")
                .font(.system(size: 11)).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
            Menu("Bắt đầu lại từ mẫu") {
                ForEach(HUDTemplate.allCases) { template in
                    Button(template.title) {
                        let fresh = template.design()
                        lastEdit = .distantPast
                        edit { design in
                            design.width = fresh.width
                            design.height = fresh.height
                            design.layers = fresh.layers
                        }
                        selection = nil
                    }
                }
            }
            .fixedSize()
            if tool == .pen || tool == .line {
                Divider()
                header("Nét bút")
                paintRow("Màu", $penPaint)
                slider("Độ dày", value: $penWidth, range: 0.5...20, step: 0.5, formatted: penWidth.formatted() + " pt")
            }
        }
    }

    private func layerInspector(_ layer: HUDLayer) -> some View {
        let id = layer.id
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(layer.kind.title, systemImage: layer.kind.symbol).font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(action: duplicateSelection) { Image(systemName: "plus.square.on.square") }
                    .help("Nhân bản (⌘D)").accessibilityLabel("Nhân bản lớp")
                    .keyboardShortcut("d", modifiers: .command)
                Button(action: deleteSelection) { Image(systemName: "trash") }
                    .help("Xoá (⌘⌫)").accessibilityLabel("Xoá lớp")
                    .keyboardShortcut(.delete, modifiers: .command)
            }
            if layer.kind == .text { textControls(id) }
            if layer.kind.hasFill {
                if layer.kind == .text || layer.kind == .icon {
                    paintRow(layer.kind == .text ? "Màu chữ" : "Màu V/E", layerPaint(id, \.fill, HUDPaint(.contrast)))
                } else {
                    let fill = optionalPaint(id, \.fill, fallback: HUDPaint(.language))
                    Toggle("Tô màu", isOn: fill.on).font(.system(size: 12))
                    if layer.fill != nil { paintRow("Màu tô", fill.paint) }
                }
            }
            if layer.kind.hasStroke {
                let stroke = optionalPaint(id, \.stroke, fallback: HUDPaint(.contrast))
                Toggle(layer.kind == .path ? "Nét" : "Viền", isOn: stroke.on).font(.system(size: 12))
                if layer.stroke != nil {
                    paintRow("Màu nét", stroke.paint)
                    slider("Độ dày", value: layerValue(id, \.lineWidth, 2), range: 0.5...20, step: 0.5,
                           formatted: layer.lineWidth.formatted() + " pt")
                }
            }
            if layer.kind.hasCorner {
                slider("Bo góc", value: layerValue(id, \.corner, 0), range: 0...max(1, min(layer.width, layer.height) / 2),
                       step: 0.5, formatted: min(layer.corner, min(layer.width, layer.height) / 2).formatted(.number.precision(.fractionLength(0))) + " pt")
            }
            Divider()
            header("Vị trí")
            HStack(spacing: 10) {
                numberField("X", layerValue(id, \.x, 0), help: "Cách mép trái")
                numberField("Y", layerValue(id, \.y, 0), help: "Cách mép trên")
            }
            HStack(spacing: 10) {
                numberField("R", layerValue(id, \.width, 1), help: "Rộng")
                numberField("C", layerValue(id, \.height, 1), help: "Cao")
            }
            HStack(spacing: 6) {
                Button("Giữa ngang") { editLayer(id) { $0.x = draft.width / 2 - $0.width / 2 } }
                Button("Giữa dọc") { editLayer(id) { $0.y = draft.height / 2 - $0.height / 2 } }
                Button("Phủ khung") { editLayer(id) { $0.frame = CGRect(origin: .zero, size: draft.size); $0.rotation = 0 } }
            }
            .controlSize(.small)
            slider("Xoay", value: layerValue(id, \.rotation, 0), range: -180...180, step: 1,
                   formatted: layer.rotation.formatted(.number.precision(.fractionLength(0))) + "°")
            slider("Độ đậm", value: layerValue(id, \.opacity, 1), range: 0...1, step: 0.05,
                   formatted: layer.opacity.formatted(.percent.precision(.fractionLength(0))))
            Toggle("Đổ bóng nhẹ", isOn: layerValue(id, \.shadow, false)).font(.system(size: 12))
            Divider()
            header("Hiện khi")
            Picker("Hiện khi", selection: layerValue(id, \.languages, .both)) {
                ForEach(HUDLanguages.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden().pickerStyle(.segmented)
            HStack(spacing: 6) {
                Button { moveSelection(by: 1) } label: { Label("Lên trên", systemImage: "arrow.up") }
                    .disabled(draft.layers.last?.id == id)
                Button { moveSelection(by: -1) } label: { Label("Xuống dưới", systemImage: "arrow.down") }
                    .disabled(draft.layers.first?.id == id)
            }
            .controlSize(.small)
        }
    }

    private func layerPaint(_ id: UUID, _ keyPath: WritableKeyPath<HUDLayer, HUDPaint?>, _ fallback: HUDPaint) -> Binding<HUDPaint> {
        Binding(get: { draft.layers.first { $0.id == id }?[keyPath: keyPath] ?? fallback },
                set: { value in editLayer(id) { $0[keyPath: keyPath] = value } })
    }

    private func textControls(_ id: UUID) -> some View {
        let content = textValue(id, \.content)
        return VStack(alignment: .leading, spacing: 10) {
            Picker("Nội dung", selection: content) {
                ForEach(HUDTextContent.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .font(.system(size: 12))
            if content.wrappedValue == .custom {
                labeled("Tiếng Việt", TextField("Khi chuyển sang tiếng Việt", text: textValue(id, \.vietnamese)))
                labeled("Tiếng Anh", TextField("Khi chuyển sang tiếng Anh", text: textValue(id, \.english)))
            }
            HStack {
                Picker("Kiểu chữ", selection: textValue(id, \.font)) {
                    ForEach(HUDFont.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                Picker("Độ đậm", selection: textValue(id, \.weight)) {
                    ForEach(HUDWeight.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
            }
            slider("Cỡ chữ", value: textValue(id, \.size), range: 6...96, step: 1,
                   formatted: textValue(id, \.size).wrappedValue.formatted(.number.precision(.fractionLength(0))) + " pt")
            Picker("Canh chữ", selection: textValue(id, \.alignment)) {
                ForEach(HUDTextAlignment.allCases, id: \.self) { alignment in
                    Image(systemName: alignment.symbol).tag(alignment).accessibilityLabel(alignment.title)
                }
            }
            .labelsHidden().pickerStyle(.segmented)
        }
    }

    private func labeled<Field: View>(_ title: String, _ field: Field) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 11)).foregroundColor(muted)
            field.textFieldStyle(.roundedBorder).font(.system(size: 12))
        }
    }

    private var layerList: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                header("Các lớp")
                Spacer()
                Text("\(draft.layers.count)/\(HUDDesign.maxLayers)").font(.system(size: 11).monospacedDigit()).foregroundColor(muted)
            }
            if draft.layers.isEmpty {
                Text("Chưa có lớp nào.").font(.system(size: 12)).foregroundColor(muted)
            }
            ForEach(draft.layers.reversed()) { layer in layerRow(layer) }
        }
    }

    private func layerName(_ layer: HUDLayer) -> String {
        guard layer.kind == .text, let text = layer.text else { return layer.kind.title }
        let words = text.string(appearance.settings, mode).trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? layer.kind.title : "“" + words + "”"
    }

    private func layerRow(_ layer: HUDLayer) -> some View {
        let selected = selection == layer.id
        return HStack(spacing: 8) {
            Image(systemName: layer.kind.symbol).frame(width: 16)
            Text(layerName(layer)).lineLimit(1)
            Spacer(minLength: 4)
            if layer.languages != .both {
                Text(layer.languages == .vietnamese ? "VI" : "EN")
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(rule))
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(selected ? accent.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        .opacity(layer.languages.includes(mode) ? 1 : 0.5)
        .contentShape(Rectangle())
        .onTapGesture {
            tool = .select
            selection = layer.id
            if !layer.languages.includes(mode) { mode = mode == .english ? .vietnamese : .english }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Controls

    private func paintRow(_ title: String, _ paint: Binding<HUDPaint>) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 12)).lineLimit(1).fixedSize()
            Spacer(minLength: 4)
            Picker(title, selection: paint.source) {
                ForEach(HUDPaintSource.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden().frame(width: 116)
            if paint.wrappedValue.source == .fixed {
                ColorPicker(title, selection: Binding(get: { paint.wrappedValue.color.color }, set: { color in
                    guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                    paint.wrappedValue.color = RGB(red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent)
                }), supportsOpacity: false)
                .labelsHidden()
                .frame(width: 40)
            }
        }
    }

    private func numberField(_ title: String, _ value: Binding<Double>, help: String) -> some View {
        HStack(spacing: 4) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundColor(muted).frame(width: 12, alignment: .leading)
            TextField(help, value: value, format: .number.precision(.fractionLength(0...1)))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12).monospacedDigit())
        }
        .help(help)
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                        step: Double, formatted: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.system(size: 12))
                Spacer()
                Text(formatted).font(.system(size: 11).monospacedDigit()).foregroundColor(muted)
            }
            Slider(value: value, in: range, step: step, label: { Text(title) })
                .labelsHidden()
                .accessibilityValue(formatted)
        }
    }
}
