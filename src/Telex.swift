// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// The result of processing one physical key. A rewrite changes only the differing suffix.
enum KeystrokeEdit: Equatable {
    case pass
    case rewrite(delete: Int, insert: String, previous: String)

    /// typed: the key that was pressed, so text that only gains that key is a pass.
    static func compare(_ before: String, _ after: String, typed: Character? = nil) -> Self {
        if after == before + (typed.map { String($0) } ?? "") { return .pass }
        let common = zip(before, after).prefix(while: { $0.0 == $0.1 }).count
        return .rewrite(delete: before.count - common, insert: String(after.dropFirst(common)), previous: before)
    }

    /// The same edit with the key that ended the word, such as a space, typed after it.
    func followed(by typed: Character) -> Self {
        guard case let .rewrite(delete, insert, previous) = self else { return .pass }
        return .rewrite(delete: delete, insert: insert + String(typed), previous: previous)
    }
}

enum InputMethod: String, Codable, CaseIterable {
    case telex, vni

    var title: String { self == .telex ? "Telex" : "VNI" }
    var example: String {
        self == .telex ? "Tieengs Vieetj → Tiếng Việt" : "Tie61ng Vie65t → Tiếng Việt"
    }
}

struct ComposerOptions: Equatable {
    /// Several methods can be active together, such as Telex letters and VNI digits.
    var methods: Set<InputMethod> = [.telex]
    var method: InputMethod {
        get { methods.contains(.telex) ? .telex : .vni }
        set { methods = [newValue] }
    }
    /// "hoà, thuỷ, khoẻ" instead of "hòa, thủy, khỏe".
    var modernTone = false
    /// As in EVKey: a word that cannot be Vietnamese takes no more accents, so focus and zoom stay as typed.
    var spellCheck = true
    /// At a space or punctuation, a word that is not Vietnamese comes back as typed (tẻminal → terminal).
    var autoRestore = true
    /// Telex: a lone "w" becomes "ư" (nhw → như). "ww" gives a plain "w".
    var standaloneW = true
}

/// One word being typed, composed the way EVKey composes it.
///
/// EVKey types with UniKey's engine (ukengine by Pham Kim Long, LGPL-2.0-or-later), so these rules follow it.
/// Each letter records how far back its syllable's first consonant, vowels and final consonant end; vowel groups
/// and consonant clusters come from the tables at the end. Accent keys may come anywhere after the letter they
/// change (khongo → không, dadx → đã, nguwoif → người), and with spell check a word that cannot be Vietnamese
/// takes no new accents but keeps those it has. EVKey's own changes are kept: the "kr" cluster (Krông), more
/// vowels after k and q, "uơ" only after h and th, no "uơ" + i → "ươi" step, z as a foreign letter like f, j
/// and w, and ~ ` ^ as word breaks.
struct TelexComposer {
    private enum Form { case nonVietnamese, c, v, cv, vc, cvc }

    private struct Entry {
        let key: Character
        /// Lowercase letter without its tone; nil for digits.
        var letter: Character?
        let caps: Bool
        /// 1 sắc, 2 huyền, 3 hỏi, 4 ngã, 5 nặng.
        var tone = 0
        var form = Form.nonVietnamese
        /// Steps back to the last letter of the first consonant, of the vowels, of the final consonant; -1: none.
        var c1 = -1, v = -1, c2 = -1
        /// The vowel group or consonant cluster that ends at this letter; -1: none.
        var sequence = -1

        init(key: Character, letter: Character?, caps: Bool) {
            self.key = key
            self.letter = letter
            self.caps = caps
        }
    }

    private enum Hook { case all, uo, bowl }
    private enum Event { case tone(Int), roof(Character?), hook(Hook), telexW, stroke, mapped, normal }
    private enum Kind { case wordBreak, foreign, letter }

    private struct Key {
        let typed: Character
        var event = Event.normal
        var kind: Kind
        var letter: Character?
        var caps: Bool

        init(_ typed: Character) {
            self.typed = typed
            kind = TelexComposer.kind(of: typed)
            letter = typed.isLetter ? Character(typed.lowercased()) : nil
            caps = typed.isUppercase
        }

        /// The key as an ordinary character, after its accent did not apply.
        mutating func asTyped() {
            self = Key(typed)
        }
    }

    private struct Stroke {
        let key: Character
        var converted: Bool
    }

    private static let longestWord = 24
    private var entries: [Entry] = []
    /// The keys typed for this word, so an English word can be given back as typed.
    private var strokes: [Stroke] = []
    /// After "dd" the word is not spell checked until it is spelled right again, because đ starts many abbreviations.
    private var singleMode = false
    private var wordEnded = false
    /// Telex: the last "w" became the letter "ư", so the next "w" tries that first (www → ww).
    private var wIsLetter = false
    private var literalUntilBoundary = false
    /// The word that the last key ended, for Backspace to bring back.
    private var endedWord: (entries: [Entry], strokes: [Stroke])?
    var options = ComposerOptions()

    var text: String { entries.map(Self.render).joined() }
    /// Also false while a long word passes through as typed, since its letters are on screen.
    var isEmpty: Bool { entries.isEmpty && !literalUntilBoundary }

    mutating func reset() {
        entries.removeAll(keepingCapacity: true)
        strokes.removeAll(keepingCapacity: true)
        singleMode = false
        wordEnded = false
        literalUntilBoundary = false
        endedWord = nil
    }

    mutating func push(_ typed: Character) -> KeystrokeEdit {
        guard Self.takes(typed) else { reset(); return .pass }
        if literalUntilBoundary || entries.count >= Self.longestWord {
            let boundary = Self.kind(of: typed) == .wordBreak
            reset()
            literalUntilBoundary = !boundary
            return .pass
        }
        let before = text
        var key = makeKey(typed)
        wordEnded = false
        endedWord = nil
        _ = process(&key)
        if options.spellCheck, let last = entries.indices.last, entries[last].form != .nonVietnamese,
           entries[last].form != .c, entries[..<last].contains(where: { $0.letter == "đ" }) {
            // EVKey: once a word with đ is spelled right again, spell checking resumes (ddakas → đakas).
            singleMode = false
        }
        if let last = entries.indices.last, entries[last].form == .nonVietnamese, key.kind == .letter,
           !options.spellCheck || singleMode {
            // Not checking spelling: the letter that broke the word starts a new part of it.
            startOver(at: last)
        }
        if wordEnded {
            let after = text + String(typed)
            let word = (entries, strokes)
            reset()
            endedWord = word
            return KeystrokeEdit.compare(before, after, typed: typed)
        }
        let after = text
        if !entries.isEmpty { strokes.append(Stroke(key: typed, converted: after != before + String(typed))) }
        return KeystrokeEdit.compare(before, after, typed: typed)
    }

    /// Printable ASCII, space included, goes to the composer. Anything else ends the word and passes.
    static func takes(_ typed: Character) -> Bool {
        typed.asciiValue.map { $0 >= 32 && $0 < 127 } ?? false
    }

    /// The word that the key just pushed ended, as when Telex [ could not type ơ and stayed a bracket.
    mutating func takeEndedWord() -> TelexComposer? {
        guard let endedWord else { return nil }
        self.endedWord = nil
        var word = TelexComposer()
        word.options = options
        word.entries = endedWord.entries
        word.strokes = endedWord.strokes
        word.wIsLetter = wIsLetter
        return word
    }

    /// Space and punctuation that end the word outright; Telex [ ] { } first try to type ơ and ư.
    func endsWord(_ typed: Character) -> Bool {
        Self.kind(of: typed) == .wordBreak && !(options.methods.contains(.telex) && "[]{}".contains(typed))
    }

    /// A space or punctuation ends the word: with auto-restore, a word that is not Vietnamese comes back as typed.
    mutating func finishWord() -> KeystrokeEdit {
        let before = text
        singleMode = false
        restoreIfNotVietnamese()
        return KeystrokeEdit.compare(before, text)
    }

    /// Removes the last letter. A rewrite also moves the tone (old style: toán → tóa).
    @discardableResult
    mutating func backspace() -> KeystrokeEdit {
        guard let cur = entries.indices.last else { return .pass }
        if !strokes.isEmpty { strokes.removeLast() }
        let entry = entries[cur]
        guard cur > 0, entry.form != .nonVietnamese, entry.form != .c,
              [.v, .cv].contains(entries[cur - 1].form), entries[cur - 1].sequence >= 0 else {
            entries.removeLast()
            return .pass
        }
        let before = text
        let vEnd = cur - entry.v
        let group = entries[vEnd].sequence
        let vStart = vEnd - Self.vowelGroups[group].letters.count + 1
        let oldTonePos = vStart + tonePosition(group, terminated: vEnd == cur)
        let newTonePos = vStart + tonePosition(entries[cur - 1].sequence, terminated: true)
        let tone = entries[oldTonePos].tone
        if tone == 0 || oldTonePos == newTonePos || (oldTonePos == cur && entry.tone != 0) {
            entries.removeLast()
            return .pass
        }
        moveTone(tone, from: oldTonePos, to: newTonePos)
        entries.removeLast()
        return KeystrokeEdit.compare(before, text)
    }

    // MARK: Keys

    private static let wordBreaks = Set(",;:.\"'!? <>=+-*/\\_@#$%&(){}[]|~\u{60}^")

    private static func kind(of typed: Character) -> Kind {
        if wordBreaks.contains(typed) { return .wordBreak }
        if typed.isLetter { return "fjwzFJWZ".contains(typed) ? .foreign : .letter }
        return .foreign
    }

    private func makeKey(_ typed: Character) -> Key {
        var key = Key(typed)
        if options.methods.contains(.telex) {
            switch typed.lowercased() {
            case "z": key.event = .tone(0)
            case "s": key.event = .tone(1)
            case "f": key.event = .tone(2)
            case "r": key.event = .tone(3)
            case "x": key.event = .tone(4)
            case "j": key.event = .tone(5)
            case "w": key.event = options.standaloneW ? .telexW : .hook(.all)
            case "a": key.event = .roof("â")
            case "e": key.event = .roof("ê")
            case "o": key.event = .roof("ô")
            case "d": key.event = .stroke
            case "[", "{", "]", "}":
                key.event = .mapped
                key.kind = .letter
                key.letter = "[{".contains(typed) ? "ơ" : "ư"
                key.caps = "{}".contains(typed)
            default: break
            }
        }
        if case .normal = key.event, options.methods.contains(.vni), let digit = typed.wholeNumberValue {
            switch digit {
            case 0...5: key.event = .tone(digit)
            case 6: key.event = .roof(nil)
            case 7: key.event = .hook(.uo)
            case 8: key.event = .hook(.bowl)
            default: key.event = .stroke
            }
        }
        return key
    }

    private mutating func process(_ key: inout Key) -> Bool {
        switch key.event {
        case let .tone(tone): return addTone(tone, &key)
        case let .roof(target): return addRoof(target, &key)
        case let .hook(hook): return addHook(hook, &key)
        case .telexW: return addTelexW(&key)
        case .stroke: return addStroke(&key)
        case .mapped: return addMapped(&key)
        case .normal: return append(&key)
        }
    }

    // MARK: Letters

    /// Adds the key as a character. Returns false when it simply shows as typed.
    private mutating func append(_ key: inout Key) -> Bool {
        switch key.kind {
        case .wordBreak:
            singleMode = false
            wordEnded = true
            return restoreIfNotVietnamese()
        case .foreign:
            entries.append(Entry(key: key.typed, letter: key.letter, caps: key.caps))
            return false
        case .letter:
            guard let letter = key.letter else { return false }
            if Self.isVowel(letter) {
                // The u of qu and the i of gi belong to the consonant.
                if let last = entries.last, last.form == .c,
                   (last.sequence == Self.q && letter == "u") || (last.sequence == Self.g && letter == "i") {
                    return appendConsonant(key)
                }
                // EVKey: i or u after "ưo" ends the syllable like a final consonant, so ưo becomes ươ (ngưoi → ngươi).
                if letter == "i" || letter == "u", let last = entries.last, last.sequence == Self.ưo,
                   last.form == .v || last.form == .cv {
                    return appendConsonant(key)
                }
                return appendVowel(key)
            }
            return appendConsonant(key)
        }
    }

    private mutating func appendVowel(_ key: Key) -> Bool {
        guard let letter = key.letter else { return false }
        entries.append(Entry(key: key.typed, letter: letter, caps: key.caps))
        let cur = entries.count - 1
        guard cur > 0 else {
            entries[cur].form = .v
            entries[cur].v = 0
            entries[cur].sequence = Self.vowelIndex[String(letter)] ?? -1
            return false
        }
        let prev = entries[cur - 1]
        switch prev.form {
        case .nonVietnamese, .vc, .cvc:
            return false
        case .v, .cv:
            let group = prev.sequence
            let letters = Self.vowelGroups[group].letters
            let prevTonePos = cur - letters.count + tonePosition(group, terminated: true)
            let tone = entries[prevTonePos].tone
            var newGroup = letters.count == 3 ? -1 : Self.vowelIndex[String(letters + [letter])] ?? -1
            if newGroup >= 0, prev.form == .cv, !Self.validCV(entries[cur - 1 - prev.c1].sequence, newGroup) {
                newGroup = -1
            }
            guard newGroup >= 0 else { return false }
            entries[cur].form = prev.form
            entries[cur].c1 = prev.form == .cv ? prev.c1 + 1 : -1
            entries[cur].v = 0
            entries[cur].sequence = newGroup
            if tone != 0 {
                let newTonePos = cur - letters.count + tonePosition(newGroup, terminated: true)
                if newTonePos != prevTonePos {
                    moveTone(tone, from: prevTonePos, to: newTonePos)
                    return true
                }
            }
        case .c:
            let group = Self.vowelIndex[String(letter)] ?? -1
            guard Self.validCV(prev.sequence, group) else { return false }
            entries[cur].form = .cv
            entries[cur].c1 = 1
            entries[cur].v = 0
            entries[cur].sequence = group
            if prev.sequence == Self.gi && prev.tone != 0 {
                // gì + a → già: the tone moves from the i of gi to the vowel.
                entries[cur].tone = prev.tone
                entries[cur - 1].tone = 0
                return true
            }
        }
        return false
    }

    private mutating func appendConsonant(_ key: Key) -> Bool {
        guard let letter = key.letter else { return false }
        entries.append(Entry(key: key.typed, letter: letter, caps: key.caps))
        let cur = entries.count - 1
        let single = Self.clusterIndex[String(letter)] ?? -1
        guard cur > 0 else {
            entries[cur].form = .c
            entries[cur].c1 = 0
            entries[cur].sequence = single
            return false
        }
        let prev = entries[cur - 1]
        switch prev.form {
        case .nonVietnamese:
            return false
        case .v, .cv:
            let group = prev.sequence
            // "uơ" or "ưo" followed by a final consonant is "ươ" (huơ + ng → hương).
            let newGroup = group == Self.uơ || group == Self.ưo ? Self.ươ : group
            let onset = prev.c1 >= 0 ? entries[cur - 1 - prev.c1].sequence : -1
            guard Self.validCVC(onset, newGroup, single) else { return false }
            var changed = false
            if group == Self.ưo {
                entries[cur - 1].letter = "ơ"
                entries[cur - 1].sequence = Self.ươ
                changed = true
            } else if group == Self.uơ {
                entries[cur - 2].letter = "ư"
                entries[cur - 2].sequence = Self.ư
                entries[cur - 1].sequence = Self.ươ
                changed = true
            }
            if prev.form == .v {
                entries[cur].form = .vc
            } else {
                entries[cur].form = .cvc
                entries[cur].c1 = prev.c1 + 1
            }
            entries[cur].c2 = 0
            entries[cur].v = 1
            entries[cur].sequence = single
            let oldTonePos = cur - Self.vowelGroups[group].letters.count + tonePosition(group, terminated: true)
            let tone = entries[oldTonePos].tone
            if tone != 0 {
                let newTonePos = cur - Self.vowelGroups[newGroup].letters.count + tonePosition(newGroup, terminated: false)
                if newTonePos != oldTonePos {
                    moveTone(tone, from: oldTonePos, to: newTonePos)
                    return true
                }
            }
            return changed
        case .c, .vc, .cvc:
            let cluster = prev.sequence
            var newCluster = -1
            if cluster >= 0, Self.clusters[cluster].letters.count < 3 {
                newCluster = Self.clusterIndex[String(Self.clusters[cluster].letters + [letter])] ?? -1
            }
            if newCluster >= 0, prev.form != .c {
                let onset = prev.c1 >= 0 ? entries[cur - 1 - prev.c1].sequence : -1
                if !Self.validCVC(onset, entries[cur - 1 - prev.v].sequence, newCluster) { newCluster = -1 }
            }
            guard newCluster >= 0 else { return false }
            entries[cur].form = prev.form
            switch prev.form {
            case .c:
                entries[cur].c1 = 0
            case .vc:
                entries[cur].c2 = 0
                entries[cur].v = prev.v + 1
            default:
                entries[cur].c1 = prev.c1 + 1
                entries[cur].c2 = 0
                entries[cur].v = prev.v + 1
            }
            entries[cur].sequence = newCluster
            return false
        }
    }

    /// Without spell check, the letter that made the word impossible starts a fresh syllable.
    private mutating func startOver(at index: Int) {
        guard let letter = entries[index].letter else { return }
        entries[index].c1 = -1
        entries[index].c2 = -1
        entries[index].v = -1
        if Self.isVowel(letter) {
            entries[index].form = .v
            entries[index].v = 0
            entries[index].sequence = Self.vowelIndex[String(letter)] ?? -1
        } else {
            entries[index].form = .c
            entries[index].c1 = 0
            entries[index].sequence = Self.clusterIndex[String(letter)] ?? -1
        }
    }

    // MARK: Accents

    private mutating func addTone(_ tone: Int, _ key: inout Key) -> Bool {
        guard let cur = entries.indices.last else { return append(&key) }
        let entry = entries[cur]
        if entry.form == .c && (entry.sequence == Self.gi || entry.sequence == Self.gin) {
            // gì, gìn: the tone sits on the i of gi.
            let pos = entry.sequence == Self.gi ? cur : cur - 1
            return setTone(tone, at: pos, &key)
        }
        guard entry.v >= 0 else { return append(&key) }
        let vEnd = cur - entry.v
        let group = entries[vEnd].sequence
        if entry.form == .vc || entry.form == .cvc, Self.stopFinals.contains(entry.sequence), (2...4).contains(tone) {
            return append(&key)   // c, ch, p, t take only sắc and nặng
        }
        let pos = vEnd - Self.vowelGroups[group].letters.count + 1 + tonePosition(group, terminated: vEnd == cur)
        return setTone(tone, at: pos, &key)
    }

    private mutating func setTone(_ tone: Int, at pos: Int, _ key: inout Key) -> Bool {
        if entries[pos].tone == 0 && tone == 0 { return append(&key) }
        if entries[pos].tone == tone {
            // The same tone key again takes the tone off and types the key: ass → as.
            entries[pos].tone = 0
            singleMode = false
            _ = append(&key)
            return true
        }
        entries[pos].tone = tone
        return true
    }

    private mutating func addRoof(_ target: Character?, _ key: inout Key) -> Bool {
        guard let cur = entries.indices.last, entries[cur].v >= 0 else { return append(&key) }
        let vEnd = cur - entries[cur].v
        let group = entries[vEnd].sequence
        let info = Self.vowelGroups[group]
        let vStart = vEnd - info.letters.count + 1
        let oldTonePos = vStart + tonePosition(group, terminated: vEnd == cur)
        let tone = entries[oldTonePos].tone
        // ưo, ươ, ưoi, ươi + o → uô, uôi.
        let bothUO = group == Self.ưo || group == Self.ươ || group == Self.ưoi || group == Self.ươi
        var newGroup = bothUO ? Self.vowelIndex[String(["u", "ô"] + info.letters.dropFirst(2))] ?? -1 : info.withRoof
        let removed = newGroup < 0
        if removed {
            // The roof is already there: the key takes it off and is typed (aaa → aa).
            guard info.roofAt >= 0, let current = entries[vStart + info.roofAt].letter else { return append(&key) }
            if let target, current != target { return append(&key) }
            var letters = info.letters
            letters[info.roofAt] = current == "â" ? "a" : current == "ê" ? "e" : "o"
            newGroup = Self.vowelIndex[String(letters)] ?? -1
            guard newGroup >= 0 else { return append(&key) }
            entries[vStart + info.roofAt].letter = letters[info.roofAt]
        } else {
            let roofed = Self.vowelGroups[newGroup]
            let mark = roofed.letters[roofed.roofAt]
            if let target, mark != target { return append(&key) }
            guard Self.validCVC(onset(of: cur), newGroup, coda(of: cur)) else { return append(&key) }
            if bothUO {
                entries[vStart].letter = "u"
                entries[vStart + 1].letter = "ô"
            } else {
                entries[vStart + roofed.roofAt].letter = mark
            }
        }
        regroup(from: vStart, as: newGroup)
        moveTone(tone, from: oldTonePos, to: vStart + tonePosition(newGroup, terminated: vEnd == cur))
        if removed {
            singleMode = false
            _ = append(&key)
        }
        return true
    }

    private mutating func addHook(_ hook: Hook, _ key: inout Key) -> Bool {
        guard let cur = entries.indices.last, entries[cur].v >= 0 else { return append(&key) }
        let vEnd = cur - entries[cur].v
        let group = entries[vEnd].sequence
        let info = Self.vowelGroups[group]
        if info.letters.count > 1, hook != .bowl, "uư".contains(info.letters[0]), "oôơ".contains(info.letters[1]) {
            return addHookToUO(&key)
        }
        let vStart = vEnd - info.letters.count + 1
        let oldTonePos = vStart + tonePosition(group, terminated: vEnd == cur)
        let tone = entries[oldTonePos].tone
        var newGroup = info.withHook
        let removed = newGroup < 0
        if removed {
            guard info.hookAt >= 0, let current = entries[vStart + info.hookAt].letter else { return append(&key) }
            if (hook == .bowl && current != "ă") || (hook == .uo && current == "ă") { return append(&key) }
            var letters = info.letters
            letters[info.hookAt] = current == "ă" ? "a" : current == "ư" ? "u" : "o"
            newGroup = Self.vowelIndex[String(letters)] ?? -1
            guard newGroup >= 0 else { return append(&key) }
            entries[vStart + info.hookAt].letter = letters[info.hookAt]
        } else {
            let hooked = Self.vowelGroups[newGroup]
            let mark = hooked.letters[hooked.hookAt]
            if (hook == .bowl && mark != "ă") || (hook == .uo && mark == "ă") { return append(&key) }
            guard Self.validCVC(onset(of: cur), newGroup, coda(of: cur)) else { return append(&key) }
            entries[vStart + hooked.hookAt].letter = mark
        }
        regroup(from: vStart, as: newGroup)
        moveTone(tone, from: oldTonePos, to: vStart + tonePosition(newGroup, terminated: vEnd == cur))
        if removed {
            singleMode = false
            _ = append(&key)
        }
        return true
    }

    /// w on u and o together: ươ, except "uơ" right after h or th (huơ, thuở). Again: back to uo.
    private mutating func addHookToUO(_ key: inout Key) -> Bool {
        let cur = entries.count - 1
        let vEnd = cur - entries[cur].v
        let group = entries[vEnd].sequence
        let letters = Self.vowelGroups[group].letters
        let vStart = vEnd - letters.count + 1
        let oldTonePos = vStart + tonePosition(group, terminated: vEnd == cur)
        let tone = entries[oldTonePos].tone
        var newGroup: Int
        var removed = false
        if letters[0] == "u" {
            if letters[1] == "o" || letters[1] == "ô" {
                if (group == Self.uo || group == Self.uô) && vEnd == cur && entries[cur].form == .cv &&
                    (entries[cur - 2].sequence == Self.h || entries[cur - 2].sequence == Self.th) {
                    newGroup = Self.uơ
                    entries[vStart + 1].letter = "ơ"
                } else {
                    newGroup = Self.vowelGroups[Self.vowelGroups[group].withHook].withHook
                    entries[vStart].letter = "ư"
                    entries[vStart + 1].letter = "ơ"
                }
            } else {
                newGroup = Self.vowelGroups[group].withHook
                entries[vStart].letter = "ư"
            }
        } else if letters[1] == "o" {
            newGroup = Self.vowelGroups[group].withHook
            entries[vStart + 1].letter = "ơ"
        } else {
            newGroup = Self.vowelIndex[String(["u", "o"] + letters.dropFirst(2))] ?? -1
            entries[vStart].letter = "u"
            entries[vStart + 1].letter = "o"
            removed = true
        }
        regroup(from: vStart, as: newGroup)
        if newGroup >= 0 {
            moveTone(tone, from: oldTonePos, to: vStart + tonePosition(newGroup, terminated: vEnd == cur))
        }
        if removed {
            singleMode = false
            _ = append(&key)
        }
        return true
    }

    /// Telex w: a hook on the vowels if one fits, otherwise the letter ư.
    private mutating func addTelexW(_ key: inout Key) -> Bool {
        if wIsLetter {
            key.event = .mapped
            key.kind = .letter
            key.letter = "ư"
            if addMapped(&key) { return true }
            if !entries.isEmpty { entries.removeLast() }
            wIsLetter = false
            return addHook(.all, &key)
        }
        wIsLetter = false
        if addHook(.all, &key) { return true }
        if !entries.isEmpty { entries.removeLast() }
        key.event = .mapped
        key.kind = .letter
        key.letter = "ư"
        wIsLetter = true
        return addMapped(&key)
    }

    /// A key that types a letter (Telex [ → ơ, ] → ư, lone w → ư). Typed twice, it gives the key back.
    private mutating func addMapped(_ key: inout Key) -> Bool {
        _ = append(&key)
        if let last = entries.last, last.form != .nonVietnamese { return true }
        guard !entries.isEmpty else { return false }
        entries.removeLast()
        var undo = false
        if let cur = entries.indices.last, entries[cur].form != .nonVietnamese,
           entries[cur].letter == key.letter, entries[cur].caps == key.caps {
            let entry = entries[cur]
            if entry.form != .c, entry.v >= 0 {
                let vEnd = cur - entry.v
                let group = entries[vEnd].sequence
                let vStart = vEnd - Self.vowelGroups[group].letters.count + 1
                let oldTonePos = vStart + tonePosition(group, terminated: vEnd == cur)
                let tone = entries[oldTonePos].tone
                entries.removeLast()
                if tone != 0, let last = entries.indices.last, entries[last].form == .v || entries[last].form == .cv {
                    let newTonePos = vStart + tonePosition(entries[last].sequence, terminated: true)
                    if newTonePos != oldTonePos {
                        entries[newTonePos].tone = tone
                        if oldTonePos < entries.count { entries[oldTonePos].tone = 0 }
                    }
                }
            } else {
                entries.removeLast()
            }
            undo = true
        }
        key.asTyped()
        let shown = append(&key)
        if undo {
            singleMode = false
            return true
        }
        return shown
    }

    private mutating func addStroke(_ key: inout Key) -> Bool {
        guard let cur = entries.indices.last else { return append(&key) }
        let entry = entries[cur]
        if entry.form == .nonVietnamese, entry.letter == "d",
           cur == 0 || entries[cur - 1].letter.map({ !Self.isVowel($0) }) ?? true {
            // dd stays đ inside abbreviations and other non-Vietnamese words, unless a vowel comes right before.
            singleMode = true
            entries[cur].letter = "đ"
            entries[cur].sequence = Self.đ
            entries[cur].form = .c
            entries[cur].c1 = 0
            entries[cur].c2 = -1
            entries[cur].v = -1
            return true
        }
        guard entry.c1 >= 0 else { return append(&key) }
        let pos = cur - entry.c1
        if entries[pos].sequence == Self.d {
            entries[pos].sequence = Self.đ
            entries[pos].letter = "đ"
            singleMode = true
            return true
        }
        if entries[pos].sequence == Self.đ {
            entries[pos].sequence = Self.d
            entries[pos].letter = "d"
            singleMode = false
            _ = append(&key)
            return true
        }
        return append(&key)
    }

    // MARK: Word end

    @discardableResult
    private mutating func restoreIfNotVietnamese() -> Bool {
        guard options.spellCheck, options.autoRestore, !entries.isEmpty, isNotVietnamese, hasMarks else { return false }
        // As in EVKey, only the keys after the last bracket key ([ → ơ) come back.
        let start = strokes.lastIndex { Self.kind(of: $0.key) == .wordBreak }.map { $0 + 1 } ?? 0
        guard strokes[start...].contains(where: \.converted) else { return false }
        entries.removeAll(keepingCapacity: true)
        for index in start..<strokes.count {
            var key = Key(strokes[index].key)
            _ = append(&key)
            strokes[index].converted = false
        }
        return true
    }

    private var isNotVietnamese: Bool {
        guard let cur = entries.indices.last else { return false }
        let entry = entries[cur]
        switch entry.form {
        case .nonVietnamese:
            return true
        case .c:
            return false
        case .v, .cv:
            return !Self.vowelGroups[entry.sequence].complete
        case .vc, .cvc:
            let vEnd = cur - entry.v
            let group = entries[vEnd].sequence
            guard Self.vowelGroups[group].complete, Self.validCVC(onset(of: cur), group, entry.sequence) else { return true }
            let tonePos = vEnd - Self.vowelGroups[group].letters.count + 1 + tonePosition(group, terminated: false)
            return Self.stopFinals.contains(entry.sequence) && (2...4).contains(entries[tonePos].tone)
        }
    }

    private var hasMarks: Bool {
        entries.contains { entry in
            guard let letter = entry.letter else { return false }
            return (entry.tone != 0 && Self.isVowel(letter)) || "ăâêôơưđ".contains(letter)
        }
    }

    // MARK: Helpers

    private func onset(of index: Int) -> Int {
        entries[index].c1 >= 0 ? entries[index - entries[index].c1].sequence : -1
    }

    private func coda(of index: Int) -> Int {
        entries[index].c2 >= 0 ? entries[index - entries[index].c2].sequence : -1
    }

    private mutating func regroup(from start: Int, as group: Int) {
        guard group >= 0 else { return }
        for (offset, prefix) in Self.vowelGroups[group].prefixes.enumerated() {
            entries[start + offset].sequence = prefix
        }
    }

    private mutating func moveTone(_ tone: Int, from old: Int, to new: Int) {
        guard tone != 0, old != new else { return }
        entries[new].tone = tone
        entries[old].tone = 0
    }

    /// Which vowel of the group takes the tone. terminated: nothing follows the vowels.
    private func tonePosition(_ group: Int, terminated: Bool) -> Int {
        let info = Self.vowelGroups[group]
        if info.letters.count == 1 { return 0 }
        if info.roofAt >= 0 { return info.roofAt }
        if info.hookAt >= 0 {
            return group == Self.ươ || group == Self.ươi || group == Self.ươu ? 1 : info.hookAt
        }
        if info.letters.count == 3 { return 1 }
        if options.modernTone && (group == Self.oa || group == Self.oe || group == Self.uy) { return 1 }
        return terminated ? 0 : 1
    }

    private static func isVowel(_ letter: Character) -> Bool { "aăâeêioôơuưy".contains(letter) }

    private static let toneMarks = ["", "\u{0301}", "\u{0300}", "\u{0309}", "\u{0303}", "\u{0323}"]

    private static func render(_ entry: Entry) -> String {
        guard let letter = entry.letter else { return String(entry.key) }
        let base = entry.caps ? letter.uppercased() : String(letter)
        guard entry.tone > 0 else { return base }
        return (base + toneMarks[entry.tone]).precomposedStringWithCanonicalMapping
    }

    // MARK: Spelling tables

    private static func validCV(_ onset: Int, _ group: Int) -> Bool {
        guard onset >= 0, group >= 0 else { return true }
        let first = vowelGroups[group].letters[0]
        if (onset == gi && first == "i") || (onset == qu && first == "u") { return false }
        if onset == k { return afterK.contains(group) }
        return true
    }

    private static func validVC(_ group: Int, _ coda: Int) -> Bool {
        guard group >= 0, coda >= 0 else { return true }
        return vowelGroups[group].takesFinal && clusters[coda].final && finals.contains(group * 64 + coda)
    }

    private static func validCVC(_ onset: Int, _ group: Int, _ coda: Int) -> Bool {
        guard group >= 0 else { return onset < 0 || coda >= 0 }
        if onset < 0 { return validVC(group, coda) }
        if coda < 0 { return validCV(onset, group) }
        let cv = validCV(onset, group), vc = validVC(group, coda)
        if cv && vc { return true }
        if !vc {
            if onset == qu && group == groupY && (coda == n || coda == nh) { return true }   // quyn, quynh
            if onset == gi && (group == groupE || group == groupÊ) && (coda == n || coda == ng) { return true }   // giếng
        }
        return false
    }

    private struct VowelGroup {
        let letters: [Character]
        /// A whole vowel by itself; "ie" is not ("iê" is).
        let complete: Bool
        let takesFinal: Bool
        /// Where â, ê or ô is, and the group with that roof added; -1: none.
        let roofAt: Int
        let withRoof: Int
        /// Where ă, ơ or ư is, and the group with that hook added; -1: none.
        let hookAt: Int
        let withHook: Int
        /// The groups formed by the first one, two and three letters.
        let prefixes: [Int]
    }

    private struct Cluster {
        let letters: [Character]
        /// Can end a syllable.
        let final: Bool
    }

    private static let vowelData: [(String, Bool, Bool, Int, String?, Int, String?)] = [
        ("a", true, true, -1, "â", -1, "ă"),
        ("â", true, true, 0, nil, -1, "ă"),
        ("ă", true, true, -1, "â", 0, nil),
        ("e", true, true, -1, "ê", -1, nil),
        ("ê", true, true, 0, nil, -1, nil),
        ("i", true, true, -1, nil, -1, nil),
        ("o", true, true, -1, "ô", -1, "ơ"),
        ("ô", true, true, 0, nil, -1, "ơ"),
        ("ơ", true, true, -1, "ô", 0, nil),
        ("u", true, true, -1, nil, -1, "ư"),
        ("ư", true, true, -1, nil, 0, nil),
        ("y", true, true, -1, nil, -1, nil),
        ("ai", true, false, -1, nil, -1, nil),
        ("ao", true, false, -1, nil, -1, nil),
        ("au", true, false, -1, "âu", -1, nil),
        ("ay", true, false, -1, "ây", -1, nil),
        ("âu", true, false, 0, nil, -1, nil),
        ("ây", true, false, 0, nil, -1, nil),
        ("eo", true, false, -1, nil, -1, nil),
        ("eu", false, false, -1, "êu", -1, nil),
        ("êu", true, false, 0, nil, -1, nil),
        ("ia", true, false, -1, nil, -1, nil),
        ("ie", false, true, -1, "iê", -1, nil),
        ("iê", true, true, 1, nil, -1, nil),
        ("iu", true, false, -1, nil, -1, nil),
        ("oa", true, true, -1, nil, -1, "oă"),
        ("oă", true, true, -1, nil, 1, nil),
        ("oe", true, true, -1, nil, -1, nil),
        ("oi", true, false, -1, "ôi", -1, "ơi"),
        ("ôi", true, false, 0, nil, -1, "ơi"),
        ("ơi", true, false, -1, "ôi", 0, nil),
        ("ua", true, true, -1, "uâ", -1, "ưa"),
        ("uâ", true, true, 1, nil, -1, nil),
        ("ue", false, true, -1, "uê", -1, nil),
        ("uê", true, true, 1, nil, -1, nil),
        ("ui", true, false, -1, nil, -1, "ưi"),
        ("uo", false, true, -1, "uô", -1, "ưo"),
        ("uô", true, true, 1, nil, -1, "uơ"),
        ("uơ", true, true, -1, "uô", 1, "ươ"),
        ("uu", false, false, -1, nil, -1, "ưu"),
        ("uy", true, true, -1, nil, -1, nil),
        ("ưa", true, false, -1, nil, 0, nil),
        ("ưi", true, false, -1, nil, 0, nil),
        ("ưo", false, true, -1, nil, 0, "ươ"),
        ("ươ", true, true, -1, nil, 0, nil),
        ("ưu", true, false, -1, nil, 0, nil),
        ("ye", false, true, -1, "yê", -1, nil),
        ("yê", true, true, 1, nil, -1, nil),
        ("ieu", false, false, -1, "iêu", -1, nil),
        ("iêu", true, false, 1, nil, -1, nil),
        ("oai", true, false, -1, nil, -1, nil),
        ("oay", true, false, -1, nil, -1, nil),
        ("oeo", true, false, -1, nil, -1, nil),
        ("uay", false, false, -1, "uây", -1, nil),
        ("uây", true, false, 1, nil, -1, nil),
        ("uoi", false, false, -1, "uôi", -1, "ưoi"),
        ("uou", false, false, -1, nil, -1, "ưou"),
        ("uôi", true, false, 1, nil, -1, "uơi"),
        ("uơi", false, false, -1, "uôi", 1, "ươi"),
        ("uơu", false, false, -1, nil, 1, "ươu"),
        ("uya", true, false, -1, nil, -1, nil),
        ("uye", false, true, -1, "uyê", -1, nil),
        ("uyê", true, true, 2, nil, -1, nil),
        ("uyu", true, false, -1, nil, -1, nil),
        ("ưoi", false, false, -1, nil, 0, "ươi"),
        ("ưou", false, false, -1, nil, 0, "ươu"),
        ("ươi", true, false, -1, nil, 0, nil),
        ("ươu", true, false, -1, nil, 0, nil),
        ("yeu", false, false, -1, "yêu", -1, nil),
        ("yêu", true, false, 1, nil, -1, nil),
    ]

    private static let vowelIndex = Dictionary(uniqueKeysWithValues: vowelData.enumerated().map { ($0.element.0, $0.offset) })

    private static let vowelGroups: [VowelGroup] = vowelData.map { row in
        let letters = Array(row.0)
        return VowelGroup(letters: letters, complete: row.1, takesFinal: row.2,
                          roofAt: row.3, withRoof: row.4.flatMap { vowelIndex[$0] } ?? -1,
                          hookAt: row.5, withHook: row.6.flatMap { vowelIndex[$0] } ?? -1,
                          prefixes: (1...letters.count).map { vowelIndex[String(letters.prefix($0))] ?? -1 })
    }

    /// EVKey adds "kr" (Krông) to UniKey's clusters.
    private static let clusters: [Cluster] = [
        ("b", false), ("c", true), ("ch", true), ("d", false), ("đ", false), ("dz", false), ("g", false),
        ("gh", false), ("gi", false), ("gin", false), ("h", false), ("k", false), ("kh", false), ("kr", false),
        ("l", false), ("m", true), ("n", true), ("ng", true), ("ngh", false), ("nh", true), ("p", true),
        ("ph", false), ("q", false), ("qu", false), ("r", false), ("s", false), ("t", true), ("th", false),
        ("tr", false), ("v", false), ("x", false)
    ].map { Cluster(letters: Array($0.0), final: $0.1) }

    private static let clusterIndex = Dictionary(uniqueKeysWithValues: clusters.enumerated().map { (String($0.element.letters), $0.offset) })

    /// The final consonants each vowel group can take.
    private static let finals: Set<Int> = Set([
        "a": ["c", "ch", "m", "n", "ng", "nh", "p", "t"],
        "â": ["c", "m", "n", "ng", "p", "t"],
        "ă": ["c", "m", "n", "ng", "p", "t"],
        "e": ["c", "ch", "m", "n", "ng", "nh", "p", "t"],
        "ê": ["c", "ch", "m", "n", "nh", "p", "t"],
        "i": ["c", "ch", "m", "n", "nh", "p", "t"],
        "o": ["c", "m", "n", "ng", "p", "t"],
        "ô": ["c", "m", "n", "ng", "p", "t"],
        "ơ": ["m", "n", "p", "t"],
        "u": ["c", "m", "n", "ng", "p", "t"],
        "ư": ["c", "m", "n", "ng", "t"],
        "y": ["t"],
        "ie": ["c", "m", "n", "ng", "p", "t"],
        "iê": ["c", "m", "n", "ng", "p", "t"],
        "oa": ["c", "ch", "m", "n", "ng", "nh", "p", "t"],
        "oă": ["c", "m", "n", "ng", "t"],
        "oe": ["n", "t"],
        "ua": ["n", "ng", "t"],
        "uâ": ["n", "ng", "t"],
        "ue": ["c", "ch", "n", "nh"],
        "uê": ["c", "ch", "n", "nh"],
        "uo": ["c", "m", "n", "ng", "p", "t"],
        "uô": ["c", "m", "n", "ng", "t"],
        "ưo": ["c", "m", "n", "ng", "p", "t"],
        "ươ": ["c", "m", "n", "ng", "p", "t"],
        "uy": ["c", "ch", "n", "nh", "p", "t"],
        "ye": ["m", "n", "ng", "p", "t"],
        "yê": ["m", "n", "ng", "t"],
        "uye": ["n", "t"],
        "uyê": ["n", "t"],
    ].flatMap { group, codas in codas.map { vowelIndex[group]! * 64 + clusterIndex[$0]! } })

    private static func vowel(_ letters: String) -> Int { vowelIndex[letters]! }
    private static func cluster(_ letters: String) -> Int { clusterIndex[letters]! }

    private static let uo = vowel("uo"), uô = vowel("uô"), uơ = vowel("uơ"), ưo = vowel("ưo"), ươ = vowel("ươ")
    private static let ư = vowel("ư"), ưoi = vowel("ưoi"), ươi = vowel("ươi"), ươu = vowel("ươu")
    private static let oa = vowel("oa"), oe = vowel("oe"), uy = vowel("uy")
    private static let groupE = vowel("e"), groupÊ = vowel("ê"), groupY = vowel("y")
    private static let gi = cluster("gi"), gin = cluster("gin"), q = cluster("q"), qu = cluster("qu"), g = cluster("g")
    private static let k = cluster("k"), d = cluster("d"), đ = cluster("đ"), h = cluster("h"), th = cluster("th")
    private static let n = cluster("n"), nh = cluster("nh"), ng = cluster("ng")
    private static let stopFinals: Set<Int> = [cluster("c"), cluster("ch"), cluster("p"), cluster("t")]
    /// EVKey lets k start far more vowels than UniKey does (ka, kơ, kư).
    private static let afterK = Set(["a", "â", "ă", "o", "ô", "ơ", "e", "ê", "eo", "eu", "i", "ia", "ie", "iê",
                                     "ieu", "iêu", "êu", "y", "u", "ư"].map(vowel))
}

/// Remembers the words before spaces and punctuation, so Backspace can go back into them for more accents,
/// as in EVKey.
struct WordHistory {
    private var words: [(word: TelexComposer, separators: Int)] = []
    private static let depth = 16

    /// A space or punctuation was typed after the composer's word.
    mutating func space(after composer: TelexComposer) {
        if !composer.isEmpty {
            words.append((composer, 1))
            if words.count > Self.depth { words.removeFirst() }
        } else if !words.isEmpty {
            words[words.count - 1].separators += 1
        }
    }

    /// Returns true when Backspace removed a space or punctuation that followed a remembered word.
    mutating func backspace(into composer: inout TelexComposer) -> Bool {
        guard composer.isEmpty, let last = words.indices.last else { return false }
        words[last].separators -= 1
        if words[last].separators <= 0 {
            var restored = words.removeLast().word
            restored.options = composer.options
            composer = restored
        }
        return true
    }

    mutating func clear() {
        words.removeAll()
    }
}
