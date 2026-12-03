// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import ApplicationServices
import Carbon
import CoreGraphics

/// Command+Shift pressed together, with no other key, toggles the language the moment either key is released.
/// Holding one of them and tapping the other again toggles again, so fast repeated switching never gets lost.
struct ModifierChord {
    private static let chord: CGEventFlags = [.maskCommand, .maskShift]
    private var armed = false
    private var cancelled = false

    mutating func update(_ type: CGEventType, flags: CGEventFlags) -> Bool {
        let modifiers = flags.intersection([.maskCommand, .maskShift, .maskControl, .maskAlternate, .maskSecondaryFn])
        if type == .keyDown {
            // Command+Shift+4 and other shortcuts are not a language switch.
            if !modifiers.isEmpty { cancelled = true; armed = false }
            return false
        }
        if modifiers.isEmpty {
            let toggle = armed && !cancelled
            self = ModifierChord()
            return toggle
        }
        if !modifiers.intersection([.maskControl, .maskAlternate, .maskSecondaryFn]).isEmpty {
            cancelled = true
            armed = false
            return false
        }
        if modifiers == Self.chord {
            if !cancelled { armed = true }
            return false
        }
        // One of the two keys was released while the other is still held.
        let toggle = armed && !cancelled
        armed = false
        return toggle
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

/// Always lets unrelated events pass. The only text retained is the current Telex syllable in memory.
final class KeyboardInput {
    private static let generated: Int64 = 0x534b45593035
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
    /// Typed over a selected autocompletion, then erased, so browser suggestions never swallow a backspace.
    static let completionBreaker = "\u{202F}"

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var composer = TelexComposer()
    private var chord = ModifierChord()
    private var suppressedKeys: Set<Int64> = []
    private var frontIsBrowser = false
    private var frontIsTerminal = false
    private let lock = NSLock()
    private let tapThread = TapThread()
    private var frontObserver: NSObjectProtocol?
    private var inputObserver: NSObjectProtocol?
    private var hasLayout = false
    private var receivesKeyboard = false
    private let events = CGEventSource(stateID: .privateState)

    /// Called on the main thread after the shortcut. nil: Vietnamese needs an ABC-style keyboard layout first.
    var onToggle: ((Mode?) -> Void)?
    var onStateChange: (() -> Void)?
    private var currentMode: Mode = .english
    var mode: Mode {
        get { locked { currentMode } }
        set {
            locked {
                if currentMode != newValue { composer.reset() }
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

    var isReady: Bool {
        guard let tap = locked({ tap }) else { return false }
        return receivesKeyboard && CFMachPortIsValid(tap) && CGEvent.tapIsEnabled(tap: tap) && AXIsProcessTrusted()
    }

    var keyboardLayoutActive: Bool { hasLayout }

    func start() {
        if frontObserver == nil {
            let front = NSWorkspace.shared.frontmostApplication
            frontIsBrowser = Self.isBrowser(front)
            frontIsTerminal = Self.isTerminal(front)
            frontObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                guard let self else { return }
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                self.locked {
                    self.frontIsBrowser = Self.isBrowser(app)
                    self.frontIsTerminal = Self.isTerminal(app)
                    self.composer.reset()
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

    private static func isTerminal(_ app: NSRunningApplication?) -> Bool {
        guard let id = app?.bundleIdentifier else { return false }
        return terminalIDs.contains(id)
    }

    private static func isBrowser(_ app: NSRunningApplication?) -> Bool {
        guard let id = app?.bundleIdentifier else { return false }
        return browserIDs.contains(id)
    }

    func refreshTap() {
        guard !isReady, let loop = tapThread.launch() else { return }
        removeTap(from: loop)
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else { return }

        let kinds: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = kinds.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: { proxy, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let keyboard = Unmanaged<KeyboardInput>.fromOpaque(context).takeUnretainedValue()
                return keyboard.handle(proxy: proxy, type: type, event: event) ? Unmanaged.passUnretained(event) : nil
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
            let runLoopSource = CFMachPortCreateRunLoopSource(nil, port, 0) else { return }
        locked {
            tap = port
            source = runLoopSource
        }
        CFRunLoopAddSource(loop, runLoopSource, .commonModes)
        CFRunLoopWakeUp(loop)
        CGEvent.tapEnable(tap: port, enable: true)
        receivesKeyboard = hasKeyboardEvents()
        if !receivesKeyboard { removeTap(from: loop) }
    }

    private func removeTap(from loop: CFRunLoop) {
        let (oldTap, oldSource) = locked { () -> (CFMachPort?, CFRunLoopSource?) in
            let old = (tap, source)
            tap = nil
            source = nil
            composer.reset()
            chord = ModifierChord()
            suppressedKeys.removeAll()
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
            composer.reset()
            return true
        }
        if changed { onStateChange?() }
    }

    private func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            composer.reset()
            chord = ModifierChord()
            suppressedKeys.removeAll()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            DispatchQueue.main.async { [weak self] in self?.onStateChange?() }
            return true
        }
        if event.getIntegerValueField(.eventSourceUserData) == Self.generated { return true }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyUp { return suppressedKeys.remove(code) == nil }
        if type == .flagsChanged || type == .keyDown {
            if chord.update(type, flags: event.flags) {
                // Switch here, before the next key arrives, instead of waiting for the main thread.
                composer.reset()
                let next: Mode? = currentMode == .vietnamese ? .english : (hasLayout ? .vietnamese : nil)
                if let next { currentMode = next }
                DispatchQueue.main.async { [weak self] in self?.onToggle?(next) }
            }
        }
        guard type == .keyDown, currentMode == .vietnamese, hasLayout, !IsSecureEventInputEnabled(),
              event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskSecondaryFn]).isEmpty else {
            if type != .flagsChanged { composer.reset() }
            return true
        }

        if code == kVK_Delete {
            composer.backspace()
            return true
        }
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            composer.reset()
            return true
        }
        guard let typed = character(in: event) else {
            composer.reset()
            return true
        }
        guard case let .rewrite(delete, insertion, _) = composer.push(typed) else { return true }

        guard let events, let ready = Self.replacementEvents(delete: delete, text: insertion,
                                                              breakCompletion: frontIsBrowser && delete > 0,
                                                              timestamp: event.timestamp, source: events) else {
            composer.reset()
            return true
        }
        suppressedKeys.insert(code)
        for (index, output) in ready.enumerated() {
            if frontIsTerminal && index > 0 && output.type == .keyDown { usleep(4_000) }
            output.tapPostEvent(proxy)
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

    static func replacementEvents(delete: Int, text: String, breakCompletion: Bool = false,
                                  timestamp: CGEventTimestamp, source: CGEventSource) -> [CGEvent]? {
        var result: [CGEvent] = []
        func appendPair(key: CGKeyCode, unicode: String? = nil) -> Bool {
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else { return false }
            for event in [down, up] {
                event.flags = []
                event.timestamp = timestamp
                event.setIntegerValueField(.eventSourceUserData, value: Self.generated)
                if let unicode {
                    let units = Array(unicode.utf16)
                    event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                }
            }
            result += [down, up]
            return true
        }
        if breakCompletion {
            guard appendPair(key: CGKeyCode(kVK_ANSI_A), unicode: completionBreaker) else { return nil }
        }
        for _ in 0..<(delete + (breakCompletion ? 1 : 0)) {
            guard appendPair(key: CGKeyCode(kVK_Delete)) else { return nil }
        }
        for letter in text {
            guard appendPair(key: CGKeyCode(kVK_ANSI_A), unicode: String(letter)) else { return nil }
        }
        return result
    }
}
