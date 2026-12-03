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
        ("chuyeenr ngoon nguwx", "chuyển ngôn ngữ"), ("HAYX", "HÃY")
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

    let previous = "Hay"
    precondition(BrowserEditContext.assess(value: "Hay", range: CFRange(location: 3, length: 0),
                                           previous: previous) == .plain)
    precondition(BrowserEditContext.assess(value: "Haywards", range: CFRange(location: 3, length: 5),
                                           previous: previous) == .clearCompletion)
    precondition(BrowserEditContext.assess(value: "Haywards", range: CFRange(location: 3, length: 2),
                                           previous: previous) == .unsafe)
    precondition(BrowserEditContext.assess(value: "Xay", range: CFRange(location: 3, length: 0),
                                           previous: previous) == .unsafe)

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

    func checkChord(first: CGEventFlags, second: CGEventFlags) {
        var chord = ModifierChord()
        let combined: CGEventFlags = [.maskCommand, .maskShift]
        precondition(!chord.update(.flagsChanged, flags: first))
        precondition(!chord.update(.flagsChanged, flags: combined))
        precondition(!chord.update(.flagsChanged, flags: second))
        precondition(chord.update(.flagsChanged, flags: []))
        precondition(!chord.update(.flagsChanged, flags: []))
        precondition(!chord.update(.flagsChanged, flags: combined))
        precondition(!chord.update(.keyDown, flags: combined))
        precondition(!chord.update(.flagsChanged, flags: []))
    }
    checkChord(first: .maskCommand, second: .maskShift)
    checkChord(first: .maskShift, second: .maskCommand)
    print("Telex, minimal edits, browser completion, and shortcut checks passed.")
}
