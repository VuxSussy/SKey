// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import SwiftUI

enum SettingsPage: String, CaseIterable {
    case theme, notification, icons, shortcut

    var title: String {
        switch self {
        case .theme: return "Giao diện"
        case .notification: return "Thông báo"
        case .icons: return "Biểu tượng"
        case .shortcut: return "Phím tắt"
        }
    }

    var detail: String {
        switch self {
        case .theme: return "Chọn bảng màu cho SKey hoặc phối màu riêng."
        case .notification: return "Chỉnh cách thông báo xuất hiện khi đổi ngôn ngữ."
        case .icons: return "Đặt ảnh và nhãn riêng cho từng ngôn ngữ."
        case .shortcut: return "Đổi giữa tiếng Việt và tiếng Anh bằng bàn phím."
        }
    }

    var symbol: String {
        switch self {
        case .theme: return "paintpalette"
        case .notification: return "rectangle.on.rectangle"
        case .icons: return "character"
        case .shortcut: return "keyboard"
        }
    }
}

final class SettingsStatus: ObservableObject {
    @Published var page: SettingsPage = .theme
    @Published var mode: Mode = .english
    @Published var shortcutReady = false
    @Published var permissionGranted = false
    @Published var layoutActive = true
    @Published var error: String?
}

struct SettingsView: View {
    @ObservedObject var appearance: AppearanceStore
    @ObservedObject var status: SettingsStatus
    let previewHUD: (Mode) -> Void
    let chooseIcon: (Mode) -> Void
    let enableShortcut: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var previewMode: Mode = .vietnamese
    @State private var namingPalette = false
    @State private var paletteName = ""

    private var page: SettingsPage { status.page }
    private var dark: Bool { colorScheme == .dark }
    private var accent: Color { appearance.settings.palette.accent.color }
    private var background: Color { RGB(dark ? 0x181D1E : 0xFAFBF9).color }
    private var sidebarBackground: Color { RGB(dark ? 0x202627 : 0xEDF1ED).color }
    private var previewBackground: Color { RGB(dark ? 0x1D2324 : 0xF2F5F1).color }
    private var muted: Color { RGB(dark ? 0xB0B9B7 : 0x525C59).color }
    private var rule: Color { Color.primary.opacity(dark ? 0.12 : 0.1) }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 170)
            Rectangle().fill(rule).frame(width: 1)
            editor
            Rectangle().fill(rule).frame(width: 1)
            preview.frame(width: 254)
        }
        .background(background)
        .tint(accent)
        .accentColor(accent)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 25) {
            HStack(spacing: 10) {
                Image(nsImage: NSImage(named: "SussyDev") ?? NSApplication.shared.applicationIconImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                Text("SKey").font(.system(size: 21, weight: .semibold)).tracking(-0.6)
            }
            .padding(.leading, 8)
            VStack(spacing: 5) {
                ForEach(SettingsPage.allCases, id: \.self) { item in
                    Button {
                        status.page = item
                    } label: {
                        Label(item.title, systemImage: item.symbol)
                            .font(.system(size: 13, weight: page == item ? .semibold : .medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 10)
                            .foregroundColor(page == item ? .primary : muted)
                            .background {
                                if page == item {
                                    RoundedRectangle(cornerRadius: 8).fill(accent.opacity(dark ? 0.27 : 0.17))
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(page == item ? .isSelected : [])
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Text(status.mode.glyph)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundColor(appearance.settings.background(status.mode).foreground)
                    .frame(width: 24, height: 24)
                    .background(appearance.settings.background(status.mode).color,
                                in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Đang sử dụng").font(.caption).foregroundColor(muted)
                    Text(status.mode.title).font(.system(size: 12, weight: .semibold))
                }
            }
            .padding(.leading, 8)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 24)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(sidebarBackground)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(page.title)
                    .font(.system(size: 32, weight: .semibold))
                    .tracking(-0.9)
                    .accessibilityAddTraits(.isHeader)
                Text(page.detail).font(.system(size: 13)).foregroundColor(muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 27)
            .padding(.top, 25)
            .padding(.bottom, 21)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let error = status.error {
                        HStack(alignment: .top) {
                            Label(error, systemImage: "exclamationmark.circle")
                                .font(.system(size: 12))
                            Spacer(minLength: 4)
                            Button("Đóng") { status.error = nil }.font(.system(size: 12))
                        }
                        Divider()
                    }
                    switch page {
                    case .theme: themeEditor
                    case .notification: notificationEditor
                    case .icons: iconEditor
                    case .shortcut: shortcutEditor
                    }
                }
                .padding(.horizontal, 27)
                .padding(.vertical, 22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(page)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var themeEditor: some View {
        Group {
            VStack(alignment: .leading, spacing: 10) {
                section("Chế độ hiển thị")
                Picker("Chế độ hiển thị", selection: $appearance.settings.window) {
                    ForEach(WindowAppearance.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden().pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 10) {
                section("Bảng màu")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 86), spacing: 8)], spacing: 8) {
                    ForEach(ThemePreset.all) { preset in
                        presetButton(preset)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    section("Màu tùy chỉnh")
                    Spacer()
                    if !ThemePreset.all.contains(where: { $0.palette == appearance.settings.palette }) {
                        Button("Đặt lại màu") { appearance.settings.palette = ThemePreset.all[0].palette }
                            .controlSize(.small)
                    }
                }
                colorRow("Màu nhấn giao diện", \.accent)
                Divider()
                colorRow("Nền thông báo tiếng Việt", \.vietnamese)
                Divider()
                colorRow("Nền thông báo tiếng Anh", \.english)
            }

            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    section("Bảng màu cá nhân")
                    Spacer()
                    Button("Lưu bảng màu…") {
                        paletteName = ""
                        namingPalette = true
                    }
                    .popover(isPresented: $namingPalette) { paletteNameEditor }
                }
                if !appearance.savedPalettes.isEmpty {
                    ForEach(appearance.savedPalettes) { saved in
                        HStack(spacing: 8) {
                            Circle().fill(saved.palette.accent.color).frame(width: 10, height: 10)
                            Text(saved.name).font(.system(size: 13)).lineLimit(1)
                            Spacer()
                            if saved.palette == appearance.settings.palette {
                                Image(systemName: "checkmark").accessibilityLabel("Đang dùng")
                            }
                            Button("Dùng") { appearance.settings.palette = saved.palette.clamped }
                                .disabled(saved.palette == appearance.settings.palette)
                                .accessibilityLabel("Dùng bảng màu " + saved.name)
                            Button {
                                appearance.removePalette(id: saved.id)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .accessibilityLabel("Xóa bảng màu " + saved.name)
                            .help("Xóa bảng màu " + saved.name)
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private var paletteNameEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Tên bảng màu", text: $paletteName, prompt: Text("Tên bảng màu"))
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Hủy") { namingPalette = false }.keyboardShortcut(.cancelAction)
                Button("Lưu") {
                    appearance.savePalette(named: paletteName)
                    namingPalette = false
                }
                .keyboardShortcut(.defaultAction)
                .disabled(paletteName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .frame(width: 235)
    }

    private func presetButton(_ preset: ThemePreset) -> some View {
        let selected = appearance.settings.palette == preset.palette
        let colors = [preset.palette.accent, preset.palette.vietnamese, preset.palette.english]
        return Button {
            appearance.settings.palette = preset.palette
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 4) {
                    ForEach(colors.indices, id: \.self) { index in
                        Circle().fill(colors[index].color)
                            .frame(width: 12, height: 12)
                    }
                    Spacer(minLength: 0)
                    if selected { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)) }
                }
                Text(preset.name).font(.system(size: 11, weight: .medium)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(9)
            .background(selected ? accent.opacity(0.13) : sidebarBackground,
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? accent.opacity(0.7) : rule))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(preset.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var notificationEditor: some View {
        Group {
            HStack {
                section("Hiện khi đổi ngôn ngữ")
                Spacer()
                Toggle("Hiện khi đổi ngôn ngữ", isOn: $appearance.settings.hud.enabled)
                    .labelsHidden().toggleStyle(.switch)
            }

            VStack(alignment: .leading, spacing: 11) {
                VStack(alignment: .leading, spacing: 8) {
                    section("Kiểu hiển thị")
                    HStack(spacing: 8) {
                        ForEach(HUDStyle.allCases, id: \.self) { style in
                            styleButton(style)
                        }
                    }
                }
                HStack {
                    Text("Vị trí").font(.system(size: 13))
                    Spacer()
                    Picker("Vị trí", selection: $appearance.settings.hud.position) {
                        ForEach(HUDPosition.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
                Divider()
                slider("Kích thước", value: $appearance.settings.hud.scale,
                       range: 0.75...1.5, step: 0.05,
                       formatted: appearance.settings.hud.scale.formatted(.percent.precision(.fractionLength(0))))
                Divider()
                slider("Thời gian hiện", value: $appearance.settings.hud.duration,
                       range: 0.4...3, step: 0.1,
                       formatted: appearance.settings.hud.duration.formatted(.number.precision(.fractionLength(1))) + " s")
                Divider()
                Toggle("Mờ dần khi biến mất", isOn: $appearance.settings.hud.fade)
                    .font(.system(size: 13))
            }
            .disabled(!appearance.settings.hud.enabled)
            HStack {
                Spacer()
                Button("Đặt lại thông báo") { appearance.settings.hud = HUDOptions() }
                    .controlSize(.small)
                    .disabled(appearance.settings.hud == HUDOptions())
            }
        }
    }

    private func styleButton(_ style: HUDStyle) -> some View {
        let selected = style == appearance.settings.hud.style
        return Button {
            appearance.settings.hud.style = style
        } label: {
            VStack(spacing: 7) {
                Image(systemName: style.symbol).font(.system(size: 17, weight: .medium))
                Text(style.title).font(.system(size: 11, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(selected ? accent.opacity(0.13) : sidebarBackground,
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? accent.opacity(0.7) : rule))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var iconEditor: some View {
        Group {
            VStack(alignment: .leading, spacing: 10) {
                section("Biểu tượng thanh menu")
                Picker("Biểu tượng thanh menu", selection: $appearance.settings.menuMark) {
                    ForEach(MenuMark.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden().pickerStyle(.segmented)
                Toggle("Dùng ảnh riêng trong thông báo", isOn: $appearance.settings.showHUDIcon)
                    .font(.system(size: 13))
            }
            Divider()
            iconRow(.vietnamese, text: $appearance.settings.vietnameseLabel)
            Divider()
            iconRow(.english, text: $appearance.settings.englishLabel)
        }
    }

    private func iconRow(_ mode: Mode, text: Binding<String>) -> some View {
        let icon = appearance.icon(mode)
        let color = appearance.settings.background(mode)
        let caption = Binding(get: { text.wrappedValue }, set: { text.wrappedValue = String($0.prefix(28)) })
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Group {
                    if let icon {
                        Image(nsImage: icon).resizable().scaledToFit().padding(5)
                    } else {
                        Text(mode.glyph).font(.system(size: 16, weight: .bold, design: .rounded))
                    }
                }
                .foregroundColor(color.foreground)
                .frame(width: 34, height: 34)
                .background(color.color, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
                section(mode.title)
                Spacer(minLength: 4)
                if icon != nil {
                    Button("Bỏ ảnh") { appearance.setIcon(nil, for: mode) }
                        .accessibilityLabel("Bỏ ảnh " + mode.title)
                }
                Button("Chọn ảnh…") { chooseIcon(mode) }
                    .accessibilityLabel("Chọn ảnh " + mode.title)
            }
            HStack {
                Text("Nhãn thông báo").font(.system(size: 12)).foregroundColor(muted)
                TextField("Nhãn thông báo " + mode.title, text: caption, prompt: Text(mode.title))
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    private var shortcutEditor: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                keycap("⌘", name: "Command")
                keycap("⇧", name: "Shift")
            }
            Text(status.shortcutReady ? "Phím tắt đã sẵn sàng." :
                    status.permissionGranted ? "SKey chưa nhận được sự kiện bàn phím. Kiểm tra Giám sát đầu vào và thử lại." :
                    "Cấp quyền Trợ năng cho SKey để bộ gõ nhận phím tắt.")
                .font(.system(size: 13))
                .fixedSize(horizontal: false, vertical: true)
            Text("Nhấn Command và Shift, ngôn ngữ đổi ngay khi bạn thả một trong hai phím. Giữ một phím và nhấn lại phím kia để đổi tiếp.")
                .font(.system(size: 12)).foregroundColor(muted)
                .fixedSize(horizontal: false, vertical: true)
            if !status.layoutActive {
                Text("Chọn bàn phím ABC trong menu nguồn nhập của macOS để bật bộ gõ SKey.")
                    .font(.system(size: 12)).foregroundColor(muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !status.shortcutReady {
                HStack {
                    Button(status.permissionGranted ? "Kiểm tra quyền bàn phím" : "Yêu cầu quyền Trợ năng", action: enableShortcut)
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                        Link("Mở cài đặt quyền", destination: url)
                    }
                }
            }
        }
    }

    private func keycap(_ glyph: String, name: String) -> some View {
        Text(glyph)
            .font(.system(size: 24, weight: .medium))
            .frame(width: 48, height: 46)
            .background(sidebarBackground, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(rule))
            .accessibilityLabel(name)
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 13) {
            section("Xem trước")
            Picker("Ngôn ngữ xem trước", selection: $previewMode) {
                Text("Tiếng Việt").tag(Mode.vietnamese)
                Text("Tiếng Anh").tag(Mode.english)
            }
            .labelsHidden().pickerStyle(.segmented)
            previewScreen
            Button {
                previewHUD(previewMode)
            } label: {
                Label("Thử trên màn hình", systemImage: "display")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .disabled(!appearance.settings.hud.enabled)
            Text("Xem thử mà không đổi ngôn ngữ.")
                .font(.system(size: 11))
                .foregroundColor(muted)
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.top, 30)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(previewBackground)
    }

    private var previewScreen: some View {
        GeometryReader { geometry in
            let frame = CGRect(origin: .zero, size: geometry.size)
            let settings = appearance.settings
            let scale = 0.61 * settings.hud.scale
            let badge = settings.hud.style.size
            let size = CGSize(width: badge.width * scale, height: badge.height * scale)
            let origin = settings.hud.position.origin(size: size, in: frame, margin: 19)
            ZStack(alignment: .top) {
                LinearGradient(colors: [RGB(dark ? 0x1E3133 : 0xDCE6E3).color, accent.opacity(dark ? 0.27 : 0.22)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [accent.opacity(dark ? 0.55 : 0.33), .clear],
                               center: .bottomTrailing, startRadius: 2, endRadius: frame.width * 0.9)
                HStack(spacing: 5) {
                    Image(systemName: "apple.logo").font(.system(size: 9, weight: .semibold))
                    Capsule().frame(width: 20, height: 2).opacity(0.35)
                    Spacer()
                    menuPreview(previewMode)
                }
                .foregroundColor(Color.primary.opacity(0.65))
                .padding(.horizontal, 9)
                .frame(height: 17)
                .background(previewBackground.opacity(0.8))
                if settings.hud.enabled {
                    HUDBadge(settings: settings, mode: previewMode, icon: appearance.icon(previewMode), scale: scale)
                        .shadow(color: .black.opacity(0.22), radius: 6, x: 0, y: 3)
                        .position(x: origin.x + size.width / 2, y: frame.height - origin.y - size.height / 2)
                } else {
                    Text("Thông báo đã tắt")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.primary)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
        }
        .frame(height: 169)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(rule))
        .accessibilityLabel("Màn hình xem trước")
    }

    private func menuPreview(_ mode: Mode) -> some View {
        Group {
            if appearance.settings.menuMark == .image, let icon = appearance.icon(mode) {
                Image(nsImage: icon).resizable().scaledToFit().frame(width: 12, height: 12)
            } else {
                Text(mode.menuTitle(appearance.settings.menuMark))
                    .font(.system(size: 9, weight: .bold, design: .rounded))
            }
        }
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.system(size: 14, weight: .semibold)).accessibilityAddTraits(.isHeader)
    }

    private func colorRow(_ title: String, _ keyPath: WritableKeyPath<ThemePalette, RGB>) -> some View {
        let value = Binding<Color>(get: { appearance.settings.palette[keyPath: keyPath].color }, set: { color in
            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
            appearance.settings.palette[keyPath: keyPath] = RGB(red: rgb.redComponent, green: rgb.greenComponent,
                                                        blue: rgb.blueComponent)
        })
        return HStack {
            Text(title).font(.system(size: 13))
            Spacer()
            ColorPicker(title, selection: value, supportsOpacity: false).labelsHidden()
        }
        .frame(minHeight: 32)
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                        step: Double, formatted: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.system(size: 13))
                Spacer()
                Text(formatted).font(.system(size: 12).monospacedDigit()).foregroundColor(muted)
            }
            Slider(value: value, in: range, step: step, label: { Text(title) })
                .labelsHidden()
                .accessibilityValue(formatted)
        }
    }
}
