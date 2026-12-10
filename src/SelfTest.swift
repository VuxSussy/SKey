// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import Carbon
import CoreGraphics
import Foundation
import SwiftUI

func runSelfTests() {
    let cases = [
        ("taij", "tại"), ("taji", "tại"), ("TAIJ", "TẠI"), ("TAJI", "TẠI"),
        ("iar", "ỉa"), ("ira", "ỉa"), ("IAR", "ỈA"), ("IRA", "ỈA"),
        ("dd", "đ"), ("DD", "Đ"), ("dddw", "ddw"), ("Haxy", "Hãy"), ("Hayx", "Hãy"),
        ("Tieengs Vieetj", "Tiếng Việt"), ("Nguowif", "Người"), ("dduowngf", "đường"),
        ("truowngf", "trường"), ("truowfng", "trường"), ("NGUOWIF", "NGƯỜI"),
        ("quas gif gias", "quá gì giá"), ("Hoaf", "Hòa"), ("Toans", "Toán"),
        ("ngoais", "ngoái"), ("dduwowcj", "được"), ("coww", "cow"), ("ass", "as"),
        ("Vieetjz", "Viêt"), ("Ctrl-c", "Ctrl-c"), ("clear", "clear"), ("test", "tét"),
        ("chuyeenr ngoon nguwx", "chuyển ngôn ngữ"), ("HAYX", "HÃY"),
        ("giuwax", "giữa"), ("thuowr", "thuở"), ("quys", "quý"), ("nguyeenx", "nguyễn"),
        ("hoangf", "hoàng"), ("uoongs", "uống"), ("khuyur", "khuỷu"), ("class", "class"),
        ("huow", "huơ"), ("thuowng", "thương"), ("tuowi", "tươi"), ("dduowcj", "được"),
        ("hoiw", "hơi"), ("muaw", "mưa"), ("cuuws", "cứu"), ("xoawn", "xoăn"), ("guiwr", "gửi"),
        ("ruouwj", "rượu"), ("nguoiwf", "người"), ("phair", "phải"), ("phari", "phải"), ("quaw", "quă"),
        // Typed the way EVKey allows: marks after the letter they change, z taking off only the tone.
        ("khongo", "không"), ("dadx", "đã"), ("dinhdj", "định"), ("nguwoif", "người"), ("tieengsz", "tiêng"),
        ("dduowngz", "đươngz"), ("khuow", "khươ"), ("Kroong", "Krông"), ("giups", "giúp"), ("kanj", "kạn"),
        ("booos", "boos"), ("www", "ww"), ("x]", "xư"), ("~as", "~á"),
        // EVKey's spell check: no accents in words that cannot be Vietnamese, đ words included.
        ("focus", "focus"), ("free", "free"), ("zoom", "zoom"), ("ddakas", "đakas"), ("terminal ", "terminal ")
    ]
    let burst = ("Tooi ddax gox tieengs Vieetj trong Claude Code. ", "Tôi đã gõ tiếng Việt trong Claude Code. ")
    for (raw, expected) in cases + [(String(repeating: burst.0, count: 80),
                                    String(repeating: burst.1, count: 80))] {
        var composer = TelexComposer()
        var visible = ""
        for key in raw {
            switch composer.push(key) {
            case .pass:
                visible.append(key)
            case let .rewrite(delete, insert, previous):
                precondition(visible.hasSuffix(previous), "Rewrite crossed a word boundary")
                precondition(visible.count >= delete)
                visible.removeLast(delete)
                visible += insert
            }
        }
        precondition(visible == expected, "\(raw): expected \(expected), got \(visible)")
    }

    var composer = TelexComposer()
    for key in "Hay" { _ = composer.push(key) }
    precondition(composer.push("x") == .rewrite(delete: 2, insert: "ãy", previous: "Hay"))
    composer.reset()
    _ = composer.push("d")
    precondition(composer.push("d") == .rewrite(delete: 1, insert: "đ", previous: "d"))
    composer.backspace()
    precondition(composer.push("d") == .pass)

    let source = KeyboardInput.makeEventSource()!
    precondition(source.localEventsSuppressionInterval == 0)
    func replay(_ events: [CGEvent], on initial: String, selection initialSelection: Int = 0) -> String {
        var field = initial
        var selection = initialSelection
        for event in events where event.type == .keyDown {
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            if selection > 0 {
                field.removeLast(selection)
                selection = 0
                if code == kVK_Delete || code == kVK_ForwardDelete { continue }
            }
            if code == kVK_Delete {
                precondition(!field.isEmpty)
                field.removeLast()
            } else if code != kVK_ForwardDelete {
                var units = [UniChar](repeating: 0, count: 32)
                var count = 0
                event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &count, unicodeString: &units)
                let text = String(decoding: units.prefix(count), as: UTF16.self)
                if text != "\u{202F}", let first = text.first { field.append(first) }
            }
        }
        return field
    }

    let ordinary = KeyboardInput.replacementEvents(delete: 2, text: "ãy", timestamp: 1, source: source)!
    precondition(ordinary.map(\.type) == [.keyDown, .keyUp, .keyDown, .keyUp, .keyDown, .keyUp, .keyDown, .keyUp])
    precondition(replay(ordinary, on: "Hay") == "Hãy")
    precondition(replay(ordinary, on: "abc Hay") == "abc Hãy")

    let selected = CFRange(location: 3, length: 5)
    precondition(BrowserCompletion.assess(selected, in: "Haywards", after: "Hay") == .selectedSuffix)
    precondition(BrowserCompletion.assess(selected, in: "Daywards", after: "Hay") == .unrelatedSelection)
    precondition(BrowserCompletion.assess(CFRange(location: 3, length: 2),
                                          in: "Haywards", after: "Hay") == .unrelatedSelection)
    precondition(BrowserCompletion.assess(CFRange(location: 3, length: 0), in: "Hay", after: "Hay") == .none)
    let browser = KeyboardInput.replacementEvents(delete: 2, text: "ãy", clearCompletion: true,
                                                  timestamp: 1, source: source)!
    precondition(browser.first?.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_ForwardDelete))
    precondition(replay(browser, on: "Haywards", selection: 5) == "Hãy")
    precondition(replay(browser, on: "Hay") == "Hãy", "The suggestion can disappear before edits arrive")
    let browserD = KeyboardInput.replacementEvents(delete: 1, text: "đ", clearCompletion: true,
                                                   timestamp: 1, source: source)!
    precondition(replay(browserD, on: "dictionary", selection: 9) == "đ")

    var late = TelexComposer()
    for letter in "ia" { precondition(late.push(letter) == .pass) }
    precondition(late.push("r") == .rewrite(delete: 2, insert: "ỉa", previous: "ia"))
    let lateTone = KeyboardInput.replacementEvents(delete: 2, text: "ỉa", timestamp: 1, source: source)!
    precondition(replay(lateTone, on: "ia") == "ỉa")
    precondition(lateTone.filter { $0.type == .keyDown }.map { $0.getIntegerValueField(.keyboardEventKeycode) }
                 == [kVK_Delete, kVK_Delete, kVK_ANSI_I, kVK_ANSI_A].map(Int64.init))
    precondition(zip(lateTone, lateTone.dropFirst()).allSatisfy { $0.timestamp < $1.timestamp })

    // Fast typing: "n" is still held when "j" goes down, so the app sees it pressed and drops a second
    // "n" key-down ("hieenj" gave "hiệ"). The rewrite lets "n" go before typing it again.
    let heldN = KeyboardInput.replacementEvents(delete: 2, text: "ện", releasing: [Int64(kVK_ANSI_N)],
                                                timestamp: 1, source: source)!
    precondition(heldN.map(\.type) == [.keyDown, .keyUp, .keyDown, .keyUp, .keyDown, .keyUp, .keyUp, .keyDown, .keyUp])
    precondition(heldN[6].getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_ANSI_N))
    precondition(heldN.allSatisfy { $0.getIntegerValueField(.eventSourceUserData) == KeyboardInput.generated })
    precondition(zip(heldN, heldN.dropFirst()).allSatisfy { $0.timestamp < $1.timestamp })
    precondition(replay(heldN, on: "hiên") == "hiện")
    // "chuwx" with "u" still down: "ư" goes out on the U key, so only U is let go ("chữ" gave "cữ").
    let heldU = KeyboardInput.replacementEvents(delete: 1, text: "ư",
                                                releasing: [Int64(kVK_ANSI_U), Int64(kVK_ANSI_H)],
                                                timestamp: 1, source: source)!
    precondition(heldU.map(\.type) == [.keyDown, .keyUp, .keyUp, .keyDown, .keyUp], "only a re-typed key is released")
    precondition(replay(heldU, on: "chu") == "chư")

    var keys = HeldKeys()
    let keyN = Int64(kVK_ANSI_N), keyJ = Int64(kVK_ANSI_J)
    keys.pressed(keyN, passed: true)
    keys.pressed(keyJ, passed: false)
    precondition(keys.down == [keyN], "a swallowed tone key is not held for the app")
    keys.releasedEarly([keyN])
    precondition(keys.down.isEmpty)
    precondition(!keys.lifted(keyN), "the late physical key-up is not sent after the early release")
    precondition(keys.lifted(keyJ))
    precondition(keys.lifted(keyN), "only one key-up is dropped")
    keys.pressed(keyN, passed: true)
    keys.releasedEarly([keyN])
    keys.pressed(keyN, passed: true)
    precondition(keys.lifted(keyN) && keys.down.isEmpty, "a missed key-up never costs a later press its key-up")

    var early = TelexComposer()
    precondition(early.push("i") == .pass)
    precondition(early.push("r") == .rewrite(delete: 1, insert: "ỉ", previous: "i"))
    precondition(early.push("a") == .pass)
    let earlyTone = KeyboardInput.replacementEvents(delete: 1, text: "ỉ", timestamp: 1, source: source)!
    let followingA = KeyboardInput.replacementEvents(delete: 0, text: "a", timestamp: 9_000, source: source)!
    precondition(replay(earlyTone + followingA, on: "i") == "ỉa")

    var lateDotComposer = TelexComposer()
    for letter in "tai" { precondition(lateDotComposer.push(letter) == .pass) }
    precondition(lateDotComposer.push("j") == .rewrite(delete: 2, insert: "ại", previous: "tai"))
    let dotEdit = SelectedTextEdit(delete: 2, insert: "ại", previous: "tai")!
    precondition(dotEdit.text == "ạ" && dotEdit.selection == 1 && dotEdit.trailing == 1)
    let lateDot = KeyboardInput.replacementEvents(delete: 2, text: "ại", preserving: dotEdit,
                                                   timestamp: 1, source: source)!
    precondition(lateDot.filter { $0.type == .keyDown }.map { $0.getIntegerValueField(.keyboardEventKeycode) }
                 == [kVK_LeftArrow, kVK_LeftArrow, kVK_ANSI_A, kVK_RightArrow].map(Int64.init))
    var earlyDotComposer = TelexComposer()
    for letter in "ta" { precondition(earlyDotComposer.push(letter) == .pass) }
    precondition(earlyDotComposer.push("j") == .rewrite(delete: 1, insert: "ạ", previous: "ta"))
    precondition(earlyDotComposer.push("i") == .pass)
    let earlyDotEdit = SelectedTextEdit(delete: 1, insert: "ạ", previous: "ta")!
    precondition(earlyDotEdit.trailing == 0)
    let earlyDot = KeyboardInput.replacementEvents(delete: 1, text: "ạ", preserving: earlyDotEdit,
                                                    timestamp: 1, source: source)!
    precondition(earlyDot.filter { $0.type == .keyDown }.map { $0.getIntegerValueField(.keyboardEventKeycode) }
                 == [kVK_LeftArrow, kVK_ANSI_A].map(Int64.init))
    let followingI = KeyboardInput.replacementEvents(delete: 0, text: "i", timestamp: 9_000, source: source)!

    precondition(RewriteCaret.assess(CFRange(location: 6, length: 0), in: "em tai nò", after: "tai") == .matches)
    precondition(RewriteCaret.assess(CFRange(location: 6, length: 0), in: "em tro nò", after: "tai") == .mismatch)
    precondition(RewriteCaret.assess(CFRange(location: 3, length: 2), in: "tai nò", after: "tai") == .mismatch)
    // Codex's Dot composer counts its caret without the paragraph break or chip that AXValue has.
    precondition(RewriteCaret.assess(CFRange(location: 11, length: 0), in: "dòng một\nviê", after: "viê") == .matches)
    precondition(RewriteCaret.assess(CFRange(location: 4, length: 0), in: "\u{FFFC} viê", after: "viê") == .matches)
    precondition(RewriteCaret.assess(CFRange(location: 6, length: 0), in: "\u{FFFC}a\nb viê", after: "viê") == .matches)
    precondition(RewriteCaret.assess(CFRange(location: 3, length: 0), in: "a\ntro viê", after: "viê") == .mismatch)
    precondition(RewriteCaret.assess(CFRange(location: 20, length: 0), in: "a\nviê", after: "viê") == .mismatch)
    let longEdit = SelectedTextEdit(delete: 4, insert: "ường", previous: "truong")!
    precondition(longEdit.selection == 2 && longEdit.trailing == 2 && longEdit.text == "ườ")
    let selectedLong = KeyboardInput.replacementEvents(delete: 4, text: "ường", preserving: longEdit,
                                                        timestamp: 1, source: source)!
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 160),
                          styleMask: [.titled], backing: .buffered, defer: false)
    let field = NSTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 160))
    window.contentView = field
    window.makeFirstResponder(field)
    let nativeCases: [(String, NSRange, [CGEvent], String)] = [
        ("Hay", NSRange(location: 3, length: 0), ordinary, "Hãy"),
        ("Hay sau", NSRange(location: 3, length: 0), ordinary, "Hãy sau"),
        ("Haywards", NSRange(location: 3, length: 5), browser, "Hãy"),
        ("Hay", NSRange(location: 3, length: 0), browser, "Hãy"),
        ("dictionary", NSRange(location: 1, length: 9), browserD, "đ"),
        ("truong", NSRange(location: 6, length: 0), selectedLong, "trường"),
        ("tai", NSRange(location: 3, length: 0), lateDot, "tại"),
        ("tai sao", NSRange(location: 3, length: 0), lateDot, "tại sao"),
        ("ta", NSRange(location: 2, length: 0), earlyDot + followingI, "tại"),
        ("ia", NSRange(location: 2, length: 0), lateTone, "ỉa"),
        ("hiên", NSRange(location: 4, length: 0), heldN, "hiện"),
        ("i", NSRange(location: 1, length: 0), earlyTone + followingA, "ỉa")
    ]
    for (initial, range, edits, expected) in nativeCases {
        field.string = initial
        field.setSelectedRange(range)
        for event in edits where event.type == .keyDown {
            field.keyDown(with: NSEvent(cgEvent: event)!)
        }
        precondition(field.string == expected, "AppKit: expected \(expected), got \(field.string)")
        if initial == "tai sao" { precondition(field.selectedRange() == NSRange(location: 3, length: 0)) }
    }

    field.string = "tai"
    field.setSelectedRange(NSRange(location: 3, length: 0))
    for event in lateDot where event.type == .keyDown &&
        event.getIntegerValueField(.keyboardEventKeycode) != kVK_ANSI_A {
        field.keyDown(with: NSEvent(cgEvent: event)!)
    }
    precondition(field.string == "tai", "Ignoring the accent must not delete surrounding letters")

    let suite = "com.sussydev.skey.test." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    var oldSettings = AppearanceSettings()
    oldSettings.hud.position = .top
    oldSettings.hud.scale = 1.25
    defaults.set(try! JSONEncoder().encode(oldSettings), forKey: AppearanceStore.key)
    let appearance = AppearanceStore(defaults: defaults)
    precondition(appearance.settings.hud.position == .top && appearance.settings.hud.scale == 1.25)
    precondition(appearance.settings.hud.presentation == HUDPresentation())
    precondition(appearance.settings.density == .standard)

    func iconPNG(_ size: Int) -> Data {
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        for offset in 0..<(image.bytesPerRow * size) { image.bitmapData![offset] = 255 }
        return image.representation(using: .png, properties: [:])!
    }
    func width(_ image: NSImage?) -> Int? { image?.representations.first?.pixelsWide }
    appearance.setIcon(iconPNG(2), for: .vietnamese)
    let menuBadge = appearance.badge(.vietnamese, scale: 1)
    precondition(width(menuBadge.icon) == 2)
    // One image per language is shared: the menu bar, menu items, settings and notifications agree.
    precondition(width(appearance.icon(.vietnamese, for: .notification)) == 2)
    appearance.setIcon(iconPNG(3), for: .vietnamese, destination: .notification)
    precondition(width(appearance.badge(.vietnamese, scale: 1).icon) == 2, "Shared image wins until split")
    appearance.settings.icons.separateNotification = true
    let overrideBadge = appearance.badge(.vietnamese, scale: 1)
    precondition(overrideBadge.iconRevision != menuBadge.iconRevision)
    precondition(width(overrideBadge.icon) == 3)
    precondition(width(appearance.icon(.vietnamese)) == 2)
    appearance.setIcon(iconPNG(4), for: .english, destination: .notification)
    precondition(width(appearance.badge(.english, scale: 1).icon) == 4)
    appearance.setIcon(nil, for: .vietnamese, destination: .notification)
    precondition(width(appearance.badge(.vietnamese, scale: 1).icon) == 2)
    appearance.settings.icons.separateNotification = false
    // An image chosen only for notifications (the old default tab) also reaches the menu bar.
    precondition(width(appearance.icon(.english)) == 4 && width(appearance.icon(.english, for: .notification)) == 4)
    // Removing the shared image does not let the old notification image come back.
    appearance.setIcon(nil, for: .english)
    precondition(appearance.icon(.english) == nil && appearance.icon(.english, for: .notification) == nil)
    appearance.settings.icons.appIcon = .vietnamese
    precondition(width(appearance.appIconImage) == 2 && appearance.appIconSignature != "standard")
    appearance.settings.icons.appIcon = .standard
    precondition(appearance.appIconImage == nil && appearance.appIconSignature == "standard")
    appearance.settings.menuMark = .imageAndText
    appearance.settings.icons.menuVietnamese = " VN "
    precondition(appearance.settings.menuText(.vietnamese) == "VN" && appearance.settings.menuText(.english) == "EN")
    appearance.settings.hud.typography.font = .serif
    appearance.settings.hud.typography.opacity = 0.7

    appearance.settings.density = .compact
    appearance.settings.hud.position = .bottomRight
    appearance.settings.hud.presentation.content = .icon
    appearance.settings.hud.presentation.iconScale = 1.2
    appearance.settings.hud.presentation.screen = .primary
    appearance.settings.hud.presentation.edgeMargin = 54
    let savedAppearance = AppearanceStore(defaults: defaults)
    precondition(savedAppearance.settings == appearance.settings)
    precondition(savedAppearance.settings.hud.badgeSize == CGSize(width: 50, height: 50))
    let display = CGRect(x: -1000, y: 100, width: 1000, height: 600)
    let badge = CGSize(width: 182, height: 50)
    precondition(HUDPosition.topLeft.origin(size: badge, in: display, margin: 40) == CGPoint(x: -960, y: 610))
    precondition(HUDPosition.bottomRight.origin(size: badge, in: display, margin: 40) == CGPoint(x: -222, y: 140))
    precondition(HUDPosition.center.origin(size: badge, in: display, margin: 0) == CGPoint(x: -591, y: 375))

    func toggles(_ steps: [(CGEventType, CGEventFlags)]) -> Int {
        var chord = ModifierChord()
        return steps.filter { chord.update($0.0, flags: $0.1) }.count
    }
    let cmd: CGEventFlags = .maskCommand, shift: CGEventFlags = .maskShift
    let both: CGEventFlags = [.maskCommand, .maskShift]
    let flags = CGEventType.flagsChanged
    // Press both, release either one first.
    precondition(toggles([(flags, cmd), (flags, both), (flags, shift), (flags, [])]) == 1)
    precondition(toggles([(flags, shift), (flags, both), (flags, cmd), (flags, [])]) == 1)
    // Spam: hold Command and tap Shift three times.
    precondition(toggles([(flags, cmd), (flags, both), (flags, cmd), (flags, both), (flags, cmd),
                          (flags, both), (flags, cmd), (flags, [])]) == 3)
    // Spam: press and release both, three times.
    let tap: [(CGEventType, CGEventFlags)] = [(flags, cmd), (flags, both), (flags, cmd), (flags, [])]
    precondition(toggles(tap + tap + tap) == 3)
    // Command+Shift+4 must not switch, now or when the keys are released.
    precondition(toggles([(flags, cmd), (flags, both), (.keyDown, both), (flags, cmd), (flags, [])]) == 0)
    // Command+Shift+Option is something else.
    let withOption: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate]
    precondition(toggles([(flags, both), (flags, withOption), (flags, both),
                          (flags, cmd), (flags, [])]) == 0)
    // Shift alone or Command alone does nothing.
    precondition(toggles([(flags, shift), (flags, []), (flags, cmd), (flags, [])]) == 0)

    // Typing options.
    func typeOut(_ raw: String, _ configure: (inout ComposerOptions) -> Void) -> String {
        var composer = TelexComposer()
        configure(&composer.options)
        var visible = ""
        for key in raw {
            switch composer.push(key) {
            case .pass: visible.append(key)
            case let .rewrite(delete, insert, previous):
                precondition(visible.hasSuffix(previous))
                visible.removeLast(delete)
                visible += insert
            }
        }
        return visible
    }
    let vniCases = [("Tie61ng Vie65t", "Tiếng Việt"), ("d9u7o7ng2", "đường"), ("duong792", "đường"),
                    ("nguoi72", "người"), ("hoa2", "hòa"), ("mu7a", "mưa"), ("mua7", "mưa"), ("tha8ng", "thăng"),
                    ("a66", "a6"), ("d99", "d9"), ("covid19", "covid19"), ("Vie65t0", "Viêt"), ("2024", "2024"),
                    ("ho7i", "hơi"), ("qua8", "quă"), ("khuy3u", "khuỷu")]
    for (raw, expected) in vniCases {
        let got = typeOut(raw) { $0.method = .vni }
        precondition(got == expected, "VNI \(raw): expected \(expected), got \(got)")
    }
    let modernCases = [("hoaf", "hoà"), ("thuyr", "thuỷ"), ("khoer", "khoẻ"), ("hoangf", "hoàng"),
                       ("quys", "quý"), ("muaf", "mùa"), ("hoa2", "hoà")]
    for (raw, expected) in modernCases {
        let got = typeOut(raw) { $0.modernTone = true; if raw.contains("2") { $0.method = .vni } }
        precondition(got == expected, "modern \(raw): expected \(expected), got \(got)")
    }
    let wCases = [("tw", "tư"), ("nhwng", "nhưng"), ("ww", "w"), ("W", "Ư"), ("mwa", "mưa"), ("wf", "ừ"),
                  ("ddw", "đư"), ("trwowngf", "trường"), ("wz", "ưz")]
    for (raw, expected) in wCases {
        let got = typeOut(raw) { _ in }
        precondition(got == expected, "w \(raw): expected \(expected), got \(got)")
    }
    precondition(typeOut("tw") { $0.standaloneW = false } == "tw")
    // Telex and VNI together.
    let combined = [("Tieengs Vie65t", "Tiếng Việt"), ("ddu7o7ng2", "đường"), ("dduowngf", "đường"),
                    ("nguo72i", "người"), ("hoiw", "hơi"), ("ho7i", "hơi"), ("tha8ng", "thăng"), ("thawng", "thăng"),
                    ("a6s", "ấ"), ("aa1", "ấ"), ("2024", "2024"), ("mp3", "mp3"), ("tw", "tư"), ("d9i", "đi"),
                    ("Vieejt Nam", "Việt Nam"), ("to6i", "tôi")]
    for (raw, expected) in combined {
        let got = typeOut(raw) { $0.methods = [.telex, .vni] }
        precondition(got == expected, "Telex+VNI \(raw): expected \(expected), got \(got)")
    }
    // Like EVKey, an English word keeps its accents while typed and comes back as typed at the space.
    for word in ["terminal", "server", "swift", "with", "address", "window", "class", "chrome", "Docker", "github"] {
        let got = typeOut(word + " ") { _ in }
        precondition(got == word + " ", "English \(word): got \(got)")
    }
    precondition(typeOut("terminal") { _ in } == "tẻminal")
    precondition(typeOut("terminal ") { $0.autoRestore = false } == "tẻminal ")
    precondition(typeOut("terminal") { $0.spellCheck = false } == "tẻminal")
    precondition(typeOut("terminal ddi") { _ in } == "terminal đi", "a restored word must not leak into the next one")
    precondition(typeOut("flys") { _ in } == "flys")
    precondition(typeOut("flys") { $0.spellCheck = false } == "flý")
    precondition(typeOut("Vieetj Nam") { $0.spellCheck = false } == "Việt Nam")

    // Backspace after a space brings the word back for more accents.
    var memory = WordHistory()
    var word = TelexComposer()
    for key in "vieet" { _ = word.push(key) }
    memory.space(after: word)
    word.reset()
    memory.space(after: word)
    precondition(memory.backspace(into: &word) && word.isEmpty, "first Backspace removes the second space")
    precondition(memory.backspace(into: &word) && word.text == "viêt")
    precondition(word.push("j") == .rewrite(delete: 2, insert: "ệt", previous: "viêt"))
    precondition(!memory.backspace(into: &word), "Backspace inside a word is ordinary")

    // Backspace goes back over punctuation and a later word, as in EVKey.
    var deep = WordHistory()
    var current = TelexComposer()
    for key in "khong" { _ = current.push(key) }
    deep.space(after: current)
    current.reset()
    deep.space(after: current)
    for key in "toi" { _ = current.push(key) }
    for _ in 0..<3 {
        precondition(!deep.backspace(into: &current))
        current.backspace()
    }
    precondition(deep.backspace(into: &current) && current.isEmpty, "first the space")
    precondition(deep.backspace(into: &current) && current.text == "khong", "then the comma brings the word back")
    precondition(current.push("o") == .rewrite(delete: 3, insert: "ông", previous: "khong"))

    // Old style: Backspace moves the tone back where a shorter word wants it.
    var moving = TelexComposer()
    for key in "toans" { _ = moving.push(key) }
    precondition(moving.backspace() == .rewrite(delete: 3, insert: "óa", previous: "toán"))

    // Custom shortcuts.
    precondition(ToggleShortcut.commandShift.isValid && ToggleShortcut.commandShift.title == "⇧⌘")
    precondition(!ToggleShortcut(flags: [.maskShift]).isValid, "a single Shift would fire while typing")
    precondition(!ToggleShortcut(flags: [.maskShift], keyCode: kVK_ANSI_A).isValid, "Shift+A is a capital letter")
    precondition(ToggleShortcut(flags: [.maskControl], keyCode: kVK_Space).isValid)
    precondition(ToggleShortcut(flags: [], keyCode: kVK_F5).isValid)
    precondition(ToggleShortcut(flags: [.maskControl], keyCode: kVK_Space).symbols == ["⌃", "Space"])
    func togglesFor(_ target: CGEventFlags, _ steps: [(CGEventType, CGEventFlags)]) -> Int {
        var chord = ModifierChord()
        return steps.filter { chord.update($0.0, flags: $0.1, target: target) }.count
    }
    let ctrlShift: CGEventFlags = [.maskControl, .maskShift]
    precondition(togglesFor(ctrlShift, [(flags, .maskControl), (flags, ctrlShift), (flags, .maskControl), (flags, [])]) == 1)
    precondition(togglesFor(ctrlShift, [(flags, cmd), (flags, both), (flags, cmd), (flags, [])]) == 0,
                 "Command+Shift no longer switches once the shortcut changed")
    precondition(togglesFor(ctrlShift, [(flags, ctrlShift), (.keyDown, ctrlShift), (flags, [])]) == 0)
    // A click while Command+Shift is held is a shortcut, not a language switch.
    precondition(toggles([(flags, cmd), (flags, both), (.leftMouseDown, both), (flags, cmd), (flags, [])]) == 0)
    precondition(toggles([(.leftMouseDown, []), (flags, cmd), (flags, both), (flags, cmd), (flags, [])]) == 1,
                 "a plain click does not spoil the next switch")
    // Command+Shift+4 taken by macOS never reaches SKey, but the keyboard's key-down count moves.
    var hidden = ModifierChord()
    _ = hidden.update(flags, flags: cmd, keyDowns: 7)
    _ = hidden.update(flags, flags: both, keyDowns: 7)
    precondition(!hidden.update(flags, flags: cmd, keyDowns: 8) && !hidden.update(flags, flags: [], keyDowns: 8))
    var plain = ModifierChord()
    _ = plain.update(flags, flags: cmd, keyDowns: 7)
    _ = plain.update(flags, flags: both, keyDowns: 7)
    precondition(plain.update(flags, flags: shift, keyDowns: 7), "no key in between: the chord switches")

    // Settings saved by an older SKey still load, with new options at their defaults.
    let oldInput = try! JSONDecoder().decode(InputPreferences.self, from: Data(#"{"method":"vni"}"#.utf8))
    precondition(oldInput.methods == [.vni] && oldInput.spellCheck && oldInput.shortcut == .commandShift)
    let legacySpelling = try! JSONDecoder().decode(InputPreferences.self, from: Data(#"{"spellCheck":false}"#.utf8))
    precondition(legacySpelling.spellCheck && !legacySpelling.autoRestore, "the old spell check choice becomes auto-restore")
    let newSpelling = try! JSONDecoder().decode(InputPreferences.self,
                                                from: Data(#"{"spellCheck":false,"autoRestore":true}"#.utf8))
    precondition(!newSpelling.spellCheck && newSpelling.autoRestore)
    let badShortcut = try! JSONDecoder().decode(InputPreferences.self,
                                                from: Data(#"{"shortcut":{"modifiers":131072}}"#.utf8))
    precondition(badShortcut.shortcut == .commandShift, "an unusable saved shortcut falls back to Command+Shift")
    let inputSuite = "com.sussydev.skey.test.input." + UUID().uuidString
    let inputDefaults = UserDefaults(suiteName: inputSuite)!
    defer { inputDefaults.removePersistentDomain(forName: inputSuite) }
    let inputStore = InputPreferencesStore(defaults: inputDefaults)
    inputStore.preferences.set(.vni, enabled: true)
    precondition(inputStore.preferences.methods == [.telex, .vni])
    inputStore.preferences.set(.telex, enabled: false)
    inputStore.preferences.set(.vni, enabled: false)
    precondition(inputStore.preferences.methods == [.vni], "the last method stays on")
    inputStore.preferences.set(.telex, enabled: true)
    inputStore.addRule(bundleID: "com.apple.Terminal", name: "Terminal")
    inputStore.updateRule("com.apple.Terminal") { $0.language = .english; $0.typing = .steady }
    inputStore.remember(.vietnamese, for: "com.apple.Notes")
    let reloaded = InputPreferencesStore(defaults: inputDefaults)
    precondition(reloaded.preferences == inputStore.preferences)
    precondition(reloaded.preferences.rule(for: "com.apple.Terminal")?.typing == .steady)
    precondition(reloaded.rememberedMode(for: "com.apple.Notes") == .vietnamese)
    let reloadedAppearance = AppearanceStore(defaults: defaults)
    precondition(reloadedAppearance.settings == appearance.settings)

    // Chromium and WebKit: a typed breaker clears an inline suggestion, with or without one.
    let breaker = KeyboardInput.replacementEvents(delete: 2, text: "ãy", breakCompletion: true,
                                                  timestamp: 1, source: source)!
    for (initial, range) in [("Haywards", NSRange(location: 3, length: 5)), ("Hay", NSRange(location: 3, length: 0)),
                             ("Hay sau", NSRange(location: 3, length: 0))] {
        field.string = initial
        field.setSelectedRange(range)
        for event in breaker where event.type == .keyDown { field.keyDown(with: NSEvent(cgEvent: event)!) }
        let expected = initial == "Hay sau" ? "Hãy sau" : "Hãy"
        precondition(field.string == expected, "breaker on \(initial): got \(field.string)")
    }
    // Notification GIF and sound.
    precondition(HUDOptions().effect == HUDEffect())
    let savedHUD = try! JSONDecoder().decode(HUDOptions.self, from: try! JSONEncoder().encode(HUDOptions()))
    precondition(savedHUD.effect == HUDEffect(), "settings without a sound load the default")
    var loud = HUDEffect()
    loud.volume = 7
    loud.normalize()
    precondition(loud.volume == 1)
    let earlierEffect = try! JSONDecoder().decode(HUDEffect.self, from: Data(
        #"{"style":"burst","color":"language","intensity":1,"shake":true,"streak":true,"sound":"tink","volume":0.4}"#.utf8))
    precondition(earlierEffect == HUDEffect(sound: .tink, volume: 0.4), "entrance effects from earlier versions keep only their sound")
    let unknownSound = try! JSONDecoder().decode(HUDEffect.self, from: Data(#"{"sound":"thunder"}"#.utf8))
    precondition(unknownSound.sound == .none)
    precondition(HUDSound.allCases.compactMap(\.systemName).allSatisfy { NSSound(named: NSSound.Name($0)) != nil })
    let gifStore = AppearanceStore(defaults: defaults)
    precondition(!gifStore.hasEffect)
    let badgeOnly = gifStore.stage(.vietnamese, scale: 1.5, start: Date(), motion: true)
    precondition(badgeOnly.size == badgeOnly.badgeSize, "without a GIF the notification keeps its size")
    gifStore.setEffectAnimation(Data("GIF89a".utf8))
    precondition(gifStore.hasEffect)
    let playing = gifStore.stage(.vietnamese, scale: 1.5, start: Date(), motion: true)
    precondition(playing.size.width == playing.badgeSize.width + 2 * HUDStage.padding * 1.5 &&
                 playing.size.height == playing.badgeSize.height + 2 * HUDStage.padding * 1.5,
                 "the panel leaves room around the badge for the GIF")
    precondition(gifStore.stage(.vietnamese, scale: 1.5, start: Date(), motion: false).size == badgeOnly.badgeSize,
                 "Reduce Motion shows the plain badge")
    precondition(playing.stopped().size == playing.badgeSize, "a hidden notification stops its GIF")
    gifStore.setEffectAnimation(nil)
    precondition(!gifStore.hasEffect)
    // The whole key path as an app sees it: keys go through SKey, and only what reaches the app is typed.
    // Like the apps that lost letters, this app ignores a second key-down for a key it still sees held.
    struct KeyReader {
        var text = ""
        var held: Set<Int64> = []
        /// Set for a virtual machine guest: it types by key code and ignores the text, and ⌘V pastes this.
        var guestClipboard: (() -> String)?
        mutating func receive(_ event: CGEvent) {
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            if event.type == .keyUp { held.remove(code); return }
            guard event.type == .keyDown else { return }
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 && held.contains(code) { return }
            held.insert(code)
            if Int(code) == kVK_Delete {
                if !text.isEmpty { text.removeLast() }
                return
            }
            if let guestClipboard {
                if event.flags.contains(.maskCommand) {
                    if Int(code) == kVK_ANSI_V { text += guestClipboard() }
                    return
                }
                let named: [Int: Character] = [kVK_Space: " ", kVK_ANSI_Period: ".", kVK_ANSI_Comma: ","]
                let letter = named[Int(code)] ?? "abcdefghijklmnopqrstuvwxyz".first { KeyboardInput.keyCode(for: $0) == CGKeyCode(code) }
                if let letter { text += event.flags.contains(.maskShift) ? letter.uppercased() : String(letter) }
                return
            }
            var count = 0
            var units = [UniChar](repeating: 0, count: 8)
            event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &count, unicodeString: &units)
            text += String(utf16CodeUnits: units, count: count)
        }
    }
    enum Step {
        case tap(CGEventType, CGEvent)
        /// Reaches the app without passing SKey (the tap was off, or Secure Input was on).
        case direct(CGEvent)
    }
    func key(_ key: Character, down: Bool, repeated: Bool = false) -> CGEvent {
        let named: [Character: Int] = ["<": kVK_Delete, " ": kVK_Space, ".": kVK_ANSI_Period, ",": kVK_ANSI_Comma,
                                      "[": kVK_ANSI_LeftBracket, "]": kVK_ANSI_RightBracket]
        let code = named[key].map { CGKeyCode($0) } ?? KeyboardInput.keyCode(for: key)!
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
        let units = Array((key == "<" ? "\u{7F}" : String(key)).utf16)
        event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        event.flags = key.isUppercase ? .maskShift : []
        if repeated { event.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
        return event
    }
    /// rollover: each key goes down before the previous one comes up, as in fast typing.
    func strokes(_ text: String, rollover: Bool = false) -> [Step] {
        var steps: [Step] = []
        var waiting: (Character, CGEvent)?
        for typed in text {
            if let (previous, up) = waiting, previous.lowercased() == typed.lowercased() {
                steps.append(.tap(.keyUp, up))
                waiting = nil
            }
            steps.append(.tap(.keyDown, key(typed, down: true)))
            if let (_, up) = waiting { steps.append(.tap(.keyUp, up)) }
            waiting = (typed, key(typed, down: false))
            if !rollover, let (_, up) = waiting {
                steps.append(.tap(.keyUp, up))
                waiting = nil
            }
        }
        if let (_, up) = waiting { steps.append(.tap(.keyUp, up)) }
        return steps
    }
    final class Clipboard { var text = "" }
    let clipboard = Clipboard()
    let tapUnderTest = KeyboardInput()
    tapUnderTest.configure(InputPreferences())
    tapUnderTest.guestPaste = { clipboard.text = $0 }
    tapUnderTest.settle = { _ in }
    func run(_ steps: [Step], in bundleID: String, guest: Bool = false) -> KeyReader {
        tapUnderTest.prepareForTesting(bundleID: bundleID)
        clipboard.text = ""
        var reader = KeyReader()
        if guest { reader.guestClipboard = { clipboard.text } }
        for step in steps {
            switch step {
            case let .tap(type, event):
                if tapUnderTest.handle(type: type, event: event, post: { output, _ in reader.receive(output) }) {
                    reader.receive(event)
                }
            case let .direct(event):
                reader.receive(event)
            }
        }
        return reader
    }
    let sentence = ("Tooi ddax gox tieengs Vieetj trong Claude Code. hieenj chuwx khongo dadx nguwoif tieng <s ",
                    "Tôi đã gõ tiếng Việt trong Claude Code. hiện chữ không đã người tiéng ")
    for app in ["com.microsoft.VSCode", "com.apple.Terminal", "com.apple.TextEdit", "com.google.Chrome"] {
        for rollover in [false, true] {
            let typed = run(strokes(String(repeating: sentence.0, count: 3), rollover: rollover), in: app)
            let expected = String(repeating: sentence.1, count: 3)
                // In a browser Backspace starts the word over, since it may only have closed a suggestion.
                .replacingOccurrences(of: "người tiéng ", with: app == "com.google.Chrome" ? "người tiengs " : "người tiéng ")
            precondition(typed.text == expected, "\(app) rollover=\(rollover): got \(typed.text)")
            precondition(typed.held.isEmpty, "\(app) rollover=\(rollover): keys left down for the app")
        }
    }
    let s = Character("s")
    // Holding the tone key repeats it; its key-up must still reach the app, or the next s is dropped.
    let repeatedTone = run(strokes("tieeng") + [.tap(.keyDown, key(s, down: true))] +
                           (0..<3).map { _ in .tap(.keyDown, key(s, down: true, repeated: true)) } +
                           [.tap(.keyUp, key(s, down: false))] + strokes(" sao sau"), in: "com.microsoft.VSCode")
    precondition(repeatedTone.text == "tiếngsss sao sau" && repeatedTone.held.isEmpty, "got \(repeatedTone.text)")
    // A key-up that never reached SKey must not make it swallow the next key-up of that key.
    let missedUp = run(strokes("tieeng") + [.tap(.keyDown, key(s, down: true)), .direct(key(s, down: false))] +
                       strokes(" sao sau", rollover: true), in: "com.microsoft.VSCode")
    precondition(missedUp.text == "tiếng sao sau" && missedUp.held.isEmpty, "got \(missedUp.text)")
    // macOS turned the tap off for a moment: the word starts over and typing goes on.
    let turnedOff = run(strokes("tiee") + [.tap(.keyDown, key("n", down: true)), .tap(.tapDisabledByTimeout, CGEvent(source: nil)!),
                                        .direct(key("n", down: false))] + strokes("gs vieejt"), in: "com.apple.Terminal")
    precondition(turnedOff.text == "tiêngs việt" && turnedOff.held.isEmpty, "got \(turnedOff.text)")
    // A virtual machine types by key code and drops the text, so accented letters are pasted, as in EVKey.
    let lostMarks = run(strokes("tieengs Vieetj "), in: "com.apple.TextEdit", guest: true)
    precondition(lostMarks.text == "tieng Viet ", "the guest model should drop marks, got \(lostMarks.text)")
    for vm in ["com.parallels.desktop.console", "com.parallels.vm",
               "com.parallels.winapp.f84a3e55d2a5134a7bcd191345471db1.de84ce7bbbc149f2a1ea59f95ad97b21"] {
        for rollover in [false, true] {
            let guest = run(strokes(sentence.0, rollover: rollover), in: vm, guest: true)
            precondition(guest.text == sentence.1 && guest.held.isEmpty, "\(vm): got \(guest.text)")
        }
    }
    // Plain letters after the accent are typed after the paste, not pasted along with it.
    precondition(KeyboardInput.guestSplit("ện") == ("ệ", "n") && KeyboardInput.guestSplit("ười") == ("ườ", "i") &&
                 KeyboardInput.guestSplit("Việt") == ("Việ", "t") && KeyboardInput.guestSplit("ế") == ("ế", ""))
    var pastes: [String] = []
    tapUnderTest.guestPaste = { clipboard.text = $0; pastes.append($0) }
    let codex = run(strokes("hieenj taij nguwowif ", rollover: true), in: "com.parallels.desktop.console", guest: true)
    tapUnderTest.guestPaste = { clipboard.text = $0 }
    precondition(codex.text == "hiện tại người " && codex.held.isEmpty, "got \(codex.text)")
    precondition(pastes.contains("ệ") && pastes.allSatisfy { $0.last.map { !("a"..."z").contains($0) } ?? false }, "got \(pastes)")
    let undone = run(strokes("tieengss Vieetjj "), in: "com.parallels.desktop.console", guest: true)
    let undoneHere = run(strokes("tieengss Vieetjj "), in: "com.apple.TextEdit")
    precondition(undone.text == undoneHere.text, "got \(undone.text), not \(undoneHere.text)")
    precondition(KeyboardInput.isVirtualMachine("com.vmware.fusion") && !KeyboardInput.isVirtualMachine("com.apple.Terminal"))
    // The user's clipboard comes back after the pastes, unless something else copied in between.
    let board = NSPasteboard(name: NSPasteboard.Name("com.sussydev.skey.selftest"))
    defer { board.releaseGlobally() }
    let guestBoard = GuestClipboard(pasteboard: board, restoreDelay: 0.05)
    board.clearContents()
    board.setString("của tôi", forType: .string)
    guestBoard.put("ê")
    guestBoard.put("ếng")
    precondition(board.string(forType: .string) == "ếng")
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    precondition(board.string(forType: .string) == "của tôi", "got \(board.string(forType: .string) ?? "nil")")
    guestBoard.put("ệt")
    board.clearContents()
    board.setString("mới chép", forType: .string)
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    precondition(board.string(forType: .string) == "mới chép")
    let pasteKeys = KeyboardInput.pasteEvents(releasing: [Int64(kVK_ANSI_V)], timestamp: 0, source: CGEventSource(stateID: .privateState)!)!
    precondition(pasteKeys.map { $0.getIntegerValueField(.keyboardEventKeycode) } ==
        [kVK_ANSI_V, kVK_Command, kVK_ANSI_V, kVK_ANSI_V, kVK_Command].map(Int64.init) &&
        pasteKeys.allSatisfy { $0.getIntegerValueField(.eventSourceUserData) == KeyboardInput.generated })
    // ⌘ must wait for Parallels to copy the clipboard into the guest, or the guest pastes the old text.
    precondition(pasteKeys.map(KeyboardInput.pasteWait) == [0, KeyboardInput.clipboardSyncDelay, 0, 5_000, 0],
                 "got \(pasteKeys.map(KeyboardInput.pasteWait))")
    // A click moves the caret, so the word starts over.
    let click = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: .zero, mouseButton: .left)!
    let clicked = run(strokes("tiee") + [.tap(.leftMouseDown, click)] + strokes("ngs"), in: "com.apple.TextEdit")
    precondition(clicked.text == "tiêngs", "got \(clicked.text)")

    // The watchdog rebuilds a tap that is typed at but gets nothing.
    var beat = TapHeartbeat()
    precondition(!beat.stalled(keyboard: 10, seen: 5, watching: true), "the first look only sets the baseline")
    precondition(!beat.stalled(keyboard: 20, seen: 15, watching: true), "keys reach the tap")
    precondition(!beat.stalled(keyboard: 22, seen: 15, watching: true), "a few keys can go to global shortcuts")
    precondition(beat.stalled(keyboard: 30, seen: 15, watching: true), "typing that never reaches the tap")
    precondition(!beat.stalled(keyboard: 50, seen: 15, watching: false), "Secure Input: no tap gets keys")
    precondition(!beat.stalled(keyboard: 60, seen: 15, watching: true), "watching again starts a new baseline")
    var wrapped = TapHeartbeat()
    _ = wrapped.stalled(keyboard: UInt32.max - 1, seen: 0, watching: true)
    precondition(wrapped.stalled(keyboard: 3, seen: 0, watching: true), "the keyboard counter wraps around")


    // Drawn notifications: templates, saving, sizes, drawing geometry, pictures and sharing.
    for template in HUDTemplate.allCases {
        let design = template.design()
        let saved = try! JSONDecoder().decode(HUDDesign.self, from: try! JSONEncoder().encode(design))
        precondition(saved == design, "\(template) survives saving")
        var normalized = design
        normalized.normalize()
        precondition(normalized == design, "\(template) is within the limits")
    }
    let squiggle = HUDPoints([CGPoint(x: 0.123456, y: 0.987654), CGPoint(x: 1, y: 0)])
    let squiggleBack = try! JSONDecoder().decode(HUDPoints.self, from: try! JSONEncoder().encode(squiggle))
    precondition(zip(squiggle.points, squiggleBack.points).allSatisfy { abs($0.x - $1.x) < 0.0001 && abs($0.y - $1.y) < 0.0001 })
    var drawnHUD = HUDOptions()
    var drawnLibrary = HUDDesignLibrary()
    drawnLibrary.designs = [HUDTemplate.tile.design(), HUDTemplate.floating.design()]
    drawnLibrary.english = drawnLibrary.designs[1].id
    drawnHUD.designs = drawnLibrary
    drawnHUD.style = .custom
    drawnHUD.normalize()
    precondition(drawnHUD.design(for: .vietnamese)?.name == "Ô phím" && drawnHUD.design(for: .english)?.name == "Chữ nổi",
                 "each language shows its own design")
    precondition(try! JSONDecoder().decode(HUDOptions.self, from: try! JSONEncoder().encode(drawnHUD)) == drawnHUD)
    var emptyCustom = HUDOptions()
    emptyCustom.style = .custom
    emptyCustom.normalize()
    precondition(emptyCustom.style == .capsule, "Tự thiết kế without any design falls back to a built-in style")

    let designSuite = "com.sussydev.skey.test.designs." + UUID().uuidString
    let designDefaults = UserDefaults(suiteName: designSuite)!
    defer { designDefaults.removePersistentDomain(forName: designSuite) }
    let designStore = AppearanceStore(defaults: designDefaults)
    let firstDesign = designStore.addDesign(HUDTemplate.capsule.design())!
    precondition(designStore.badgeSize(.vietnamese) == HUDStyle.capsule.size, "drawings wait until Tự thiết kế is on")
    designStore.assignDesign(firstDesign, to: .vietnamese)
    precondition(designStore.settings.hud.style == .custom && designStore.badgeSize(.vietnamese) == CGSize(width: 182, height: 50))
    let dot = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let dotPNG = dot.representation(using: .png, properties: [:])!
    let pictureID = designStore.addDesignImage(dotPNG)!
    var withPicture = designStore.design(firstDesign)!
    var pictureLayer = HUDLayer(kind: .image, frame: CGRect(x: 0, y: 0, width: 20, height: 20))
    pictureLayer.imageID = pictureID
    withPicture.layers.append(pictureLayer)
    designStore.updateDesign(withPicture)
    let importedDesign = try! designStore.importDesign(designStore.exportDesign(firstDesign)!)
    let importedPicture = designStore.design(importedDesign)!.layers.last!.imageID!
    precondition(importedPicture != pictureID && designStore.designImages(for: designStore.design(importedDesign)).count == 1,
                 "a shared design brings its picture under a new name")
    designStore.removeDesign(importedDesign)
    precondition(designStore.designImages(for: designStore.design(firstDesign)).count == 1, "the original keeps its picture")
    precondition((try? designStore.importDesign(Data("{}".utf8))) == nil, "other files are refused")
    let reloadedDesigns = AppearanceStore(defaults: designDefaults)
    precondition(reloadedDesigns.settings.hud.designs == designStore.settings.hud.designs)
    precondition(reloadedDesigns.designImages(for: reloadedDesigns.design(firstDesign)).count == 1)

    func opaquePixels<V: View>(_ view: V, _ size: CGSize) -> Int {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return 0 }
        host.cacheDisplay(in: host.bounds, to: rep)
        var count = 0
        for x in 0..<rep.pixelsWide {
            for y in 0..<rep.pixelsHigh where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 { count += 1 }
        }
        return count * Int(size.width) / max(rep.pixelsWide, 1) * Int(size.height) / max(rep.pixelsHigh, 1)
    }
    let plainSettings = AppearanceSettings()
    let drawnSize = CGSize(width: 200, height: 64)
    precondition(opaquePixels(HUDDesignView(design: HUDTemplate.capsule.design(), settings: plainSettings, mode: .vietnamese,
                                            icon: nil, images: [:]), drawnSize) > 182 * 50 * 3 / 4, "the capsule draws its background")
    precondition(opaquePixels(HUDDesignView(design: HUDTemplate.blank.design(), settings: plainSettings, mode: .vietnamese,
                                            icon: nil, images: [:]), drawnSize) == 0, "a blank page draws nothing")
    var englishOnly = HUDTemplate.blank.design()
    var englishLine = HUDGeometry.stroke([CGPoint(x: 10, y: 10), CGPoint(x: 190, y: 54)], paint: .fixed(0xFF0000), width: 6)
    englishLine.languages = .english
    englishOnly.layers = [englishLine]
    precondition(opaquePixels(HUDDesignView(design: englishOnly, settings: plainSettings, mode: .english,
                                            icon: nil, images: [:]), drawnSize) > 600, "a drawn line shows")
    precondition(opaquePixels(HUDDesignView(design: englishOnly, settings: plainSettings, mode: .vietnamese,
                                            icon: nil, images: [:]), drawnSize) == 0, "an English-only layer hides in Vietnamese")

    let box = HUDLayer(kind: .rectangle, frame: CGRect(x: 10, y: 10, width: 40, height: 20))
    precondition(HUDGeometry.resized(box, handle: HUDHandle(dx: 1, dy: 0), to: CGPoint(x: 70, y: 0), keepAspect: false).frame
                 == CGRect(x: 10, y: 10, width: 60, height: 20), "dragging the right side keeps the left side")
    var turnedBox = box
    turnedBox.rotation = 90
    let longer = HUDGeometry.resized(turnedBox, handle: HUDHandle(dx: 1, dy: 0), to: CGPoint(x: 30, y: 50), keepAspect: false)
    precondition(abs(longer.width - 50) < 0.001 && abs(longer.center.x - 30) < 0.001 && abs(longer.center.y - 25) < 0.001,
                 "a rotated layer grows along its own side")
    let keptShape = HUDGeometry.resized(box, handle: HUDHandle(dx: 1, dy: 1), to: CGPoint(x: 130, y: 30), keepAspect: true)
    precondition(abs(keptShape.width / keptShape.height - 2) < 0.001 && abs(keptShape.x - 10) < 0.001 && abs(keptShape.y - 10) < 0.001)
    precondition(HUDGeometry.rotation(of: box, toward: CGPoint(x: 30, y: -100), step: nil) == 0)
    precondition(HUDGeometry.rotation(of: box, toward: CGPoint(x: 130, y: 21), step: nil) == 90, "close to a right angle snaps")
    precondition(HUDGeometry.rotation(of: box, toward: CGPoint(x: 130, y: 60), step: 15).truncatingRemainder(dividingBy: 15) == 0)
    precondition(HUDGeometry.contains(turnedBox, CGPoint(x: 30, y: 38), slop: 0) && !HUDGeometry.contains(turnedBox, CGPoint(x: 48, y: 20), slop: 0))
    let straight = (0...100).map { CGPoint(x: Double($0), y: Double($0) / 2) }
    precondition(HUDGeometry.simplify(straight, tolerance: 0.35).count == 2)
    let bent = Array(straight.prefix(51)) + (1...50).map { CGPoint(x: 50, y: 25 + Double($0)) }
    precondition(HUDGeometry.simplify(bent, tolerance: 0.35).count == 3)
    let flat = HUDGeometry.stroke([CGPoint(x: 10, y: 20), CGPoint(x: 30, y: 20)], paint: HUDPaint(.accent), width: 2)
    precondition(flat.frame == CGRect(x: 10, y: 19.5, width: 20, height: 1) &&
                 flat.points?.points == [CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)])
    print("Telex, VNI, typing options, key path, protected text edits, shortcuts, icons, notification GIF and sound, drawn notifications, and settings checks passed.")
}
