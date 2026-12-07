// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import Carbon
import SwiftUI

enum SettingsPage: String, CaseIterable {
    case typing, shortcut, apps, theme, notification, icons

    var title: String {
        switch self {
        case .typing: return "Kiểu gõ"
        case .shortcut: return "Phím tắt"
        case .apps: return "Ứng dụng"
        case .theme: return "Giao diện"
        case .notification: return "Thông báo"
        case .icons: return "Biểu tượng"
        }
    }

    var detail: String {
        switch self {
        case .typing: return "Chọn cách gõ dấu và cách SKey sửa chữ khi bạn gõ."
        case .shortcut: return "Đổi giữa tiếng Việt và tiếng Anh bằng bàn phím."
        case .apps: return "Đặt ngôn ngữ và cách gửi phím riêng cho từng ứng dụng."
        case .theme: return "Chọn bảng màu cho SKey hoặc phối màu riêng."
        case .notification: return "Chỉnh cách thông báo xuất hiện khi đổi ngôn ngữ."
        case .icons: return "Một ảnh cho mỗi ngôn ngữ, dùng ở thanh menu, thông báo và cài đặt."
        }
    }

    var symbol: String {
        switch self {
        case .typing: return "character.cursor.ibeam"
        case .shortcut: return "keyboard"
        case .apps: return "square.grid.2x2"
        case .theme: return "paintpalette"
        case .notification: return "rectangle.on.rectangle"
        case .icons: return "photo"
        }
    }
}

final class SettingsStatus: ObservableObject {
    @Published var page: SettingsPage = .typing
    @Published var mode: Mode = .english
    @Published var shortcutReady = false
    @Published var permissionGranted = false
    @Published var layoutActive = true
    @Published var error: String?
    /// The drawn notification picked in the list, for editing, copying or removing.
    @Published var focusedDesign: UUID?
}

struct SettingsView: View {
    @ObservedObject var appearance: AppearanceStore
    @ObservedObject var input: InputPreferencesStore
    @ObservedObject var status: SettingsStatus
    let previewHUD: (Mode) -> Void
    let chooseIcon: (Mode, IconDestination) -> Void
    let chooseAppIcon: () -> Void
    let chooseEffectFile: (EffectAsset) -> Void
    let addApp: () -> Void
    let enableShortcut: () -> Void
    let repairPermission: () -> Void
    let openDesigner: (UUID) -> Void
    let importDesign: () -> Void
    let exportDesign: (UUID) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var previewMode: Mode = .vietnamese
    @State private var previewStart = Date()
    @State private var recorder: Any?
    @State private var sample = ""
    @State private var namingPalette = false
    @State private var paletteName = ""
    @State private var designToDelete: HUDDesign?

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
            sidebar.frame(width: appearance.settings.density.sidebarWidth)
            Rectangle().fill(rule).frame(width: 1)
            editor
            Rectangle().fill(rule).frame(width: 1)
            preview.frame(width: appearance.settings.density.previewWidth)
        }
        .background(background)
        .tint(accent)
        .accentColor(accent)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 25) {
            HStack(spacing: 10) {
                Image(nsImage: appearance.appIconImage ?? NSImage(named: "SussyDev") ?? NSApplication.shared.applicationIconImage)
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
                languageMark(status.mode, side: 24, corner: 6)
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
            .padding(.horizontal, appearance.settings.density.editorInset)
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
                    case .typing: typingEditor
                    case .shortcut: shortcutEditor
                    case .apps: appsEditor
                    case .theme: themeEditor
                    case .notification: notificationEditor
                    case .icons: iconEditor
                    }
                }
                .padding(.horizontal, appearance.settings.density.editorInset)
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
                section("Mật độ bố cục")
                Picker("Mật độ bố cục", selection: $appearance.settings.density) {
                    ForEach(DashboardDensity.allCases, id: \.self) { Text($0.title).tag($0) }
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

            VStack(alignment: .leading, spacing: 12) {
                section("Kiểu hiển thị")
                HStack(spacing: 8) {
                    ForEach(HUDStyle.allCases, id: \.self) { style in styleButton(style) }
                }
                if appearance.settings.hud.style == .custom {
                    designControls
                } else {
                    Picker("Nội dung", selection: $appearance.settings.hud.presentation.content) {
                        ForEach(HUDContent.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden().pickerStyle(.segmented)
                }

                slider("Kích thước thông báo", value: $appearance.settings.hud.scale,
                       range: 0.65...1.75, step: 0.05, formatted: percent(appearance.settings.hud.scale))

                Divider()
                effectControls

                Divider()
                positionControls
                slider("Cách mép màn hình", value: $appearance.settings.hud.presentation.edgeMargin,
                       range: 0...120, step: 2,
                       formatted: appearance.settings.hud.presentation.edgeMargin.formatted(.number.precision(.fractionLength(0))) + " pt")
                    .disabled(appearance.settings.hud.position == .center)

                Divider()
                if appearance.settings.hud.style == .custom {
                    Toggle("Đổ bóng quanh thông báo", isOn: $appearance.settings.hud.typography.shadow)
                        .font(.system(size: 13))
                } else {
                    section("Chi tiết thông báo")
                    slider("Kích thước biểu tượng", value: $appearance.settings.hud.presentation.iconScale,
                           range: 0.7...1.3, step: 0.05, formatted: percent(appearance.settings.hud.presentation.iconScale))
                        .disabled(appearance.settings.hud.presentation.content == .label)
                    slider("Độ bo góc", value: $appearance.settings.hud.presentation.cornerScale,
                           range: 0...1.5, step: 0.05, formatted: percent(appearance.settings.hud.presentation.cornerScale))

                    Divider()
                    typographyControls
                }

                Divider()
                slider("Thời gian hiện", value: $appearance.settings.hud.duration,
                       range: 0.4...3, step: 0.1,
                       formatted: appearance.settings.hud.duration.formatted(.number.precision(.fractionLength(1))) + " s")
                Toggle("Mờ dần khi biến mất", isOn: $appearance.settings.hud.fade)
                    .font(.system(size: 13))
            }
            .disabled(!appearance.settings.hud.enabled)
            HStack {
                Spacer()
                // Resetting keeps the notifications the user drew.
                Button("Đặt lại thông báo") { appearance.settings.hud = freshNotification }
                    .controlSize(.small)
                    .disabled(appearance.settings.hud == freshNotification)
            }
        }
    }

    private var positionControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            section("Vị trí trên màn hình")
            HStack(alignment: .center, spacing: 14) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(32), spacing: 3), count: 3), spacing: 3) {
                    ForEach(HUDPosition.allCases, id: \.self) { position in
                        let selected = position == appearance.settings.hud.position
                        Button {
                            appearance.settings.hud.position = position
                        } label: {
                            Image(systemName: position.symbol)
                                .font(.system(size: 12, weight: .semibold))
                                .frame(width: 32, height: 27)
                                .background(selected ? accent.opacity(0.24) : sidebarBackground,
                                            in: RoundedRectangle(cornerRadius: 5))
                                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(selected ? accent : rule))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(position.title)
                        .accessibilityLabel(position.title)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .frame(width: 102)
                VStack(alignment: .leading, spacing: 6) {
                    Text(appearance.settings.hud.position.title)
                        .font(.system(size: 13, weight: .medium))
                    Picker("Màn hình", selection: $appearance.settings.hud.presentation.screen) {
                        ForEach(HUDScreen.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                }
            }
        }
    }

    private func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)))
    }

    private var freshNotification: HUDOptions {
        var fresh = HUDOptions()
        fresh.designs = appearance.settings.hud.designs
        return fresh
    }

    private func styleButton(_ style: HUDStyle) -> some View {
        let selected = style == appearance.settings.hud.style
        return Button {
            if style == .custom && appearance.settings.hud.designs.designs.isEmpty {
                // Start from the style in use, so the first drawing looks like what the user already had.
                var first = HUDTemplate.matching(appearance.settings.hud.style).design()
                first.name = "Thông báo của tôi"
                status.focusedDesign = appearance.addDesign(first)
            }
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

    // MARK: Drawn notifications

    private var designControls: some View {
        let library = appearance.settings.hud.designs
        let focused = library.design(status.focusedDesign) ?? library.design(for: previewMode)
        return VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 136), spacing: 8)], spacing: 8) {
                ForEach(library.designs) { design in designCard(design, focused: design.id == focused?.id) }
            }
            HStack(spacing: 6) {
                Button {
                    if let focused { openDesigner(focused.id) }
                } label: {
                    Label("Vẽ…", systemImage: "paintbrush.pointed")
                }
                .disabled(focused == nil)
                Menu("Mẫu mới") {
                    ForEach(HUDTemplate.allCases) { template in
                        Button(template.title) {
                            guard let id = appearance.addDesign(template.design()) else { return }
                            status.focusedDesign = id
                            openDesigner(id)
                        }
                    }
                }
                .fixedSize()
                .disabled(library.designs.count >= HUDDesignLibrary.maxDesigns)
                Spacer()
                Menu {
                    Button("Nhân bản") {
                        if let focused { status.focusedDesign = appearance.duplicateDesign(focused.id) }
                    }
                    .disabled(focused == nil || library.designs.count >= HUDDesignLibrary.maxDesigns)
                    Button("Xuất mẫu…") { if let focused { exportDesign(focused.id) } }
                        .disabled(focused == nil)
                    Button("Nhập mẫu…") { importDesign() }
                    Divider()
                    Button("Xoá mẫu…") { designToDelete = focused }
                        .disabled(focused == nil || library.designs.count <= 1)
                } label: {
                    Label("Thêm", systemImage: "ellipsis.circle")
                }
                .fixedSize()
            }
            note("Bấm VI hoặc EN trên một mẫu để dùng mẫu đó khi chuyển sang ngôn ngữ ấy. Nhấp đúp vào mẫu để vẽ.")
        }
        .confirmationDialog("Xoá mẫu “\(designToDelete?.name ?? "")”?",
                            isPresented: Binding(get: { designToDelete != nil }, set: { if !$0 { designToDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Xoá", role: .destructive) {
                if let design = designToDelete { appearance.removeDesign(design.id) }
                status.focusedDesign = nil
                designToDelete = nil
            }
            Button("Huỷ", role: .cancel) { designToDelete = nil }
        } message: {
            Text("Mẫu này và các ảnh chỉ nó dùng sẽ bị xoá hẳn.")
        }
    }

    private func designCard(_ design: HUDDesign, focused: Bool) -> some View {
        let library = appearance.settings.hud.designs
        let mode: Mode = library.design(for: .english)?.id == design.id && library.design(for: .vietnamese)?.id != design.id
            ? .english : .vietnamese
        let scale = min(112 / design.width, 46 / design.height, 1)
        return VStack(alignment: .leading, spacing: 7) {
            ZStack {
                LinearGradient(colors: [RGB(dark ? 0x1E3133 : 0xDCE6E3).color, accent.opacity(dark ? 0.27 : 0.22)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                HUDDesignView(design: design, settings: appearance.settings, mode: mode,
                              icon: appearance.icon(mode, for: .notification),
                              images: appearance.designImages(for: design), scale: scale)
            }
            .frame(height: 58)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            HStack(spacing: 4) {
                Text(design.name).font(.system(size: 11, weight: .medium)).lineLimit(1)
                Spacer(minLength: 2)
                designChip(design.id, .vietnamese)
                designChip(design.id, .english)
            }
        }
        .padding(7)
        .background(focused ? accent.opacity(0.13) : sidebarBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(focused ? accent.opacity(0.7) : rule))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            status.focusedDesign = design.id
            openDesigner(design.id)
        }
        .onTapGesture { status.focusedDesign = design.id }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(design.name)
        .accessibilityAddTraits(focused ? .isSelected : [])
    }

    private func designChip(_ id: UUID, _ mode: Mode) -> some View {
        let used = appearance.settings.hud.designs.design(for: mode)?.id == id
        return Button {
            appearance.assignDesign(id, to: mode)
        } label: {
            Text(mode == .english ? "EN" : "VI")
                .font(.system(size: 9, weight: .bold))
                .frame(width: 22, height: 16)
                .foregroundColor(used ? appearance.settings.palette.accent.foreground : muted)
                .background(used ? accent : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(used ? accent : rule))
        }
        .buttonStyle(.plain)
        .help(used ? "Đang dùng khi chuyển sang \(mode.title.lowercased())" : "Dùng khi chuyển sang \(mode.title.lowercased())")
        .accessibilityLabel("Dùng cho \(mode.title)")
        .accessibilityAddTraits(used ? .isSelected : [])
    }

    // MARK: Typing

    private var typingEditor: some View {
        Group {
            VStack(alignment: .leading, spacing: 10) {
                section("Kiểu gõ")
                HStack(spacing: 8) {
                    ForEach(InputMethod.allCases, id: \.self) { method in methodButton(method) }
                }
                note(input.preferences.example)
                note("Bật nhiều kiểu để gõ kết hợp: chữ Telex và số VNI dùng được cùng lúc.")
            }

            VStack(alignment: .leading, spacing: 10) {
                section("Vị trí dấu thanh")
                Picker("Vị trí dấu thanh", selection: $input.preferences.modernTone) {
                    Text("Kiểu cũ: hòa, thủy, khỏe").tag(false)
                    Text("Kiểu mới: hoà, thuỷ, khoẻ").tag(true)
                }
                .labelsHidden().pickerStyle(.radioGroup)
            }

            VStack(alignment: .leading, spacing: 12) {
                section("Khi gõ")
                option("Kiểm tra chính tả", isOn: $input.preferences.spellCheck,
                       detail: "Như EVKey: từ không thể là tiếng Việt thì không bỏ thêm dấu, nên focus, free, zoom giữ nguyên. Dấu đã bỏ trước đó vẫn giữ.")
                option("Tự khôi phục từ sai chính tả", isOn: $input.preferences.autoRestore,
                       detail: "Khi gõ dấu cách hoặc dấu câu, từ không phải tiếng Việt như tẻminal được trả lại đúng phím đã gõ: terminal.")
                    .disabled(!input.preferences.spellCheck)
                option("Gõ w thành ư", isOn: $input.preferences.standaloneW,
                       detail: "Telex: w → ư, nhw → như. Gõ ww để ra chữ w.")
                    .disabled(!input.preferences.uses(.telex))
                option("Sửa lại từ vừa gõ sau dấu cách", isOn: $input.preferences.restoreAfterSpace,
                       detail: "Lỡ bấm dấu cách hay dấu câu khi chưa bỏ dấu? Xóa lùi rồi gõ tiếp phím dấu, từ trước sẽ được sửa.")
            }

            VStack(alignment: .leading, spacing: 8) {
                section("Gõ thử")
                TextField("Gõ thử tiếng Việt ở đây", text: $sample, prompt: Text("Gõ thử tiếng Việt ở đây"))
                    .textFieldStyle(.roundedBorder)
                note(status.mode == .vietnamese ? "Đang ở chế độ tiếng Việt." :
                        "Đang ở chế độ tiếng Anh. Nhấn " + input.preferences.shortcut.title + " để chuyển sang tiếng Việt.")
            }
        }
    }

    private func methodButton(_ method: InputMethod) -> some View {
        let selected = input.preferences.uses(method)
        let only = selected && input.preferences.methods.count == 1
        return Button {
            input.preferences.set(method, enabled: !selected)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                Text(method.title).font(.system(size: 13, weight: .medium))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(selected ? accent.opacity(0.16) : sidebarBackground, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(selected ? accent.opacity(0.7) : rule))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(only ? "Cần ít nhất một kiểu gõ" : (selected ? "Tắt " : "Bật ") + method.title)
        .accessibilityLabel(method.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func option(_ title: String, isOn: Binding<Bool>, detail: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                Text(detail).font(.system(size: 11)).foregroundColor(muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch)
        }
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundColor(muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Apps

    private var appsEditor: some View {
        Group {
            option("Nhớ ngôn ngữ theo từng ứng dụng", isOn: $input.preferences.rememberPerApp,
                   detail: "Mở lại một ứng dụng, SKey dùng ngôn ngữ bạn dùng ở đó lần trước.")

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    section("Quy tắc riêng")
                    Spacer()
                    Menu("Ứng dụng đang mở") {
                        ForEach(runningApps, id: \.bundleIdentifier) { app in
                            Button(app.localizedName ?? app.bundleIdentifier ?? "") {
                                if let id = app.bundleIdentifier {
                                    input.addRule(bundleID: id, name: app.localizedName ?? id)
                                }
                            }
                        }
                    }
                    .fixedSize()
                    Button("Thêm…", action: addApp)
                }
                if input.preferences.rules.isEmpty {
                    note("Chưa có quy tắc. Thêm một ứng dụng để luôn gõ tiếng Anh trong Terminal, tắt SKey trong game, hoặc sửa lỗi gõ trong app chat.")
                } else {
                    ForEach(input.preferences.rules) { rule in
                        ruleRow(rule)
                        Divider()
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                section("Cách gửi phím")
                ForEach(AppTyping.allCases.dropFirst(), id: \.self) { typing in
                    Text(typing.title + ": " + typing.detail).font(.system(size: 12)).foregroundColor(muted)
                }
            }
        }
    }

    private var runningApps: [NSRunningApplication] {
        let existing = Set(input.preferences.rules.map(\.bundleID))
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil &&
                      $0.bundleIdentifier != Bundle.main.bundleIdentifier && !existing.contains($0.bundleIdentifier!) }
            .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }
    }

    private func ruleRow(_ rule: AppRule) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: appIcon(rule.bundleID)).resizable().frame(width: 26, height: 26)
                .accessibilityHidden(true)
            Text(rule.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
            Spacer(minLength: 6)
            Picker("Ngôn ngữ", selection: ruleBinding(rule.bundleID, \.language)) {
                ForEach(AppLanguage.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden().fixedSize()
            .accessibilityLabel("Ngôn ngữ trong " + rule.name)
            Picker("Cách gửi phím", selection: ruleBinding(rule.bundleID, \.typing)) {
                ForEach(AppTyping.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden().fixedSize()
            .disabled(rule.language == .disabled)
            .accessibilityLabel("Cách gửi phím trong " + rule.name)
            Button {
                input.removeRule(rule.bundleID)
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help("Xóa quy tắc cho " + rule.name)
            .accessibilityLabel("Xóa quy tắc cho " + rule.name)
        }
        .controlSize(.small)
    }

    private func ruleBinding<Value>(_ id: String, _ keyPath: WritableKeyPath<AppRule, Value>) -> Binding<Value> {
        Binding(get: { input.preferences.rule(for: id)![keyPath: keyPath] },
                set: { value in input.updateRule(id) { $0[keyPath: keyPath] = value } })
    }

    private func appIcon(_ bundleID: String) -> NSImage {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return NSWorkspace.shared.icon(for: .applicationBundle)
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    // MARK: Icons

    private var iconEditor: some View {
        Group {
            VStack(alignment: .leading, spacing: 4) {
                section("Ảnh cho từng ngôn ngữ")
                note("Ảnh được dùng ở thanh menu, thông báo, menu SKey và trong cửa sổ cài đặt.")
            }
            iconRow(.vietnamese, destination: .menu)
            Divider()
            iconRow(.english, destination: .menu)

            option("Dùng ảnh khác cho thông báo", isOn: $appearance.settings.icons.separateNotification,
                   detail: "Bật để thông báo đổi ngôn ngữ dùng một bộ ảnh riêng.")
            if appearance.settings.icons.separateNotification {
                iconRow(.vietnamese, destination: .notification)
                iconRow(.english, destination: .notification)
            }
            Toggle("Hiện ảnh trong thông báo", isOn: $appearance.settings.showHUDIcon)
                .font(.system(size: 13))

            Divider()
            VStack(alignment: .leading, spacing: 10) {
                section("Thanh menu")
                Picker("Thanh menu", selection: $appearance.settings.menuMark) {
                    ForEach(MenuMark.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden().pickerStyle(.segmented)
                HStack(spacing: 12) {
                    labeledField("Chữ tiếng Việt", text: $appearance.settings.icons.menuVietnamese, prompt: "VI", limit: 6)
                    labeledField("Chữ tiếng Anh", text: $appearance.settings.icons.menuEnglish, prompt: "EN", limit: 6)
                }
                .disabled(appearance.settings.menuMark == .image || appearance.settings.menuMark == .letter)
                if !appearance.settings.usesMenuImage &&
                    (appearance.hasAnyIcon(.vietnamese) || appearance.hasAnyIcon(.english)) {
                    note("Thanh menu đang hiện chữ nên ảnh của bạn chưa hiện ở đó. Chọn Ảnh hoặc Ảnh + chữ.")
                }
            }

            Divider()
            VStack(alignment: .leading, spacing: 10) {
                section("Nhãn trong thông báo")
                HStack(spacing: 12) {
                    labeledField("Tiếng Việt", text: $appearance.settings.vietnameseLabel, prompt: Mode.vietnamese.title, limit: 28)
                    labeledField("Tiếng Anh", text: $appearance.settings.englishLabel, prompt: Mode.english.title, limit: 28)
                }
            }

            Divider()
            VStack(alignment: .leading, spacing: 10) {
                section("Icon ứng dụng")
                HStack {
                    Picker("Icon ứng dụng", selection: $appearance.settings.icons.appIcon) {
                        ForEach(AppIconChoice.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                    Button("Chọn ảnh riêng…", action: chooseAppIcon)
                }
                note("Đổi icon của SKey trong Finder, Launchpad và cửa sổ này. Sau khi cài bản SKey mới, icon được đặt lại khi SKey mở.")
            }
        }
    }

    private func labeledField(_ title: String, text: Binding<String>, prompt: String, limit: Int) -> some View {
        let limited = Binding(get: { text.wrappedValue }, set: { text.wrappedValue = String($0.prefix(limit)) })
        return VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 12)).foregroundColor(muted)
            TextField(title, text: limited, prompt: Text(prompt)).textFieldStyle(.roundedBorder)
        }
    }

    private func languageMark(_ mode: Mode, side: CGFloat, corner: CGFloat,
                              destination: IconDestination = .menu) -> some View {
        let color = appearance.settings.background(mode)
        return Group {
            if let icon = appearance.icon(mode, for: destination) {
                Image(nsImage: icon).resizable().scaledToFit().padding(side * 0.14)
                    .id("\(mode.rawValue)-\(appearance.iconRevision)")
            } else {
                Text(mode.glyph).font(.system(size: side * 0.48, weight: .bold, design: .rounded))
            }
        }
        .foregroundColor(color.foreground)
        .frame(width: side, height: side)
        .background(color.color, in: RoundedRectangle(cornerRadius: corner))
        .accessibilityHidden(true)
    }

    private func iconRow(_ mode: Mode, destination: IconDestination) -> some View {
        let own = appearance.hasIcon(mode, for: destination) ||
            (destination == .menu && appearance.hasAnyIcon(mode))
        return HStack(spacing: 10) {
            languageMark(mode, side: 34, corner: 8, destination: destination)
            VStack(alignment: .leading, spacing: 2) {
                section(mode.title + (destination == .notification ? " · thông báo" : ""))
                if destination == .notification, !appearance.hasIcon(mode, for: .notification) {
                    Text(appearance.hasAnyIcon(mode) ? "Đang dùng ảnh chung" : "Chưa có ảnh")
                        .font(.system(size: 11)).foregroundColor(muted)
                }
            }
            Spacer(minLength: 4)
            if own {
                Button("Bỏ ảnh") { appearance.setIcon(nil, for: mode, destination: destination) }
                    .accessibilityLabel("Bỏ ảnh " + mode.title)
            }
            Button("Chọn ảnh…") {
                previewMode = mode
                chooseIcon(mode, destination)
            }
            .accessibilityLabel("Chọn ảnh " + mode.title)
        }
    }

    // MARK: Notification text

    private var typographyControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            section("Chữ và màu")
            HStack {
                Text("Kiểu chữ").font(.system(size: 13))
                Spacer()
                Picker("Kiểu chữ", selection: $appearance.settings.hud.typography.font) {
                    ForEach(HUDFont.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden().fixedSize()
                Picker("Độ đậm", selection: $appearance.settings.hud.typography.weight) {
                    ForEach(HUDWeight.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            HStack {
                Text("Màu chữ").font(.system(size: 13))
                Spacer()
                Picker("Màu chữ", selection: $appearance.settings.hud.typography.textColor) {
                    ForEach(HUDTextColor.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden().fixedSize()
                if appearance.settings.hud.typography.textColor == .custom {
                    ColorPicker("Màu chữ tùy chỉnh", selection: textColorBinding, supportsOpacity: false).labelsHidden()
                }
            }
            slider("Độ đậm nền", value: $appearance.settings.hud.typography.opacity,
                   range: 0.4...1, step: 0.05, formatted: percent(appearance.settings.hud.typography.opacity))
            Toggle("Đổ bóng", isOn: $appearance.settings.hud.typography.shadow).font(.system(size: 13))
        }
    }

    // MARK: Notification GIF and sound

    private var effectControls: some View {
        let effect = appearance.settings.hud.effect
        return VStack(alignment: .leading, spacing: 12) {
            section("Ảnh động và âm thanh")
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ảnh động riêng").font(.system(size: 13))
                    Text(appearance.effectAnimation == nil ? "Ảnh GIF tối đa 3 MB, phát phía sau thông báo."
                                                           : "Đang phát ảnh GIF của bạn phía sau thông báo.")
                        .font(.system(size: 11)).foregroundColor(muted)
                }
                Spacer()
                Button(appearance.effectAnimation == nil ? "Chọn GIF…" : "Đổi GIF…") { chooseEffectFile(.animation) }
                if appearance.effectAnimation != nil {
                    Button("Xóa") { appearance.setEffectAnimation(nil) }
                }
            }
            HStack {
                Text("Âm thanh").font(.system(size: 13))
                Spacer()
                Picker("Âm thanh", selection: $appearance.settings.hud.effect.sound) {
                    ForEach(HUDSound.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden().fixedSize()
                Button(action: playEffectSound) { Image(systemName: "play.fill") }
                    .help("Nghe thử")
                    .accessibilityLabel("Nghe thử âm thanh")
                    .disabled(effect.sound == .none || (effect.sound == .custom && appearance.effectSound == nil))
            }
            if effect.sound == .custom {
                HStack {
                    Text(appearance.effectSound == nil ? "Chọn một tệp âm thanh dài tối đa 6 giây, dưới 1,5 MB."
                                                       : "Đang dùng âm thanh của bạn.")
                        .font(.system(size: 11)).foregroundColor(muted)
                    Spacer()
                    Button(appearance.effectSound == nil ? "Chọn tệp…" : "Đổi tệp…") { chooseEffectFile(.sound) }
                }
            }
            if effect.sound != .none {
                slider("Âm lượng", value: $appearance.settings.hud.effect.volume, range: 0...1, step: 0.05,
                       formatted: percent(effect.volume))
            }
        }
        .onChange(of: appearance.settings.hud.effect.sound) { _ in playEffectSound() }
    }

    private func playEffectSound() {
        EffectSoundPlayer.shared.play(appearance.settings.hud.effect, custom: appearance.effectSound)
    }

    private var textColorBinding: Binding<Color> {
        Binding(get: { appearance.settings.hud.typography.customText.color }, set: { color in
            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
            appearance.settings.hud.typography.customText = RGB(red: rgb.redComponent, green: rgb.greenComponent,
                                                                blue: rgb.blueComponent)
        })
    }

    // MARK: Shortcut

    private var shortcutEditor: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 6) {
                if input.isRecordingShortcut {
                    Text("Nhấn tổ hợp phím mới…")
                        .font(.system(size: 15, weight: .medium))
                        .frame(height: 46)
                } else {
                    ForEach(Array(input.preferences.shortcut.symbols.enumerated()), id: \.offset) { _, symbol in
                        keycap(symbol, name: symbol)
                    }
                }
                Spacer()
                if input.isRecordingShortcut {
                    Button("Hủy") { stopRecording() }
                } else {
                    Button("Đổi phím tắt…") { startRecording() }
                }
            }
            note(input.isRecordingShortcut
                 ? "Nhấn và thả ít nhất hai phím bổ trợ (⌘ ⇧ ⌃ ⌥), hoặc một phím bổ trợ kèm một phím. Nhấn Esc để hủy."
                 : input.preferences.shortcut.explanation)
            HStack(spacing: 6) {
                Text("Gợi ý:").font(.system(size: 12)).foregroundColor(muted)
                ForEach(ToggleShortcut.presets, id: \.title) { preset in
                    Button(preset.title) { input.preferences.shortcut = preset }
                        .controlSize(.small)
                        .disabled(preset == input.preferences.shortcut)
                }
            }

            Divider()
            permissionSection
        }
        .onDisappear { stopRecording() }
    }

    private var permissionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            section("Quyền bàn phím")
            Label(status.shortcutReady ? "SKey đang nhận phím. Phím tắt và bộ gõ đã sẵn sàng." :
                    status.permissionGranted ? "SKey có quyền Trợ năng nhưng chưa nhận được phím. SKey đang thử lại." :
                    "SKey chưa có quyền Trợ năng nên chưa gõ được tiếng Việt và chưa nhận phím tắt.",
                  systemImage: status.shortcutReady ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 13))
                .foregroundColor(status.shortcutReady ? .primary : .orange)
                .fixedSize(horizontal: false, vertical: true)
            if !status.layoutActive {
                note("Chọn bàn phím ABC (hoặc U.S.) trong menu nguồn nhập của macOS để bật bộ gõ SKey.")
            }
            if !status.shortcutReady {
                note("Nếu SKey đã được bật trong danh sách Trợ năng mà vẫn báo thiếu quyền, macOS đang giữ quyền của bản SKey cũ. Bấm Sửa quyền, rồi bật lại SKey trong danh sách.")
                HStack {
                    Button("Yêu cầu quyền", action: enableShortcut)
                    Button("Sửa quyền", action: repairPermission)
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                        Link("Mở cài đặt Trợ năng", destination: url)
                    }
                }
            }
        }
    }

    private func startRecording() {
        stopRecording()
        input.isRecordingShortcut = true
        var peak: NSEvent.ModifierFlags = []
        let relevant: NSEvent.ModifierFlags = [.command, .shift, .control, .option, .function]
        recorder = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { event in
            let held = event.modifierFlags.intersection(relevant)
            if event.type == .keyDown {
                if event.keyCode == UInt16(kVK_Escape) && held.isEmpty {
                    stopRecording()
                    return nil
                }
                let shortcut = ToggleShortcut(flags: Self.eventFlags(held), keyCode: Int(event.keyCode))
                if shortcut.isValid {
                    input.preferences.shortcut = shortcut
                    stopRecording()
                } else {
                    NSSound.beep()
                }
                return nil
            }
            if held.isEmpty {
                let shortcut = ToggleShortcut(flags: Self.eventFlags(peak))
                peak = []
                if shortcut.isValid {
                    input.preferences.shortcut = shortcut
                    stopRecording()
                }
            } else if held.isSuperset(of: peak) {
                peak = held
            }
            return nil
        }
    }

    private func stopRecording() {
        if let recorder { NSEvent.removeMonitor(recorder) }
        recorder = nil
        if input.isRecordingShortcut { input.isRecordingShortcut = false }
    }

    private static func eventFlags(_ flags: NSEvent.ModifierFlags) -> CGEventFlags {
        var result: CGEventFlags = []
        if flags.contains(.command) { result.insert(.maskCommand) }
        if flags.contains(.shift) { result.insert(.maskShift) }
        if flags.contains(.control) { result.insert(.maskControl) }
        if flags.contains(.option) { result.insert(.maskAlternate) }
        if flags.contains(.function) { result.insert(.maskSecondaryFn) }
        return result
    }

    private func keycap(_ glyph: String, name: String) -> some View {
        Text(glyph)
            .font(.system(size: glyph.count > 1 ? 15 : 24, weight: .medium))
            .frame(minWidth: 48, minHeight: 46)
            .padding(.horizontal, glyph.count > 1 ? 8 : 0)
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
            let desktop = CGRect(x: 0, y: 0, width: frame.width, height: max(0, frame.height - 17))
            let badge = appearance.badgeSize(previewMode)
            let scale = min(0.61 * settings.hud.scale, max(0, desktop.width - 10) / badge.width,
                            max(0, desktop.height - 10) / badge.height)
            let size = CGSize(width: badge.width * scale, height: badge.height * scale)
            let margin = 5 + settings.hud.presentation.edgeMargin * 0.25
            let origin = settings.hud.position.origin(size: size, in: desktop, margin: margin)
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
                    Group {
                        if appearance.hasEffect && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                            appearance.stage(previewMode, scale: scale, start: previewStart, motion: true)
                        } else {
                            appearance.badge(previewMode, scale: scale)
                                .shadow(color: .black.opacity(0.22), radius: 6, x: 0, y: 3)
                        }
                    }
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
            if appearance.settings.usesMenuImage, let icon = appearance.icon(mode) {
                HStack(spacing: 3) {
                    Image(nsImage: icon).resizable().scaledToFit().frame(width: 12, height: 12)
                        .id("\(mode.rawValue)-\(appearance.iconRevision)")
                    if appearance.settings.menuMark == .imageAndText {
                        Text(appearance.settings.menuText(mode)).font(.system(size: 9, weight: .bold, design: .rounded))
                    }
                }
            } else {
                Text(appearance.settings.menuTitle(mode))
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
