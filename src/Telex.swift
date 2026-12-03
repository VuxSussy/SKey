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

struct TelexComposer {
    private enum Tone: Character {
        case acute = "s", grave = "f", hook = "r", tilde = "x", dot = "j"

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

    private struct Letter {
        let original: Character
        let base: Character
        var shape: Shape = .plain
        var tone: Tone?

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
    private var literalUntilBoundary = false

    var text: String { word.map(\.rendered).joined() }

    mutating func reset() {
        word.removeAll(keepingCapacity: true)
        literalUntilBoundary = false
    }

    mutating func backspace() {
        if !word.isEmpty { word.removeLast() }
    }

    mutating func push(_ key: Character) -> KeystrokeEdit {
        guard key.isASCII, key.isLetter else { reset(); return .pass }
        guard !literalUntilBoundary else { return .pass }
        guard word.count < 24 else {
            reset()
            literalUntilBoundary = true
            return .pass
        }

        let before = text
        let letter = Letter(key)
        if let tone = Tone(rawValue: letter.base), changeTone(tone, repeatedKey: letter) {
            return KeystrokeEdit.compare(before, text, typed: key)
        }
        if changeShape(with: letter) { return KeystrokeEdit.compare(before, text, typed: key) }
        if letter.base == "z", word.contains(where: { $0.shape != .plain || $0.tone != nil }) {
            for index in word.indices {
                word[index].shape = .plain
                word[index].tone = nil
            }
            return KeystrokeEdit.compare(before, text, typed: key)
        }

        word.append(letter)
        promoteHornedPair()
        relocateTone()
        return KeystrokeEdit.compare(before, text, typed: key)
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

    private var toneTarget: Int? {
        let vowels = vowelRun
        guard let first = vowels.first, let last = vowels.last else { return nil }
        let onset = String(word.prefix(first).map(\.base))
        let ending = String(word.dropFirst(last + 1).map(\.base))
        guard Self.onsets.contains(onset), Self.endings.contains(ending) else { return nil }
        if let shaped = vowels.reversed().first(where: { word[$0].shape != .plain }) { return shaped }
        if vowels.count >= 3 { return vowels[1] }
        if !ending.isEmpty { return last }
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

    private mutating func changeShape(with key: Letter) -> Bool {
        guard let last = word.indices.last else { return false }
        if key.base == "d", word[last].base == "d", (last == 0 || word[last].shape == .crossed) {
            flipShape(.crossed, at: [last], repeatedKey: key)
            return true
        }
        if "aeo".contains(key.base), word[last].base == key.base {
            flipShape(.circumflex, at: [last], repeatedKey: key)
            return true
        }
        guard key.base == "w" else { return false }
        let vowels = vowelRun
        guard let lastVowel = vowels.last else { return false }
        let ending = String(word.dropFirst(lastVowel + 1).map(\.base))
        guard Self.endings.contains(ending) else { return false }
        let bases = vowels.map { word[$0].base }
        var targets: [Int] = []
        for (n, index) in vowels.enumerated().dropLast() where bases[n] == "u" && bases[n + 1] == "o" {
            // "ương", "ười", "rượu": both letters take the horn. A bare final "uơ" (thuở, huơ) keeps a plain u.
            let o = vowels[n + 1]
            targets = o < word.count - 1 || word[index].shape == .horn ? [index, o] : [o]
            break
        }
        if targets.isEmpty {
            if bases.starts(with: ["u", "a"]) || bases.starts(with: ["u", "u"]) {
                targets = [vowels[0]]   // mưa, cứu
            } else if let index = vowels.last(where: { "aou".contains(word[$0].base) }) {
                targets = [index]       // hơi, xoăn, gửi
            }
        }
        guard let first = targets.first else { return false }
        flipShape(word[first].base == "a" ? .breve : .horn, at: targets, repeatedKey: key)
        return true
    }

    private mutating func flipShape(_ shape: Shape, at indices: [Int], repeatedKey: Letter) {
        let escaped = indices.allSatisfy { word[$0].shape == shape }
        for index in indices { word[index].shape = escaped ? .plain : shape }
        if escaped { word.append(repeatedKey) }
        relocateTone()
    }
}
