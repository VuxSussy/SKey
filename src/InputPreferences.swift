// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import Carbon
import CoreGraphics

/// The language switch: a modifier chord (Command+Shift) or modifiers plus a key (Control+Space).
struct ToggleShortcut: Codable, Equatable {
    static let relevant: CGEventFlags = [.maskCommand, .maskShift, .maskControl, .maskAlternate, .maskSecondaryFn]
    static let commandShift = ToggleShortcut(flags: [.maskCommand, .maskShift])
    static let presets: [ToggleShortcut] = [
        .commandShift, ToggleShortcut(flags: [.maskControl, .maskShift]), ToggleShortcut(flags: [.maskAlternate, .maskShift]),
        ToggleShortcut(flags: [.maskControl, .maskAlternate]), ToggleShortcut(flags: [.maskControl], keyCode: kVK_Space)
    ]
    private static let functionKeys: Set<Int> = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20
    ]

    var modifiers: UInt64
    /// nil: switch when a key of the chord is released.
    var keyCode: Int?

    init(flags: CGEventFlags, keyCode: Int? = nil) {
        modifiers = flags.intersection(Self.relevant).rawValue
        self.keyCode = keyCode
    }

    var flags: CGEventFlags { CGEventFlags(rawValue: modifiers).intersection(Self.relevant) }

    static func modifiers(of flags: CGEventFlags) -> CGEventFlags { flags.intersection(relevant) }

    /// Rejects shortcuts that would eat ordinary typing, such as Shift+A or a single Shift.
    var isValid: Bool {
        let count = [CGEventFlags.maskCommand, .maskShift, .maskControl, .maskAlternate, .maskSecondaryFn]
            .filter { flags.contains($0) }.count
        guard let keyCode else { return count >= 2 }
        if !flags.intersection([.maskCommand, .maskControl, .maskAlternate]).isEmpty { return true }
        return Self.functionKeys.contains(keyCode)
    }

    var symbols: [String] {
        var parts: [String] = []
        if flags.contains(.maskSecondaryFn) { parts.append("fn") }
        if flags.contains(.maskControl) { parts.append("⌃") }
        if flags.contains(.maskAlternate) { parts.append("⌥") }
        if flags.contains(.maskShift) { parts.append("⇧") }
        if flags.contains(.maskCommand) { parts.append("⌘") }
        if let keyCode { parts.append(Self.keyName(keyCode)) }
        return parts
    }

    var title: String { symbols.joined(separator: keyCode == nil ? "" : " ") }

    var explanation: String {
        keyCode == nil
            ? "Nhấn cùng lúc rồi thả một phím bất kỳ trong tổ hợp để đổi ngôn ngữ."
            : "Nhấn tổ hợp này để đổi ngôn ngữ. Phím đó sẽ không gõ ra chữ."
    }

    static func keyName(_ code: Int) -> String {
        let named: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Escape: "⎋", kVK_Delete: "⌫",
            kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_CapsLock: "⇪"
        ]
        if let name = named[code] { return name }
        if let index = functionKeys.sorted().firstIndex(of: code) { return "F\(index + 1)" }
        if let character = translate(code) { return character.uppercased() }
        return "#\(code)"
    }

    private static func translate(_ code: Int) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        return data.withUnsafeBytes { buffer -> String? in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var dead: UInt32 = 0
            var length = 0
            var chars = [UniChar](repeating: 0, count: 4)
            let status = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, chars.count, &length, &chars)
            guard status == noErr, length > 0 else { return nil }
            let text = String(utf16CodeUnits: chars, count: length).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
    }
}

enum AppLanguage: String, Codable, CaseIterable {
    case automatic, vietnamese, english, disabled

    var title: String {
        switch self {
        case .automatic: return "Tự động"
        case .vietnamese: return "Luôn tiếng Việt"
        case .english: return "Luôn tiếng Anh"
        case .disabled: return "Tắt SKey"
        }
    }
}

/// How rewrites are sent to an app.
enum AppTyping: String, Codable, CaseIterable {
    case automatic, steady, browser, direct

    var title: String {
        switch self {
        case .automatic: return "Tự động"
        case .steady: return "Gửi từng phím"
        case .browser: return "Chống gợi ý"
        case .direct: return "Gửi liền"
        }
    }

    var detail: String {
        switch self {
        case .automatic: return "SKey tự chọn theo loại ứng dụng."
        case .steady: return "Chậm hơn vài mili giây, ổn định cho terminal và app chat."
        case .browser: return "Không để gợi ý tự hoàn thành nuốt mất chữ."
        case .direct: return "Nhanh nhất, cho app gõ bình thường."
        }
    }
}

struct AppRule: Codable, Equatable, Identifiable {
    var id: String { bundleID }
    let bundleID: String
    var name: String
    var language: AppLanguage = .automatic
    var typing: AppTyping = .automatic
}

struct InputPreferences: Codable, Equatable {
    /// Active methods, in display order. Telex and VNI can be combined.
    var methods: [InputMethod] = [.telex]
    var modernTone = false
    var spellCheck = true
    var autoRestore = true
    var standaloneW = true
    var restoreAfterSpace = true
    var shortcut = ToggleShortcut.commandShift
    var rememberPerApp = false
    var rules: [AppRule] = []

    var composer: ComposerOptions {
        ComposerOptions(methods: Set(methods), modernTone: modernTone, spellCheck: spellCheck,
                        autoRestore: autoRestore, standaloneW: standaloneW)
    }

    func uses(_ method: InputMethod) -> Bool { methods.contains(method) }

    /// Turns a method on or off, keeping at least one active.
    mutating func set(_ method: InputMethod, enabled: Bool) {
        if enabled {
            if !methods.contains(method) { methods = InputMethod.allCases.filter { methods.contains($0) || $0 == method } }
        } else if methods.count > 1 {
            methods.removeAll { $0 == method }
        }
    }

    var example: String {
        if methods.count > 1 { return "Tieengs Vie65t, ddu7o7ng2 → Tiếng Việt, đường (dùng cả hai cùng lúc)" }
        return (methods.first ?? .telex).example
    }

    func rule(for bundleID: String?) -> AppRule? {
        guard let bundleID else { return nil }
        return rules.first { $0.bundleID == bundleID }
    }
}

extension InputPreferences {
    private enum LegacyKeys: String, CodingKey { case method }

    /// Settings saved by an older SKey simply miss newer keys; those keep their defaults.
    init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        let legacy = try decoder.container(keyedBy: LegacyKeys.self)
        let defaults = InputPreferences()
        let decoded = (try? saved.decodeIfPresent([InputMethod].self, forKey: .methods))
            ?? (try? legacy.decodeIfPresent(InputMethod.self, forKey: .method)).flatMap { $0.map { [$0] } }
            ?? defaults.methods
        let unique = InputMethod.allCases.filter(decoded.contains)
        methods = unique.isEmpty ? defaults.methods : unique
        modernTone = (try? saved.decodeIfPresent(Bool.self, forKey: .modernTone)) ?? defaults.modernTone
        if let restore = try? saved.decodeIfPresent(Bool.self, forKey: .autoRestore) {
            autoRestore = restore
            spellCheck = (try? saved.decodeIfPresent(Bool.self, forKey: .spellCheck)) ?? defaults.spellCheck
        } else {
            // Up to SKey 0.7 "spellCheck" meant giving English words back. That choice now decides auto-restore,
            // and checking spelling the way EVKey does starts on.
            autoRestore = (try? saved.decodeIfPresent(Bool.self, forKey: .spellCheck)) ?? defaults.autoRestore
            spellCheck = defaults.spellCheck
        }
        standaloneW = (try? saved.decodeIfPresent(Bool.self, forKey: .standaloneW)) ?? defaults.standaloneW
        restoreAfterSpace = (try? saved.decodeIfPresent(Bool.self, forKey: .restoreAfterSpace)) ?? defaults.restoreAfterSpace
        let shortcut = (try? saved.decodeIfPresent(ToggleShortcut.self, forKey: .shortcut)) ?? defaults.shortcut
        self.shortcut = shortcut.isValid ? shortcut : defaults.shortcut
        rememberPerApp = (try? saved.decodeIfPresent(Bool.self, forKey: .rememberPerApp)) ?? defaults.rememberPerApp
        rules = (try? saved.decodeIfPresent([AppRule].self, forKey: .rules)) ?? defaults.rules
    }
}

final class InputPreferencesStore: ObservableObject {
    static let key = "inputPreferences"
    private static let rememberedKey = "rememberedModes"
    private static let lastModeKey = "lastMode"
    private let defaults: UserDefaults
    var onChange: (() -> Void)?
    var onRecordingChange: ((Bool) -> Void)?

    @Published var preferences: InputPreferences {
        didSet {
            guard oldValue != preferences else { return }
            if let data = try? JSONEncoder().encode(preferences) { defaults.set(data, forKey: Self.key) }
            onChange?()
        }
    }

    /// While the shortcut recorder listens, the current shortcut must not switch languages.
    @Published var isRecordingShortcut = false {
        didSet { if oldValue != isRecordingShortcut { onRecordingChange?(isRecordingShortcut) } }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        preferences = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(InputPreferences.self, from: $0) } ?? InputPreferences()
    }

    var lastMode: Mode {
        get { Mode(rawValue: defaults.integer(forKey: Self.lastModeKey)) ?? .english }
        set { defaults.set(newValue.rawValue, forKey: Self.lastModeKey) }
    }

    func rememberedMode(for bundleID: String) -> Mode? {
        let saved = defaults.dictionary(forKey: Self.rememberedKey) as? [String: Int]
        return saved?[bundleID].flatMap(Mode.init(rawValue:))
    }

    func remember(_ mode: Mode, for bundleID: String) {
        var saved = defaults.dictionary(forKey: Self.rememberedKey) as? [String: Int] ?? [:]
        guard saved[bundleID] != mode.rawValue else { return }
        saved[bundleID] = mode.rawValue
        defaults.set(saved, forKey: Self.rememberedKey)
    }

    func addRule(bundleID: String, name: String) {
        guard !preferences.rules.contains(where: { $0.bundleID == bundleID }) else { return }
        preferences.rules.append(AppRule(bundleID: bundleID, name: name))
        preferences.rules.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func removeRule(_ bundleID: String) {
        preferences.rules.removeAll { $0.bundleID == bundleID }
    }

    func updateRule(_ bundleID: String, _ change: (inout AppRule) -> Void) {
        guard let index = preferences.rules.firstIndex(where: { $0.bundleID == bundleID }) else { return }
        change(&preferences.rules[index])
    }
}
