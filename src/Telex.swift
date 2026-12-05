// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// The result of processing one physical key. A rewrite changes only the differing suffix.
enum KeystrokeEdit: Equatable {
    case pass
    case rewrite(delete: Int, insert: String, previous: String)

    static func compare(_ before: String, _ after: String, typed: Character) -> Self {
        if after == before + String(typed) { return .pass }
        let common = zip(before, after).prefix(while: { $0.0 == $0.1 }).count
        return .rewrite(delete: before.count - common, insert: String(after.dropFirst(common)), previous: before)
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
    /// Only accent syllables that can be Vietnamese, so English words stay untouched.
    var spellCheck = true
    /// Telex: a lone "w" becomes "ư" (nhw → như). "ww" gives a plain "w".
    var standaloneW = true
}

struct TelexComposer {
    private enum Tone {
        case acute, grave, hook, tilde, dot

        var combiningMark: String {
            switch self {
            case .acute: return "\u{0301}"
            case .grave: return "\u{0300}"
            case .hook: return "\u{0309}"
            case .tilde: return "\u{0303}"
            case .dot: return "\u{0323}"
            }
        }
    }

    private enum Shape {
        case plain, circumflex, breve, horn, crossed

        var mark: String {
            switch self {
            case .plain, .crossed: return ""
            case .circumflex: return "\u{0302}"
            case .breve: return "\u{0306}"
            case .horn: return "\u{031B}"
            }
        }
    }

    private enum Action {
        case tone(Tone), circumflex(vni: Bool), hornOrBreve, horn, breve, stroke(vni: Bool), clear
    }

    private struct Letter {
        let original: Character
        let base: Character
        var shape: Shape = .plain
        var tone: Tone?
        /// The key that produced a lone Telex "ư", so "ww" can give it back.
        var typedW: Character?

        init(_ original: Character) {
            self.original = original
            self.base = Character(original.lowercased())
        }

        var isVowel: Bool { "aeiouy".contains(base) }

        var rendered: String {
            if shape == .crossed { return original == base ? "đ" : "Đ" }
            return (String(original) + shape.mark + (tone?.combiningMark ?? "")).precomposedStringWithCanonicalMapping
        }
    }

    private static let onsets: Set<String> = [
        "", "b", "c", "ch", "d", "g", "gh", "gi", "h", "k", "kh", "l", "m", "n", "ng",
        "ngh", "nh", "p", "ph", "q", "qu", "r", "s", "t", "th", "tr", "v", "x"
    ]
    private static let endings: Set<String> = ["", "c", "ch", "m", "n", "ng", "nh", "p", "t"]
    private var word: [Letter] = []
    /// The keys typed for this word, so an English word can be given back as typed. nil after Backspace.
    private var keys: [Character]? = []
    private var literalUntilBoundary = false
    var options = ComposerOptions()

    var text: String { word.map(\.rendered).joined() }
    var isEmpty: Bool { word.isEmpty }

    mutating func reset() {
        word.removeAll(keepingCapacity: true)
        keys = []
        literalUntilBoundary = false
    }

    mutating func backspace() {
        if !word.isEmpty { word.removeLast() }
        keys = word.isEmpty ? [] : nil
    }

    mutating func push(_ key: Character) -> KeystrokeEdit {
        let vniDigit = options.methods.contains(.vni) && key.isASCII && key.isNumber
        guard key.isASCII, key.isLetter || (vniDigit && !word.isEmpty) else { reset(); return .pass }
        guard !literalUntilBoundary else { return .pass }
        guard word.count < 24 else {
            reset()
            literalUntilBoundary = true
            return .pass
        }

        let before = text
        let letter = Letter(key)
        keys?.append(key)
        if let action = action(for: letter.base), apply(action, key: letter) {
            restoreIfNotVietnamese()
            return KeystrokeEdit.compare(before, text, typed: key)
        }
        word.append(letter)
        promoteHornedPair()
        relocateTone()
        restoreIfNotVietnamese()
        return KeystrokeEdit.compare(before, text, typed: key)
    }

    /// "terminal" passes through "tẻm"; once no Vietnamese syllable can follow, the typed keys come back.
    private mutating func restoreIfNotVietnamese() {
        guard options.spellCheck, let keys, !isPossibleSyllable,
              word.contains(where: { $0.shape != .plain || $0.tone != nil }) else { return }
        word = keys.map(Letter.init)
        literalUntilBoundary = true
    }

    private var isPossibleSyllable: Bool {
        let bases = word.map(\.base)
        let isVowel: (Character) -> Bool = { "aeiouy".contains($0) }
        guard let first = bases.firstIndex(where: isVowel) else {
            let onset = String(bases)
            return Self.onsets.contains { $0.hasPrefix(onset) }
        }
        var onset = String(bases[..<first])
        var vowelStart = first
        if onset == "q", bases[first] == "u" {
            onset = "qu"
            vowelStart += 1
        }
        guard Self.onsets.contains(onset) else { return false }
        let vowelEnd = bases[vowelStart...].firstIndex { !isVowel($0) } ?? bases.endIndex
        let vowels = bases[vowelStart..<vowelEnd], ending = String(bases[vowelEnd...])
        guard vowels.count <= 3, Self.endings.contains(ending) else { return false }
        // Glides such as ai, ao, au, ay, eo, ui, ưu close the syllable: no final consonant may follow.
        if !ending.isEmpty, vowels.count >= 2, let last = vowels.last {
            let previous = vowels[vowels.index(before: vowels.endIndex - 1)]
            switch last {
            case "i", "u": return false
            case "y": return previous == "u"
            case "o": return previous != "a" && previous != "e"
            default: break
            }
        }
        return true
    }

    private func action(for key: Character) -> Action? {
        if options.methods.contains(.telex), let action = telexAction(for: key) { return action }
        if options.methods.contains(.vni), let action = vniAction(for: key) { return action }
        return nil
    }

    private func telexAction(for key: Character) -> Action? {
            switch key {
            case "s": return .tone(.acute)
            case "f": return .tone(.grave)
            case "r": return .tone(.hook)
            case "x": return .tone(.tilde)
            case "j": return .tone(.dot)
            case "z": return .clear
            case "w": return .hornOrBreve
            case "a", "e", "o": return .circumflex(vni: false)
            case "d": return .stroke(vni: false)
            default: return nil
            }
    }

    private func vniAction(for key: Character) -> Action? {
            switch key {
            case "1": return .tone(.acute)
            case "2": return .tone(.grave)
            case "3": return .tone(.hook)
            case "4": return .tone(.tilde)
            case "5": return .tone(.dot)
            case "6": return .circumflex(vni: true)
            case "7": return .horn
            case "8": return .breve
            case "9": return .stroke(vni: true)
            case "0": return .clear
            default: return nil
            }
    }

    private mutating func apply(_ action: Action, key: Letter) -> Bool {
        switch action {
        case let .tone(tone): return changeTone(tone, repeatedKey: key)
        case .clear: return clearMarks()
        case let .stroke(vni): return addStroke(key, vni: vni)
        case let .circumflex(vni): return addCircumflex(key, vni: vni)
        case .hornOrBreve: return addHornOrBreve(key, breve: true, horn: true)
        case .horn: return addHornOrBreve(key, breve: false, horn: true)
        case .breve: return addHornOrBreve(key, breve: true, horn: false)
        }
    }

    private var vowelRun: [Int] {
        guard let first = word.firstIndex(where: \.isVowel) else { return [] }
        let run = Array(word.indices.dropFirst(first).prefix(while: { word[$0].isVowel }))
        guard run.count > 1, first > 0 else { return run }
        if (word[first - 1].base == "q" && word[first].base == "u") ||
            (word[first - 1].base == "g" && word[first].base == "i") {
            return Array(run.dropFirst())
        }
        return run
    }

    private func validEnding(after index: Int) -> Bool {
        !options.spellCheck || Self.endings.contains(String(word.dropFirst(index + 1).map(\.base)))
    }

    private var toneTarget: Int? {
        let vowels = vowelRun
        guard let first = vowels.first, let last = vowels.last else { return nil }
        let onset = String(word.prefix(first).map(\.base))
        let ending = String(word.dropFirst(last + 1).map(\.base))
        if options.spellCheck {
            guard Self.onsets.contains(onset), Self.endings.contains(ending) else { return nil }
        }
        if let shaped = vowels.reversed().first(where: { word[$0].shape != .plain }) { return shaped }
        if vowels.count >= 3 { return vowels[1] }
        if !ending.isEmpty { return last }
        if options.modernTone, vowels.count == 2,
           ["oa", "oe", "uy"].contains(String(vowels.map { word[$0].base })) {
            return last
        }
        return first
    }

    private mutating func changeTone(_ tone: Tone, repeatedKey: Letter) -> Bool {
        guard let target = toneTarget else { return false }
        let prior = word.compactMap(\.tone).first
        for index in word.indices { word[index].tone = nil }
        if prior == tone {
            word.append(repeatedKey)
        } else {
            word[target].tone = tone
        }
        return true
    }

    /// "uơ" followed by more letters is spelled "ươ" (thuở → thương, người).
    private mutating func promoteHornedPair() {
        guard word.count >= 3 else { return }
        for index in 0..<(word.count - 2)
        where word[index].base == "u" && word[index].shape == .plain &&
              word[index + 1].base == "o" && word[index + 1].shape == .horn &&
              !(index > 0 && word[index - 1].base == "q") {
            word[index].shape = .horn
        }
    }

    private mutating func relocateTone() {
        guard let prior = word.compactMap(\.tone).first, let target = toneTarget else { return }
        for index in word.indices { word[index].tone = index == target ? prior : nil }
    }

    private mutating func clearMarks() -> Bool {
        guard word.contains(where: { $0.shape != .plain || $0.tone != nil }) else { return false }
        for index in word.indices {
            if let typed = word[index].typedW {
                word[index] = Letter(typed)
            } else {
                word[index].shape = .plain
                word[index].tone = nil
            }
        }
        return true
    }

    private mutating func addStroke(_ key: Letter, vni: Bool) -> Bool {
        switch vni ? InputMethod.vni : .telex {
        case .telex:
            guard let last = word.indices.last, word[last].base == "d",
                  last == 0 || word[last].shape == .crossed else { return false }
            flipShape(.crossed, at: [last], repeatedKey: key)
        case .vni:
            guard let first = word.indices.first, word[first].base == "d" else { return false }
            flipShape(.crossed, at: [first], repeatedKey: key)
        }
        return true
    }

    private mutating func addCircumflex(_ key: Letter, vni: Bool) -> Bool {
        switch vni ? InputMethod.vni : .telex {
        case .telex:
            guard let last = word.indices.last, word[last].base == key.base else { return false }
            flipShape(.circumflex, at: [last], repeatedKey: key)
        case .vni:
            let vowels = vowelRun
            guard let lastVowel = vowels.last, validEnding(after: lastVowel),
                  let target = vowels.last(where: { "aeo".contains(word[$0].base) }) else { return false }
            flipShape(.circumflex, at: [target], repeatedKey: key)
        }
        return true
    }

    private mutating func addHornOrBreve(_ key: Letter, breve: Bool, horn: Bool) -> Bool {
        let vowels = vowelRun
        guard let lastVowel = vowels.last else { return addStandaloneU(key, telexW: breve && horn) }
        if breve && horn, lastVowel == word.count - 1, let typed = word[lastVowel].typedW {
            // "ww" gives back a plain "w".
            word[lastVowel] = Letter(typed)
            relocateTone()
            return true
        }
        guard validEnding(after: lastVowel) else { return false }
        let bases = vowels.map { word[$0].base }
        var targets: [Int] = []
        if horn {
            for (n, index) in vowels.enumerated().dropLast() where bases[n] == "u" && bases[n + 1] == "o" {
                // "ương", "ười", "rượu": both letters take the horn. A bare final "uơ" (thuở, huơ) keeps a plain u.
                let o = vowels[n + 1]
                targets = o < word.count - 1 || word[index].shape == .horn ? [index, o] : [o]
                break
            }
            if targets.isEmpty, bases.starts(with: ["u", "a"]) || bases.starts(with: ["u", "u"]) {
                targets = [vowels[0]]   // mưa, cứu
            }
        }
        if targets.isEmpty {
            let allowed = (breve ? "a" : "") + (horn ? "ou" : "")
            if let index = vowels.last(where: { allowed.contains(word[$0].base) }) {
                targets = [index]       // hơi, xoăn, gửi
            }
        }
        guard let first = targets.first else { return false }
        flipShape(word[first].base == "a" ? .breve : .horn, at: targets, repeatedKey: key)
        return true
    }

    /// Telex "w" with no vowel yet: "w" → "ư", "nhw" → "như".
    private mutating func addStandaloneU(_ key: Letter, telexW: Bool) -> Bool {
        guard telexW, options.methods.contains(.telex), options.standaloneW else { return false }
        if options.spellCheck {
            guard Self.onsets.contains(String(word.map(\.base))) else { return false }
        }
        var letter = Letter(key.original.isUppercase ? "U" : "u")
        letter.shape = .horn
        letter.typedW = key.original
        word.append(letter)
        relocateTone()
        return true
    }

    private mutating func flipShape(_ shape: Shape, at indices: [Int], repeatedKey: Letter) {
        let escaped = indices.allSatisfy { word[$0].shape == shape }
        for index in indices { word[index].shape = escaped ? .plain : shape }
        if escaped { word.append(repeatedKey) }
        relocateTone()
    }
}

/// Remembers the word before a space so Backspace can bring it back for more accents.
struct WordHistory {
    private var previous: TelexComposer?
    private var spaces = 0

    mutating func space(after composer: TelexComposer) {
        if !composer.isEmpty {
            previous = composer
            spaces = 1
        } else if previous != nil {
            spaces += 1
        }
    }

    /// Returns true when Backspace removed a space that followed the remembered word.
    mutating func backspace(into composer: inout TelexComposer) -> Bool {
        guard composer.isEmpty, let word = previous else { clear(); return false }
        spaces -= 1
        if spaces <= 0 {
            var restored = word
            restored.options = composer.options
            composer = restored
            clear()
        }
        return true
    }

    mutating func clear() {
        previous = nil
        spaces = 0
    }
}
