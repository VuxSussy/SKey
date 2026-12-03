// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import ApplicationServices
import Carbon
import CoreGraphics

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
            let toggle = armed && !cancelled
            self = ModifierChord()
            return toggle
        }
        if !modifiers.intersection([.maskControl, .maskAlternate, .maskSecondaryFn]).isEmpty { cancelled = true }
        if modifiers == [.maskCommand, .maskShift] && !cancelled { armed = true }
        return false
    }
}

enum BrowserEditContext: Equatable {
    case plain
    case clearCompletion
    case unsafe

    static func assess(value: String, range: CFRange, previous: String) -> Self {
        let field = value as NSString
        guard range.location >= 0, range.length >= 0,
              range.location <= field.length, range.length <= field.length - range.location else { return .unsafe }
        let previousLength = previous.utf16.count
        guard previousLength > 0, range.location >= previousLength,
              field.substring(with: NSRange(location: range.location - previousLength,
                                            length: previousLength)) == previous else { return .unsafe }
        if range.length == 0 { return .plain }
        return range.location + range.length == field.length ? .clearCompletion : .unsafe
    }

    static func focusedField(pid: pid_t, previous: String) -> Self {
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.012)
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let focusedRef, CFGetTypeID(focusedRef) == AXUIElementGetTypeID() else { return .plain }
        let field = focusedRef as! AXUIElement
        AXUIElementSetMessagingTimeout(field, 0.012)
        var role: CFTypeRef?
        var rangeRef: CFTypeRef?
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(field, kAXRoleAttribute as CFString, &role) == .success,
              (role as? String) == kAXTextFieldRole || (role as? String) == kAXComboBoxRole,
              AXUIElementCopyAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
              let rangeRef, CFGetTypeID(rangeRef) == AXValueGetTypeID() else { return .plain }
        var range = CFRange()
        guard AXValueGetValue(rangeRef as! AXValue, .cfRange, &range),
              AXUIElementCopyAttributeValue(field, kAXValueAttribute as CFString, &value) == .success,
              let text = value as? String else { return .plain }
        return assess(value: text, range: range, previous: previous)
    }
}

/// Always lets unrelated events pass. The only text retained is the current Telex syllable in memory.
final class KeyboardInput {
    private static let generated: Int64 = 0x534b45593035
    private static let browserIDs: Set<String> = [
        "app.zen-browser.zen", "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition",
        "com.apple.Safari", "com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac"
    ]

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var composer = TelexComposer()
    private var chord = ModifierChord()
    private var suppressedKeys: Set<Int64> = []
    private var frontApp: NSRunningApplication?
    private var frontObserver: NSObjectProtocol?
    private var inputObserver: NSObjectProtocol?
    private var hasLayout = false
    private var receivesKeyboard = false
    private let events = CGEventSource(stateID: .privateState)

    var onToggle: (() -> Void)?
    var onStateChange: (() -> Void)?
    var mode: Mode = .english {
        didSet {
            if oldValue != mode { composer.reset() }
        }
    }

    var isReady: Bool {
        guard let tap else { return false }
        return receivesKeyboard && CFMachPortIsValid(tap) && CGEvent.tapIsEnabled(tap: tap) && AXIsProcessTrusted()
    }

    var keyboardLayoutActive: Bool { hasLayout }

    func start() {
        if frontObserver == nil {
            frontApp = NSWorkspace.shared.frontmostApplication
            frontObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] note in
                self?.frontApp = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                self?.composer.reset()
                self?.chord = ModifierChord()
            }
            updateLayout()
            inputObserver = DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
                object: nil, queue: .main
            ) { [weak self] _ in self?.updateLayout() }
        }
        refreshTap()
    }

    func refreshTap() {
        guard !isReady else { return }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        source = nil
        receivesKeyboard = false
        composer.reset()
        chord = ModifierChord()
        suppressedKeys.removeAll()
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
        tap = port
        source = runLoopSource
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        receivesKeyboard = hasKeyboardEvents()
        if !receivesKeyboard {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
            CFMachPortInvalidate(port)
            tap = nil
            source = nil
        }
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
        if hasLayout != isLayout {
            hasLayout = isLayout
            composer.reset()
            onStateChange?()
        }
    }

    private func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Bool {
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
                composer.reset()
                DispatchQueue.main.async { [weak self] in self?.onToggle?() }
            }
        }
        guard type == .keyDown, mode == .vietnamese, hasLayout, !IsSecureEventInputEnabled(),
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
        guard case let .rewrite(delete, insertion, previous) = composer.push(typed) else { return true }

        var extraDelete = 0
        if let app = frontApp, let id = app.bundleIdentifier, Self.browserIDs.contains(id), delete > 0 {
            switch BrowserEditContext.focusedField(pid: app.processIdentifier, previous: previous) {
            case .plain: break
            case .clearCompletion: extraDelete = 1
            case .unsafe: composer.reset(); return true
            }
        }

        guard let events, let ready = Self.replacementEvents(delete: delete + extraDelete, text: insertion,
                                                              timestamp: event.timestamp, source: events) else {
            composer.reset()
            return true
        }
        suppressedKeys.insert(code)
        for output in ready { output.tapPostEvent(proxy) }
        return false
    }

    private func character(in event: CGEvent) -> Character? {
        var count = 0
        var units = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &count, unicodeString: &units)
        guard count == 1, let scalar = UnicodeScalar(units[0]) else { return nil }
        return Character(scalar)
    }

    static func replacementEvents(delete: Int, text: String, timestamp: CGEventTimestamp,
                                  source: CGEventSource) -> [CGEvent]? {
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
        for _ in 0..<delete {
            guard appendPair(key: CGKeyCode(kVK_Delete)) else { return nil }
        }
        for letter in text {
            guard appendPair(key: CGKeyCode(kVK_ANSI_A), unicode: String(letter)) else { return nil }
        }
        return result
    }
}
