import Foundation

/// One thing the terminal sent us.
enum TermEvent: Equatable {
    enum Key: Equatable {
        case char(Character)
        case up, down, left, right, home, end, pageUp, pageDown, forwardDelete
        case enter, tab, backspace, esc
        case ctrl(Character)   // Ctrl+letter, as its letter ("a"…"z"), plus "]" etc.
    }
    /// SGR mouse report: `button` is the raw code, x/y are 1-based cells.
    case mouse(button: Int, x: Int, y: Int, pressed: Bool)
    case key(Key)
}

/// Parses raw terminal bytes: SGR (1006) mouse reports, CSI/SS3 keys, UTF-8 text.
enum TermInput {
    static func parse(_ bytes: [UInt8]) -> [TermEvent] {
        var out: [TermEvent] = []
        var i = 0
        var text: [UInt8] = []

        func flushText() {
            guard !text.isEmpty else { return }
            for ch in String(decoding: text, as: UTF8.self) {
                out.append(.key(keyFor(ch)))
            }
            text.removeAll()
        }

        while i < bytes.count {
            let b = bytes[i]
            guard b == 0x1B else { text.append(b); i += 1; continue }
            flushText()

            // Lone ESC at the end of a read is the Escape key.
            guard i + 1 < bytes.count else { out.append(.key(.esc)); i += 1; break }
            let next = bytes[i + 1]

            if next == UInt8(ascii: "[") {
                // CSI: params 0x30–0x3F, intermediates 0x20–0x2F, final 0x40–0x7E.
                var j = i + 2
                while j < bytes.count, !(0x40...0x7E).contains(bytes[j]) { j += 1 }
                guard j < bytes.count else { i = bytes.count; break } // truncated; drop
                let params = String(decoding: bytes[(i + 2)..<j], as: UTF8.self)
                let final = Character(UnicodeScalar(bytes[j]))
                if params.hasPrefix("<"), final == "M" || final == "m" {
                    let nums = params.dropFirst().split(separator: ";").compactMap { Int($0) }
                    if nums.count == 3 {
                        out.append(.mouse(button: nums[0], x: nums[1], y: nums[2], pressed: final == "M"))
                    }
                } else if let k = csiKey(params, final) {
                    out.append(.key(k))
                }
                i = j + 1
            } else if next == UInt8(ascii: "_") || next == UInt8(ascii: "P") || next == UInt8(ascii: "]") {
                // APC / DCS / OSC: terminal replies (e.g. kitty graphics), not input. Skip to ST or BEL.
                var j = i + 2
                while j < bytes.count {
                    if bytes[j] == 0x07 { j += 1; break }
                    if bytes[j] == 0x1B, j + 1 < bytes.count, bytes[j + 1] == UInt8(ascii: "\\") { j += 2; break }
                    j += 1
                }
                i = j
            } else if next == UInt8(ascii: "O"), i + 2 < bytes.count {
                if let k = csiKey("", Character(UnicodeScalar(bytes[i + 2]))) { out.append(.key(k)) }
                i += 3
            } else {
                // Alt+key or a stray ESC: report Escape, then continue with the next byte.
                out.append(.key(.esc))
                i += 1
            }
        }
        flushText()
        return out
    }

    static func csiKey(_ params: String, _ final: Character) -> TermEvent.Key? {
        switch final {
        case "A": return .up
        case "B": return .down
        case "C": return .right
        case "D": return .left
        case "H": return .home
        case "F": return .end
        case "~":
            switch params.split(separator: ";").first ?? "" {
            case "1", "7": return .home
            case "4", "8": return .end
            case "3": return .forwardDelete
            case "5": return .pageUp
            case "6": return .pageDown
            default: return nil
            }
        default: return nil
        }
    }

    static func keyFor(_ ch: Character) -> TermEvent.Key {
        guard let a = ch.asciiValue else { return .char(ch) }
        switch a {
        case 0x0D, 0x0A: return .enter
        case 0x09: return .tab
        case 0x7F, 0x08: return .backspace
        case 0x01...0x1A: return .ctrl(Character(UnicodeScalar(a + 0x60)))
        case 0x1C...0x1F: return .ctrl(Character(UnicodeScalar(a + 0x40)))
        default: return .char(ch)
        }
    }
}
