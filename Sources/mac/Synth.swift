import ApplicationServices
import CoreGraphics
import Foundation

/// Posts synthetic mouse and keyboard events to the Mac.
/// Needs Accessibility permission for the terminal (or whatever process runs `mac`).
enum Synth {
    static let source = CGEventSource(stateID: .hidSystemState)

    static var trusted: Bool { AXIsProcessTrusted() }

    static func askForAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    // MARK: mouse

    static func move(_ p: CGPoint) {
        CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }

    static func mouse(_ type: CGEventType, at p: CGPoint, button: CGMouseButton = .left, clicks: Int = 1) {
        guard let e = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: button) else { return }
        e.setIntegerValueField(.mouseEventClickState, value: Int64(clicks))
        e.post(tap: .cghidEventTap)
    }

    static func click(at p: CGPoint, right: Bool = false, clicks: Int = 1) {
        move(p)
        if right {
            mouse(.rightMouseDown, at: p, button: .right, clicks: clicks)
            mouse(.rightMouseUp, at: p, button: .right, clicks: clicks)
        } else {
            mouse(.leftMouseDown, at: p, clicks: clicks)
            mouse(.leftMouseUp, at: p, clicks: clicks)
        }
    }

    /// Positive lines scroll content up (towards the top), negative down.
    static func scroll(lines: Int32, at p: CGPoint) {
        move(p)
        CGEvent(scrollWheelEvent2Source: source, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0)?
            .post(tap: .cghidEventTap)
    }

    static var cursor: CGPoint { CGEvent(source: nil)?.location ?? .zero }

    // MARK: keyboard

    static func key(_ code: CGKeyCode, flags: CGEventFlags = []) {
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { continue }
            e.flags = flags
            e.post(tap: .cghidEventTap)
        }
    }

    /// Types arbitrary text (any language, emoji) independent of the keyboard layout.
    static func type(_ text: String) {
        for ch in text {
            if ch == "\n" || ch == "\r" { key(Keys.code["return"]!); continue }
            if ch == "\t" { key(Keys.code["tab"]!); continue }
            let units = Array(String(ch).utf16)
            for down in [true, false] {
                guard let e = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
                e.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                e.post(tap: .cghidEventTap)
            }
        }
    }

    /// Parses combos like `cmd+tab`, `cmd+shift+4`, `ctrl+alt+delete`, `f5`, `return`.
    static func combo(_ spec: String) throws {
        let parts = spec.lowercased().split(separator: "+").map(String.init)
        guard let keyName = parts.last, !keyName.isEmpty else { throw CLIError("empty key combo") }
        var flags: CGEventFlags = []
        for m in parts.dropLast() {
            switch m {
            case "cmd", "command", "⌘": flags.insert(.maskCommand)
            case "shift", "⇧": flags.insert(.maskShift)
            case "alt", "opt", "option", "⌥": flags.insert(.maskAlternate)
            case "ctrl", "control", "⌃": flags.insert(.maskControl)
            case "fn": flags.insert(.maskSecondaryFn)
            default: throw CLIError("unknown modifier '\(m)'")
            }
        }
        guard let code = Keys.code[keyName] else { throw CLIError("unknown key '\(keyName)'") }
        key(code, flags: flags)
    }
}

/// US-ANSI virtual key codes.
enum Keys {
    static let code: [String: CGKeyCode] = {
        var m: [String: CGKeyCode] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
            "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
            "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26,
            "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35,
            "return": 36, "enter": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42,
            ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50,
            "delete": 51, "backspace": 51, "escape": 53, "esc": 53,
            "home": 115, "pageup": 116, "pgup": 116, "forwarddelete": 117, "del": 117,
            "end": 119, "pagedown": 121, "pgdn": 121,
            "left": 123, "right": 124, "down": 125, "up": 126,
        ]
        let f: [CGKeyCode] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]
        for (i, c) in f.enumerated() { m["f\(i + 1)"] = c }
        return m
    }()
}
