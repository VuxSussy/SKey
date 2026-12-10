// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import IOKit
import os

let tapLog = Logger(subsystem: "com.sussydev.skey", category: "keyboard")

/// A modifier chord (Command+Shift by default) toggles the language the moment one of its keys is released.
/// Holding one key and tapping another again toggles again, so fast repeated switching never gets lost.
struct ModifierChord {
    private var armed = false
    private var cancelled = false
    /// The keyboard's key-down count when the chord was armed. A key taken by a global shortcut
    /// (Command+Shift+4, Raycast) never reaches SKey's tap, but it still moves this count.
    private var keyDownsWhenArmed: UInt32?

    /// type is flagsChanged, or a key-down or mouse click made while modifiers may be held.
    mutating func update(_ type: CGEventType, flags: CGEventFlags,
                         target: CGEventFlags = ToggleShortcut.commandShift.flags, keyDowns: UInt32? = nil) -> Bool {
        let modifiers = ToggleShortcut.modifiers(of: flags)
        if type != .flagsChanged {
            // Command+Shift+4, Command+Shift+click and other shortcuts are not a language switch.
            if !modifiers.isEmpty { cancelled = true; armed = false }
            return false
        }
        if modifiers.isEmpty {
            let toggle = fires(keyDowns)
            self = ModifierChord()
            return toggle
        }
        if !modifiers.subtracting(target).isEmpty {
            // A modifier outside the chord: this is some other shortcut.
            cancelled = true
            armed = false
            return false
        }
        if modifiers == target {
            if !cancelled { armed = true; keyDownsWhenArmed = keyDowns }
            return false
        }
        // One key of the chord was released while another is still held.
        let toggle = fires(keyDowns)
        armed = false
        return toggle
    }

    private func fires(_ keyDowns: UInt32?) -> Bool {
        guard armed, !cancelled else { return false }
        guard let keyDowns, let keyDownsWhenArmed else { return true }
        return keyDowns == keyDownsWhenArmed
    }
}

/// Notices an event tap that macOS still lists as enabled but that no longer gets any keys.
struct TapHeartbeat {
    private var last: (keyboard: UInt32, seen: UInt64)?

    /// keyboard: key-downs counted by the keyboard itself; seen: key-downs that reached the tap.
    /// watching is false while keys cannot reach any tap (Secure Input, another user at the screen).
    mutating func stalled(keyboard: UInt32, seen: UInt64, watching: Bool) -> Bool {
        defer { last = watching ? (keyboard, seen) : nil }
        guard watching, let last else { return false }
        return keyboard &- last.keyboard >= 4 && seen == last.seen
    }
}

/// Runs the event tap on its own thread so a busy main thread (SwiftUI, menus) never delays typing.
private final class TapThread: Thread {
    private let started = DispatchSemaphore(value: 0)
    private(set) var runLoop: CFRunLoop?

    override init() {
        super.init()
        name = "SKey.EventTap"
        qualityOfService = .userInteractive
    }

    func launch() -> CFRunLoop? {
        if runLoop == nil {
            start()
            started.wait()
        }
        return runLoop
    }

    override func main() {
        runLoop = CFRunLoopGetCurrent()
        // A distant timer keeps the run loop alive while no tap is installed.
        let keepAlive = CFRunLoopTimerCreateWithHandler(nil, .greatestFiniteMagnitude, 0, 0, 0) { _ in }
        CFRunLoopAddTimer(runLoop, keepAlive, .commonModes)
        started.signal()
        while true { CFRunLoopRun() }
    }
}

/// A selected browser suggestion is outside the syllable tracked by SKey.
enum BrowserCompletion {
    case none
    case selectedSuffix
    case unrelatedSelection

    static func assess(_ selection: CFRange, in value: String, after previous: String) -> Self {
        guard selection.length != 0 else { return .none }
        let field = value as NSString
        let wordLength = previous.utf16.count
        guard wordLength > 0, selection.location >= wordLength, selection.location <= field.length,
              selection.length == field.length - selection.location else { return .unrelatedSelection }
        let prefix = NSRange(location: selection.location - wordLength, length: wordLength)
        return field.substring(with: prefix) == previous ? .selectedSuffix : .unrelatedSelection
    }

    static func focusedField(in app: AXUIElement, after previous: String) -> Self {
        guard let field = FocusedTextField.read(in: app) else { return .none }
        if field.secure { return .unrelatedSelection }
        guard field.role == kAXTextFieldRole || field.role == kAXComboBoxRole,
              let selection = field.selection, selection.length != 0 else { return .none }
        guard let value = field.value else { return .unrelatedSelection }
        return assess(selection, in: value, after: previous)
    }
}

private struct FocusedTextField {
    let role: String
    let secure: Bool
    let selection: CFRange?
    let value: String?

    static func read(in app: AXUIElement) -> Self? {
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let field = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(field, 0.006)
        let attributes = [kAXRoleAttribute, kAXSubroleAttribute, kAXSelectedTextRangeAttribute, kAXValueAttribute]
        var result: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(field, attributes as CFArray, [], &result) == .success,
              let values = result as? [Any], values.count == attributes.count,
              let role = values[0] as? String else { return nil }
        var selection = CFRange()
        let encoded = values[2] as CFTypeRef
        let hasRange = CFGetTypeID(encoded) == AXValueGetTypeID() &&
                       AXValueGetValue(encoded as! AXValue, .cfRange, &selection)
        return Self(role: role, secure: values[1] as? String == kAXSecureTextFieldSubrole,
                    selection: hasRange ? selection : nil, value: values[3] as? String)
    }

    /// For diagnostics: the field's shape and where the word sits in it, never its text.
    func summary(for word: String) -> String {
        let length = value.map { String(($0 as NSString).length) } ?? "nil"
        var wordEnd = "nil", fit = "none"
        if let value {
            let field = value as NSString
            let found = field.range(of: word, options: .backwards)
            wordEnd = found.location == NSNotFound ? "none" : String(found.location + found.length)
            if let selection, let index = RewriteCaret.counting(selection.location, in: field, after: word) {
                fit = RewriteCaret.countings[index].name
            }
        }
        let caret = selection.map { "\($0.location),\($0.length)" } ?? "nil"
        let lineBreaks = value?.utf16.filter { $0 == 0x0A }.count ?? 0
        let objects = value?.utf16.filter { $0 == 0xFFFC }.count ?? 0
        return "role=\(role) secure=\(secure) len=\(length) sel=\(caret) word=\(word.utf16.count) " +
            "wordEnd=\(wordEnd) nl=\(lineBreaks) obj=\(objects) fit=\(fit)"
    }

    func relation(to word: String) -> RewriteCaret {
        if secure { return .mismatch }
        guard role == kAXTextFieldRole || role == kAXTextAreaRole,
              let selection, let value else { return .unknown }
        return RewriteCaret.assess(selection, in: value, after: word)
    }
}

enum RewriteCaret {
    case unknown, matches, mismatch

    static func assess(_ caret: CFRange, in value: String, after word: String) -> Self {
        guard !word.isEmpty else { return .unknown }
        guard caret.length == 0 else { return .mismatch }
        return counting(caret.location, in: value as NSString, after: word) != nil ? .matches : .mismatch
    }

    /// Characters AXValue has that a Chromium editor may leave out when it counts the caret: the line
    /// break between paragraphs, and U+FFFC for an embedded chip. Codex's Dot composer counts its
    /// caret one short of the text, so a check at the raw offset never found the word.
    static let countings: [(name: String, skipped: Set<unichar>)] =
        [("raw", []), ("nl", [0x0A]), ("obj", [0xFFFC]), ("nl+obj", [0x0A, 0xFFFC])]

    /// The first counting under which the word ends at the caret, as an index into countings.
    static func counting(_ caret: Int, in field: NSString, after word: String) -> Int? {
        let length = word.utf16.count
        for (index, counting) in countings.enumerated() {
            guard let end = valueOffset(caret, in: field, skipping: counting.skipped),
                  end >= length else { continue }
            if field.substring(with: NSRange(location: end - length, length: length)) == word { return index }
        }
        return nil
    }

    /// Where a caret counted without the skipped characters sits in the value, or nil past its end.
    private static func valueOffset(_ caret: Int, in field: NSString, skipping skipped: Set<unichar>) -> Int? {
        guard caret >= 0 else { return nil }
        guard !skipped.isEmpty else { return caret <= field.length ? caret : nil }
        var counted = 0, index = 0
        while index < field.length, counted < caret {
            if !skipped.contains(field.character(at: index)) { counted += 1 }
            index += 1
        }
        return counted == caret ? index : nil
    }
}

/// A bounded selection rewrite keeps the unchanged portion of a syllable at the caret.
struct SelectedTextEdit: Equatable {
    let text: String
    let selection: Int
    let trailing: Int
    let singleLetterAccent: Bool

    init?(delete: Int, insert: String, previous: String) {
        guard delete > 0, delete <= previous.count else { return nil }
        let oldSuffix = previous.suffix(delete)
        let commonTail = zip(oldSuffix.reversed(), insert.reversed()).prefix { $0.0 == $0.1 }.count
        let changed = oldSuffix.count - commonTail
        let replacement = insert.dropLast(commonTail)
        guard commonTail <= 3, (1...8).contains(changed),
              !replacement.isEmpty, replacement.count <= 8 else { return nil }
        text = String(replacement)
        selection = changed
        trailing = commonTail
        singleLetterAccent = changed == 1 && replacement.count == 1 &&
            oldSuffix.first.map(Self.baseScalar) == replacement.first.map(Self.baseScalar)
    }

    private static func baseScalar(_ character: Character) -> Unicode.Scalar? {
        String(character).decomposedStringWithCanonicalMapping.unicodeScalars.first
    }
}

/// Keys whose physical key-down reached the app while their key-up has not arrived yet.
/// Typing fast, the letter before a tone key is often still held ("n" in "hieenj" when "j" goes down).
/// The app then drops a second key-down for that key, so a rewrite that types the letter again
/// releases it for the app first, and the late physical key-up is not sent a second time.
struct HeldKeys: Equatable {
    private(set) var down: Set<Int64> = []
    private var released: Set<Int64> = []

    /// A physical key-down, passed to the app or swallowed. A new press replaces an early release.
    mutating func pressed(_ code: Int64, passed: Bool) {
        released.remove(code)
        if passed { down.insert(code) }
    }

    /// A physical key-up. false: SKey already released this key for the app.
    mutating func lifted(_ code: Int64) -> Bool {
        down.remove(code)
        return released.remove(code) == nil
    }

    mutating func releasedEarly(_ codes: Set<Int64>) {
        down.subtract(codes)
        released.formUnion(codes)
    }

    mutating func reset() {
        down.removeAll()
        released.removeAll()
    }
}

/// Always lets unrelated events pass. The only text retained is the current Telex syllable in memory.
final class KeyboardInput {
    static let generated: Int64 = 0x534b45593035
    private static let browserIDs: Set<String> = [
        "app.zen-browser.zen", "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly",
        "com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.google.Chrome", "com.google.Chrome.canary",
        "com.google.Chrome.beta", "org.chromium.Chromium", "com.brave.Browser", "com.microsoft.edgemac",
        "company.thebrowser.Browser", "com.operasoftware.Opera", "com.vivaldi.Vivaldi", "com.coccoc.Coccoc"
    ]
    /// Apps that read keys through a terminal; their readers can merge a fast burst of edits, so keys go one by one.
    private static let terminalIDs: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "com.github.wez.wezterm",
        "io.alacritty", "org.alacritty", "net.kovidgoyal.kitty", "dev.warp.Warp-Stable", "co.zeit.hyper",
        "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed", "com.jetbrains.intellij"
    ]
    /// Chat and note apps built on web editors drop letters when edits arrive in one burst.
    private static let steadyIDs: Set<String> = [
        "com.hnc.Discord", "com.tinyspeck.slackmacgap", "com.facebook.archon", "com.facebook.archon.developerID",
        "com.vng.zalo", "notion.id", "md.obsidian", "com.microsoft.teams2", "com.anthropic.claudefordesktop",
        "com.openai.codex", "com.figma.Desktop", "com.linear"
    ]
    /// Typed over a selected browser suggestion and then erased, so the suggestion never swallows a Backspace.
    static let completionBreaker = "\u{202F}"
    // Gecko's address bar uses a selection for inline completion. Keep the AX read off other browsers.
    private static let geckoIDs: Set<String> = [
        "app.zen-browser.zen", "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly"
    ]

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var composer = TelexComposer()
    private var chord = ModifierChord()
    private var suppressedKeys: Set<Int64> = []
    private var held = HeldKeys()
    private var frontIsBrowser = false
    private var frontDisabled = false
    private var frontIsVirtualMachine = false
    private let clipboard = GuestClipboard()
    /// Hands accented text to a virtual machine. The self-test swaps it for a fake clipboard.
    lazy var guestPaste: (String) -> Void = { [clipboard] in clipboard.put($0) }
    /// Waits after a paste so the guest takes it before the next key. The self-test skips the wait.
    var settle: (useconds_t) -> Void = { usleep($0) }
    /// Parallels copies the Mac clipboard into the guest shortly after it changes.
    static let clipboardSyncDelay: useconds_t = 100_000
    static let pasteSettleDelay: useconds_t = 80_000
    private var frontApp: NSRunningApplication?
    private var history = WordHistory()
    private var shortcut = ToggleShortcut.commandShift
    private var shortcutPaused = false
    private var restoreAfterSpace = true
    private var rules: [String: AppRule] = [:]
    private var lastFailure = ""
    private var requestedPost = false
    private var completionApp: AXUIElement?
    private var frontIsTerminal = false
    private var frontIsCodex = false
    private var editorApp: AXUIElement?
    private let lock = NSLock()
    private let tapThread = TapThread()
    private var frontObserver: NSObjectProtocol?
    private var inputObserver: NSObjectProtocol?
    private var hasLayout = false
    private var receivesKeyboard = false
    private let events = KeyboardInput.makeEventSource()
    private var diagnoseUntil: UInt64 = 0
    private var lastDiagnosed: UInt64 = 0
    private var diagnosticOutcome: String?
    /// Key-downs that reached the tap, for the heartbeat. Only touched under the lock.
    private var seenKeyDowns: UInt64 = 0
    private var heartbeat = TapHeartbeat()

    /// Called on the main thread after the shortcut. nil: Vietnamese needs an ABC-style keyboard layout first.
    var onToggle: ((Mode?) -> Void)?
    var onStateChange: (() -> Void)?
    private var currentMode: Mode = .english
    var mode: Mode {
        get { locked { currentMode } }
        set {
            locked {
                if currentMode != newValue { resetWord() }
                currentMode = newValue
            }
        }
    }

    @discardableResult
    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    /// Applies typing preferences. Called on the main thread whenever they change.
    func configure(_ preferences: InputPreferences) {
        locked {
            composer.options = preferences.composer
            shortcut = preferences.shortcut
            restoreAfterSpace = preferences.restoreAfterSpace
            rules = Dictionary(preferences.rules.map { ($0.bundleID, $0) }, uniquingKeysWith: { first, _ in first })
            updateForeground(frontApp)
            resetWord()
        }
    }

    var shortcutSuspended: Bool {
        get { locked { shortcutPaused } }
        set { locked { shortcutPaused = newValue; chord = ModifierChord() } }
    }

    private func resetWord() {
        composer.reset()
        history.clear()
    }

    /// Logs the timing of every key for a while, so a lost key can be traced. Never logs which key it was.
    func startDiagnostics(seconds: Double) {
        locked {
            diagnoseUntil = DispatchTime.now().uptimeNanoseconds + UInt64(seconds * 1_000_000_000)
            lastDiagnosed = 0
        }
        tapLog.notice("diagnostics started for \(Int(seconds), privacy: .public) s")
    }

    private func diagnose(_ type: CGEventType, event: CGEvent, passes: Bool, at time: UInt64, took: UInt64) {
        guard type == .keyDown || type == .keyUp || type == .flagsChanged else { return }
        let kind: String
        switch Int(event.getIntegerValueField(.keyboardEventKeycode)) {
        case _ where type == .flagsChanged: kind = "modifier"
        case kVK_Delete: kind = "backspace"
        case kVK_Space: kind = "space"
        case kVK_Return: kind = "return"
        default: kind = character(in: event)?.isLetter == true ? "letter" : "other"
        }
        let gap = lastDiagnosed == 0 ? 0 : (time - lastDiagnosed) / 100_000
        lastDiagnosed = time
        let pid = event.getIntegerValueField(.eventSourceUnixProcessID)
        let origin = event.getIntegerValueField(.eventSourceUserData) == Self.generated ? "skey" : pid == 0 ? "hw" : "pid\(pid)"
        let flags = event.flags
        let mods = [(CGEventFlags.maskCommand, "cmd"), (.maskShift, "shift"), (.maskControl, "ctrl"),
                    (.maskAlternate, "opt"), (.maskSecondaryFn, "fn"), (.maskAlphaShift, "caps")]
            .filter { flags.contains($0.0) }.map(\.1).joined(separator: "+")
        let name = type == .keyDown ? "down" : type == .keyUp ? "up" : "flags"
        let line = "tap \(name) \(kind) +\(gap / 10).\(gap % 10)ms took=\(took / 1000)us src=\(origin) mods=\(mods.isEmpty ? "-" : mods) " +
            "rep=\(event.getIntegerValueField(.keyboardEventAutorepeat)) mode=\(currentMode == .vietnamese ? "vi" : "en") " +
            "app=\(frontApp?.bundleIdentifier ?? "?") \(passes ? "pass" : "swallow") \(diagnosticOutcome ?? "")"
        tapLog.notice("\(line, privacy: .public)")
    }

    var isReady: Bool {
        guard let tap = locked({ tap }) else { return false }
        return receivesKeyboard && CFMachPortIsValid(tap) && CGEvent.tapIsEnabled(tap: tap) && AXIsProcessTrusted()
    }

    var keyboardLayoutActive: Bool { hasLayout }

    /// For the self-test: Vietnamese on, as if the app with this bundle ID were in front.
    func prepareForTesting(bundleID: String) {
        locked {
            hasLayout = true
            currentMode = .vietnamese
            updateForeground(nil, bundleID: bundleID)
            resetWord()
            chord = ModifierChord()
            suppressedKeys.removeAll()
            held.reset()
        }
    }

    private var lastRevival = Date.distantPast

    /// Called on the main thread by the watchdog. A tap can stay listed as enabled after it has stopped
    /// getting keys; rebuild it when keys are typed but none reach it. Returns true when it was rebuilt.
    @discardableResult
    func reviveIfStalled() -> Bool {
        guard let loop = tapThread.runLoop, locked({ tap }) != nil else { return false }
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        let onConsole = session?["kCGSSessionOnConsoleKey"] as? Bool ?? true
        let keyboard = CGEventSource.counterForEventType(.hidSystemState, eventType: .keyDown)
        let seen = locked { seenKeyDowns }
        guard heartbeat.stalled(keyboard: keyboard, seen: seen, watching: onConsole && !IsSecureEventInputEnabled()),
              Date().timeIntervalSince(lastRevival) > 10 else { return false }
        lastRevival = Date()
        tapLog.notice("tap stopped getting keys, recreated")
        removeTap(from: loop)
        heartbeat = TapHeartbeat()
        refreshTap()
        return true
    }

    private static let otherInputMethods = ["evkey", "openkey", "gotiengviet", "unikey"]

    /// Parallels (its window and its Windows apps in Coherence), VMware Fusion, UTM and VirtualBox.
    static func isVirtualMachine(_ id: String) -> Bool {
        id == "com.parallels.desktop.console" || id == "com.parallels.vm" || id.hasPrefix("com.parallels.winapp.") ||
            id.hasPrefix("com.vmware.fusion") || id == "com.utmapp.UTM" || id.hasPrefix("org.virtualbox.app")
    }

    /// What keeps SKey from typing right now, in words for the status menu, or nil.
    static func typingBlocker() -> String? {
        let me = Bundle.main.bundleIdentifier?.lowercased()
        let others = NSWorkspace.shared.runningApplications.filter { app in
            guard let id = app.bundleIdentifier?.lowercased(), id != me else { return false }
            return otherInputMethods.contains { id.contains($0) }
        }.compactMap(\.localizedName)
        if !others.isEmpty {
            return "\(others.joined(separator: ", ")) đang chạy cùng SKey: hãy thoát để chữ không bị bỏ dấu hai lần"
        }
        guard IsSecureEventInputEnabled() else { return nil }
        let owner = secureInputOwner() ?? "Một ứng dụng"
        return "\(owner) đang khoá bàn phím (ô mật khẩu hoặc Secure Keyboard Entry), SKey tạm dừng"
    }

    /// The app that turned on Secure Input, as macOS records it for the console user.
    private static func secureInputOwner() -> String? {
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        guard let users = IORegistryEntryCreateCFProperty(root, "IOConsoleUsers" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [[String: Any]] else { return nil }
        for user in users {
            guard let pid = (user["kCGSSessionSecureInputPID"] as? NSNumber)?.int32Value, pid > 0 else { continue }
            return NSRunningApplication(processIdentifier: pid)?.localizedName
        }
        return nil
    }

    func start() {
        if frontObserver == nil {
            let front = NSWorkspace.shared.frontmostApplication
            updateForeground(front)
            frontObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                guard let self else { return }
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                self.locked {
                    self.updateForeground(app)
                    self.resetWord()
                    self.chord = ModifierChord()
                }
            }
            updateLayout()
            inputObserver = DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
                object: nil, queue: .main
            ) { [weak self] _ in self?.updateLayout() }
        }
        refreshTap()
    }

    private func updateForeground(_ app: NSRunningApplication?, bundleID: String? = nil) {
        frontApp = app
        let id = bundleID ?? app?.bundleIdentifier ?? ""
        let rule = rules[id]
        let typing = rule?.typing ?? .automatic
        let automatic = typing == .automatic
        frontDisabled = rule?.language == .disabled
        // A virtual machine turns key codes into keys for the guest and drops the text, so accented
        // letters reach it by pasting, as EVKey does.
        frontIsVirtualMachine = automatic && Self.isVirtualMachine(id)
        frontIsBrowser = typing == .browser || (automatic && Self.browserIDs.contains(id))
        frontIsTerminal = typing == .steady ||
            (automatic && (Self.terminalIDs.contains(id) || Self.steadyIDs.contains(id)))
        frontIsCodex = automatic && id == "com.openai.codex"
        completionApp = nil
        editorApp = nil
        // VS Code is left out on purpose: its terminal treats arrow keys as cursor moves, and querying it
        // on every key makes Electron build its accessibility tree, which slows typing.
        if automatic, let app, Self.geckoIDs.contains(id) || frontIsCodex {
            let context = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(context, 0.006)
            if Self.geckoIDs.contains(id) { completionApp = context } else { editorApp = context }
        }
    }

    func refreshTap() {
        guard !isReady, let loop = tapThread.launch() else { return }
        removeTap(from: loop)
        let trusted = AXIsProcessTrusted(), canPost = CGPreflightPostEventAccess()
        if trusted && !canPost && !requestedPost {
            // Accessibility is enough for the tap; also ask for event posting once, without blocking on it.
            requestedPost = true
            _ = CGRequestPostEventAccess()
        }
        guard trusted else {
            let failure = "trusted=\(trusted) post=\(canPost)"
            if failure != lastFailure { tapLog.notice("tap not created: \(failure, privacy: .public)") }
            lastFailure = failure
            return
        }
        lastFailure = ""

        let kinds: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = kinds.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: { proxy, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let keyboard = Unmanaged<KeyboardInput>.fromOpaque(context).takeUnretainedValue()
                let passes = keyboard.handle(type: type, event: event) { output, pause in
                    if pause > 0 { usleep(pause) }
                    output.tapPostEvent(proxy)
                }
                return passes ? Unmanaged.passUnretained(event) : nil
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
            let runLoopSource = CFMachPortCreateRunLoopSource(nil, port, 0) else {
            tapLog.notice("tapCreate failed")
            return
        }
        locked {
            tap = port
            source = runLoopSource
        }
        CFRunLoopAddSource(loop, runLoopSource, .commonModes)
        CFRunLoopWakeUp(loop)
        CGEvent.tapEnable(tap: port, enable: true)
        receivesKeyboard = hasKeyboardEvents()
        tapLog.notice("tap created, receives keyboard: \(self.receivesKeyboard, privacy: .public)")
        if !receivesKeyboard { removeTap(from: loop) }
    }

    private func removeTap(from loop: CFRunLoop) {
        let (oldTap, oldSource) = locked { () -> (CFMachPort?, CFRunLoopSource?) in
            let old = (tap, source)
            tap = nil
            source = nil
            resetWord()
            chord = ModifierChord()
            suppressedKeys.removeAll()
            held.reset()
            return old
        }
        receivesKeyboard = false
        if let oldSource { CFRunLoopRemoveSource(loop, oldSource, .commonModes) }
        if let oldTap { CFMachPortInvalidate(oldTap) }
    }

    private func hasKeyboardEvents() -> Bool {
        var count: UInt32 = 0
        guard CGGetEventTapList(0, nil, &count) == .success, count > 0 else { return false }
        var registered = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
        guard CGGetEventTapList(count, &registered, &count) == .success else { return false }
        let required = (CGEventMask(1) << CGEventType.keyDown.rawValue) |
                       (CGEventMask(1) << CGEventType.flagsChanged.rawValue)
        return registered.prefix(Int(count)).contains {
            $0.tappingProcess == getpid() && $0.enabled && ($0.eventsOfInterest & required) == required
        }
    }

    private func updateLayout() {
        let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        let isLayout: Bool
        if let current, let rawType = TISGetInputSourceProperty(current, kTISPropertyInputSourceType) {
            let type = Unmanaged<CFString>.fromOpaque(rawType).takeUnretainedValue()
            isLayout = CFEqual(type, kTISTypeKeyboardLayout)
        } else {
            isLayout = false
        }
        let changed = locked { () -> Bool in
            guard hasLayout != isLayout else { return false }
            hasLayout = isLayout
            resetWord()
            return true
        }
        if changed { onStateChange?() }
    }

    private func toggleLanguage() {
        // Switch here, before the next key arrives, instead of waiting for the main thread.
        resetWord()
        let next: Mode? = currentMode == .vietnamese ? .english : (hasLayout ? .vietnamese : nil)
        if let next { currentMode = next }
        DispatchQueue.main.async { [weak self] in self?.onToggle?(next) }
    }

    /// Returns false when the event is the language shortcut and must not reach the app.
    private func handleShortcut(_ type: CGEventType, event: CGEvent, code: Int64) -> Bool {
        guard !shortcutPaused else { return true }
        guard let key = shortcut.keyCode else {
            // Clicks count too: Command+Shift+click must not switch the language when the keys come up.
            let keyDowns = type == .flagsChanged ?
                CGEventSource.counterForEventType(.hidSystemState, eventType: .keyDown) : nil
            if chord.update(type, flags: event.flags, target: shortcut.flags, keyDowns: keyDowns) { toggleLanguage() }
            return true
        }
        guard type == .keyDown, code == Int64(key),
              ToggleShortcut.modifiers(of: event.flags) == shortcut.flags else { return true }
        if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 { toggleLanguage() }
        suppressedKeys.insert(code)
        return false
    }

    /// Decides one event from the tap. post sends a replacement event to the app, after pausing that many µs.
    func handle(type: CGEventType, event: CGEvent, post: (CGEvent, useconds_t) -> Void) -> Bool {
        let started = DispatchTime.now().uptimeNanoseconds
        lock.lock()
        defer { lock.unlock() }
        diagnosticOutcome = nil
        let passes = process(type: type, event: event, post: post)
        if type == .keyDown, event.getIntegerValueField(.eventSourceUserData) != Self.generated {
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            seenKeyDowns &+= 1
            // The app saw this key go down, so it must see it come up too. An auto-repeat of a swallowed
            // tone key, or a key-up missed while keys could not reach the tap, would otherwise leave the
            // key held down for the app, and the app then drops the next press of that key.
            if passes { suppressedKeys.remove(code) }
            held.pressed(code, passed: passes)
        }
        let finished = DispatchTime.now().uptimeNanoseconds
        // Only timings are logged, never which key was typed.
        let elapsed = (finished - started) / 1_000_000
        if elapsed >= 40 { tapLog.notice("slow key handling: \(elapsed, privacy: .public) ms") }
        if finished < diagnoseUntil { diagnose(type, event: event, passes: passes, at: started, took: finished - started) }
        return passes
    }

    private func process(type: CGEventType, event: CGEvent, post: (CGEvent, useconds_t) -> Void) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            tapLog.notice("tap disabled by \(type == .tapDisabledByTimeout ? "timeout" : "user input", privacy: .public), re-enabled")
            resetWord()
            chord = ModifierChord()
            suppressedKeys.removeAll()
            held.reset()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            DispatchQueue.main.async { [weak self] in self?.onStateChange?() }
            return true
        }
        if event.getIntegerValueField(.eventSourceUserData) == Self.generated { return true }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyUp {
            let reachesApp = held.lifted(code)
            return suppressedKeys.remove(code) == nil && reachesApp
        }
        guard handleShortcut(type, event: event, code: code) else { return false }
        guard type == .keyDown, currentMode == .vietnamese, hasLayout, !frontDisabled, !IsSecureEventInputEnabled(),
              event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskSecondaryFn]).isEmpty else {
            if type != .flagsChanged { resetWord() }
            return true
        }

        let edit: KeystrokeEdit
        if code == kVK_Delete {
            if frontIsBrowser {
                // In a browser Backspace can dismiss an inline suggestion without touching the word.
                resetWord()
                return true
            }
            if history.backspace(into: &composer) { return true }
            edit = composer.backspace()
        } else {
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                resetWord()
                return true
            }
            guard let typed = character(in: event), TelexComposer.takes(typed) else {
                resetWord()
                return true
            }
            if restoreAfterSpace, !frontIsBrowser, composer.endsWord(typed) {
                // As in EVKey, Backspace over the space or punctuation brings the word back for more accents.
                let finished = composer.finishWord()
                history.space(after: composer)
                composer.reset()
                edit = finished.followed(by: typed)
            } else {
                edit = composer.push(typed)
                if restoreAfterSpace, !frontIsBrowser, let ended = composer.takeEndedWord() {
                    history.space(after: ended)
                }
            }
        }
        guard case let .rewrite(delete, insertion, previous) = edit else { return true }

        // Plain lowercase letters still go as keys. Anything else is erased and pasted with ⌘V.
        if frontIsVirtualMachine, !insertion.allSatisfy({ $0.isASCII && !$0.isUppercase }) {
            // Plain letters after the last accented one are typed once the paste has landed. Codex CLI on
            // Windows takes keys that arrive together as one paste, and showed "hiện" as "hiệện".
            let (pasted, typed) = Self.guestSplit(insertion)
            guard let events, let erase = Self.replacementEvents(delete: delete, text: "", releasing: held.down,
                                                                 timestamp: event.timestamp, source: events),
                  let paste = Self.pasteEvents(releasing: held.down,
                                               timestamp: event.timestamp &+ CGEventTimestamp(erase.count + 1) * 1_000,
                                               source: events),
                  let tail = Self.replacementEvents(delete: 0, text: typed, releasing: held.down,
                                                    timestamp: event.timestamp &+ CGEventTimestamp(erase.count + paste.count + 2) * 1_000,
                                                    source: events) else {
                resetWord()
                return true
            }
            suppressedKeys.insert(code)
            let releases = Set((erase + paste + tail).filter { $0.type == .keyDown }.map { $0.getIntegerValueField(.keyboardEventKeycode) })
                .intersection(held.down)
            held.releasedEarly(releases)
            diagnosticOutcome = "paste del=\(delete) ins=\(pasted.count)+\(typed.count)"
            for output in erase { post(output, 0) }
            guestPaste(pasted)
            for output in paste { post(output, Self.pasteWait(before: output)) }
            settle(Self.pasteSettleDelay)
            for output in tail { post(output, 0) }
            return false
        }

        let completion = delete > 0 ? completionApp.map { BrowserCompletion.focusedField(in: $0, after: previous) } : nil
        if completion == .unrelatedSelection {
            resetWord()
            return true
        }
        let candidate = SelectedTextEdit(delete: delete, insert: insertion, previous: previous)
        var selectionEdit: SelectedTextEdit?
        var fieldNote = ""
        if let candidate, let editorApp {
            let field = FocusedTextField.read(in: editorApp)
            let caret = field?.relation(to: previous) ?? .unknown
            if DispatchTime.now().uptimeNanoseconds < diagnoseUntil {
                fieldNote = " ax[\(field?.summary(for: previous) ?? "none") caret=\(caret)]"
            }
            if frontIsCodex && caret == .mismatch {
                diagnosticOutcome = "codex-skip del=\(delete) ins=\(insertion.count)" + fieldNote
                resetWord()
                return true
            }
            if caret == .matches || (frontIsCodex && caret == .unknown && candidate.singleLetterAccent) {
                selectionEdit = candidate
            }
        }
        guard let events, let ready = Self.replacementEvents(delete: delete, text: insertion,
                                                              clearCompletion: completion == .selectedSuffix,
                                                              breakCompletion: frontIsBrowser && completionApp == nil &&
                                                                  delete > 0 && selectionEdit == nil,
                                                              preserving: selectionEdit, releasing: held.down,
                                                              timestamp: event.timestamp, source: events) else {
            resetWord()
            return true
        }
        suppressedKeys.insert(code)
        let releases = Set(ready.filter { $0.type == .keyDown }.map { $0.getIntegerValueField(.keyboardEventKeycode) })
            .intersection(held.down)
        held.releasedEarly(releases)
        diagnosticOutcome = "rewrite del=\(delete) ins=\(insertion.count) events=\(ready.count)" +
            (releases.isEmpty ? "" : " released=\(releases.count)") +
            (selectionEdit != nil ? " select" : "") + (frontIsTerminal && selectionEdit == nil ? " paced" : "") + fieldNote
        let keyDowns = ready.filter { $0.type == .keyDown }.count
        let terminalDelay = useconds_t(min(4_000, 12_000 / max(1, keyDowns - 1)))
        for (index, output) in ready.enumerated() {
            let paced = frontIsTerminal && selectionEdit == nil && index > 0 && output.type == .keyDown
            post(output, paced ? terminalDelay : 0)
        }
        return false
    }

    private func character(in event: CGEvent) -> Character? {
        var count = 0
        var units = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &count, unicodeString: &units)
        guard count == 1, let scalar = UnicodeScalar(units[0]) else { return nil }
        return Character(scalar)
    }

    static func makeEventSource() -> CGEventSource? {
        let source = CGEventSource(stateID: .privateState)
        // A replacement must never suppress the next physically typed key.
        source?.localEventsSuppressionInterval = 0
        for state in [CGEventSuppressionState.eventSuppressionStateSuppressionInterval, .eventSuppressionStateRemoteMouseDrag] {
            source?.setLocalEventsFilterDuringSuppressionState([.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents], state: state)
        }
        return source
    }

    private static let ansiLetters: [UInt8: CGKeyCode] = Dictionary(uniqueKeysWithValues:
        zip("abcdefghijklmnopqrstuvwxyz".utf8, [
            kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F, kVK_ANSI_G,
            kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_M, kVK_ANSI_N,
            kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R, kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U,
            kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X, kVK_ANSI_Y, kVK_ANSI_Z
        ].map(CGKeyCode.init)))

    static func keyCode(for letter: Character) -> CGKeyCode? {
        let lower = letter.lowercased()
        if lower == "đ" { return CGKeyCode(kVK_ANSI_D) }
        guard let ascii = lower.decomposedStringWithCanonicalMapping.utf8.first else { return nil }
        return ansiLetters[ascii]
    }

    /// How long to pause before posting one of the ⌘V events: the guest needs the synced clipboard before ⌘
    /// goes down, and a moment between V down and up. ⌘ is a modifier, so it comes as flagsChanged, not keyDown.
    static func pasteWait(before event: CGEvent) -> useconds_t {
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        if key == kVK_Command && event.type == .flagsChanged && event.flags.contains(.maskCommand) { return clipboardSyncDelay }
        if key == kVK_ANSI_V && event.type == .keyUp && event.flags.contains(.maskCommand) { return 5_000 }
        return 0
    }

    /// Splits text for a guest into what is pasted and the plain lowercase letters typed after it.
    static func guestSplit(_ text: String) -> (pasted: String, typed: String) {
        let typed = String(text.reversed().prefix { ("a"..."z").contains($0) }.reversed())
        return (String(text.dropLast(typed.count)), typed)
    }

    /// ⌘V, letting go first of a V the app still sees held.
    static func pasteEvents(releasing held: Set<Int64> = [], timestamp: CGEventTimestamp, source: CGEventSource) -> [CGEvent]? {
        let v = CGKeyCode(kVK_ANSI_V), command = CGKeyCode(kVK_Command)
        var keys: [(CGKeyCode, Bool, CGEventFlags)] = held.contains(Int64(v)) ? [(v, false, [])] : []
        keys += [(command, true, .maskCommand), (v, true, .maskCommand), (v, false, .maskCommand), (command, false, [])]
        var result: [CGEvent] = []
        for (index, (key, down, flags)) in keys.enumerated() {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { return nil }
            event.flags = flags
            event.timestamp = timestamp &+ CGEventTimestamp(index) * 1_000
            event.setIntegerValueField(.eventSourceUserData, value: generated)
            result.append(event)
        }
        return result
    }

    static func replacementEvents(delete: Int, text: String, clearCompletion: Bool = false,
                                  breakCompletion: Bool = false, preserving inline: SelectedTextEdit? = nil,
                                  releasing held: Set<Int64> = [], timestamp: CGEventTimestamp, source: CGEventSource) -> [CGEvent]? {
        var result: [CGEvent] = []
        var nextTimestamp = timestamp
        var stillHeld = held
        func stamp(_ event: CGEvent, unicode: String, flags: CGEventFlags) {
            event.flags = flags
            event.timestamp = nextTimestamp
            nextTimestamp &+= 1_000
            event.setIntegerValueField(.eventSourceUserData, value: Self.generated)
            let units = Array(unicode.utf16)
            event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        }
        func appendPair(key: CGKeyCode, unicode: String, flags: CGEventFlags = []) -> Bool {
            // The app ignores a key-down for a key it still sees held, so let that key go first.
            if stillHeld.remove(Int64(key)) != nil {
                guard let release = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else { return false }
                stamp(release, unicode: unicode, flags: [])
                result.append(release)
            }
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else { return false }
            for event in [down, up] { stamp(event, unicode: unicode, flags: flags) }
            result += [down, up]
            return true
        }
        // A forward delete removes the verified selection. If it disappeared and the caret is
        // still at the end, this is a no-op. A backward delete could remove a typed letter.
        if clearCompletion {
            guard appendPair(key: CGKeyCode(kVK_ForwardDelete), unicode: String(UnicodeScalar(NSDeleteFunctionKey)!)) else { return nil }
        }
        if let inline {
            let left = String(UnicodeScalar(NSLeftArrowFunctionKey)!)
            let right = String(UnicodeScalar(NSRightArrowFunctionKey)!)
            for _ in 0..<inline.trailing {
                guard appendPair(key: CGKeyCode(kVK_LeftArrow), unicode: left) else { return nil }
            }
            for _ in 0..<inline.selection {
                guard appendPair(key: CGKeyCode(kVK_LeftArrow), unicode: left, flags: .maskShift) else { return nil }
            }
            for letter in inline.text {
                guard let key = keyCode(for: letter), appendPair(key: key, unicode: String(letter)) else { return nil }
            }
            for _ in 0..<inline.trailing {
                guard appendPair(key: CGKeyCode(kVK_RightArrow), unicode: right) else { return nil }
            }
            return result
        }
        // Chromium and WebKit select an inline suggestion after the caret. A typed character replaces it,
        // and one extra Backspace removes that character, so the word itself loses nothing.
        if breakCompletion {
            guard appendPair(key: CGKeyCode(kVK_Space), unicode: completionBreaker) else { return nil }
        }
        for _ in 0..<(delete + (breakCompletion ? 1 : 0)) {
            guard appendPair(key: CGKeyCode(kVK_Delete), unicode: String(UnicodeScalar(NSDeleteCharacter)!)) else { return nil }
        }
        // Some clients only insert the first character of a synthetic key-down.
        for letter in text {
            guard let key = keyCode(for: letter), appendPair(key: key, unicode: String(letter)) else { return nil }
        }
        return result
    }
}

/// The shared clipboard as a way into a virtual machine. The user's own clipboard comes back once typing
/// pauses, unless something else has copied in the meantime.
final class GuestClipboard {
    private let pasteboard: NSPasteboard
    private let restoreDelay: TimeInterval
    private let lock = NSLock()
    private var saved: [[NSPasteboard.PasteboardType: Data]]?
    private var ours = -1
    private var generation = 0
    /// Clipboard managers skip items marked this way (nspasteboard.org).
    private static let markers = [NSPasteboard.PasteboardType("org.nspasteboard.TransientType"),
                                  NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType")]

    init(pasteboard: NSPasteboard = .general, restoreDelay: TimeInterval = 1) {
        self.pasteboard = pasteboard
        self.restoreDelay = restoreDelay
    }

    func put(_ text: String) {
        lock.lock()
        if saved == nil || pasteboard.changeCount != ours {
            saved = pasteboard.pasteboardItems?.map { item in
                Dictionary(item.types.compactMap { type in item.data(forType: type).map { (type, $0) } },
                           uniquingKeysWith: { first, _ in first })
            } ?? []
        }
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        for marker in Self.markers { item.setData(Data(), forType: marker) }
        pasteboard.writeObjects([item])
        ours = pasteboard.changeCount
        generation += 1
        let current = generation
        lock.unlock()
        DispatchQueue.main.asyncAfter(deadline: .now() + restoreDelay) { [weak self] in self?.restore(after: current) }
    }

    private func restore(after current: Int) {
        lock.lock()
        defer { lock.unlock() }
        guard current == generation, let saved else { return }
        self.saved = nil
        guard pasteboard.changeCount == ours else { return }
        pasteboard.clearContents()
        let items = saved.map { contents -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in contents { item.setData(data, forType: type) }
            return item
        }
        if !items.isEmpty { pasteboard.writeObjects(items) }
    }
}
