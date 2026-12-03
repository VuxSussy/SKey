// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import Carbon
import CoreGraphics
import Foundation

func runSelfTests() {
    let cases = [
        ("dd", "đ"), ("DD", "Đ"), ("dddw", "ddw"), ("Haxy", "Hãy"), ("Hayx", "Hãy"),
        ("Tieengs Vieetj", "Tiếng Việt"), ("Nguowif", "Người"), ("dduowngf", "đường"),
        ("truowngf", "trường"), ("truowfng", "trường"), ("NGUOWIF", "NGƯỜI"),
        ("quas gif gias", "quá gì giá"), ("Hoaf", "Hòa"), ("Toans", "Toán"),
        ("ngoais", "ngoái"), ("dduwowcj", "được"), ("coww", "cow"), ("ass", "as"),
        ("Vieetjz", "Viet"), ("Ctrl-c", "Ctrl-c"), ("clear", "clear"), ("test", "tét"),
        ("chuyeenr ngoon nguwx", "chuyển ngôn ngữ"), ("HAYX", "HÃY"),
        ("giuwax", "giữa"), ("thuowr", "thuở"), ("quys", "quý"), ("nguyeenx", "nguyễn"),
        ("hoangf", "hoàng"), ("uoongs", "uống"), ("khuyur", "khuỷu"), ("class", "class"),
        ("huow", "huơ"), ("thuowng", "thương"), ("tuowi", "tươi"), ("dduowcj", "được"),
        ("hoiw", "hơi"), ("muaw", "mưa"), ("cuuws", "cứu"), ("xoawn", "xoăn"), ("guiwr", "gửi"),
        ("ruouwj", "rượu"), ("nguoiwf", "người"), ("phair", "phải"), ("phari", "phải"), ("quaw", "quă")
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

    let source = CGEventSource(stateID: .privateState)!
    let events = KeyboardInput.replacementEvents(delete: 2, text: "ãy", timestamp: 1, source: source)!
    precondition(events.map(\.type) == [.keyDown, .keyUp, .keyDown, .keyUp, .keyDown, .keyUp, .keyDown, .keyUp])
    var rendered = "Hay"
    for event in events where event.type == .keyDown {
        if event.getIntegerValueField(.keyboardEventKeycode) == kVK_Delete {
            rendered.removeLast()
        } else {
            var units = [UniChar](repeating: 0, count: 4)
            var count = 0
            event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &count, unicodeString: &units)
            rendered += String(decoding: units.prefix(count), as: UTF16.self)
        }
    }
    precondition(rendered == "Hãy")

    // Browser autocompletion: "Hay" + selected "wards" must become "Hãy" without losing a letter.
    var field = "Haywards"
    var selection = "wards".count
    let browserEvents = KeyboardInput.replacementEvents(delete: 2, text: "ãy", breakCompletion: true,
                                                        timestamp: 1, source: source)!
    for event in browserEvents where event.type == .keyDown {
        if event.getIntegerValueField(.keyboardEventKeycode) == kVK_Delete {
            if selection > 0 { field.removeLast(selection); selection = 0 } else { field.removeLast() }
        } else {
            var units = [UniChar](repeating: 0, count: 4)
            var count = 0
            event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &count, unicodeString: &units)
            if selection > 0 { field.removeLast(selection); selection = 0 }
            field += String(decoding: units.prefix(count), as: UTF16.self)
        }
    }
    precondition(field == "Hãy", "browser completion: got \(field)")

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
    print("Telex, minimal edits, browser completion, and shortcut checks passed.")
}
