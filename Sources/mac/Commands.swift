import AppKit
import Foundation

enum Apps {
    static func regular() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
    }

    static func list() {
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        for app in regular().sorted(by: { ($0.localizedName ?? "") < ($1.localizedName ?? "") }) {
            let mark = app.processIdentifier == frontPID ? "*" : " "
            print("\(mark) \(app.localizedName ?? "?")")
        }
    }

    static func front() {
        print(NSWorkspace.shared.frontmostApplication?.localizedName ?? "")
    }

    static func find(_ name: String) -> NSRunningApplication? {
        let n = name.lowercased()
        let apps = regular()
        return apps.first { $0.localizedName?.lowercased() == n }
            ?? apps.first { $0.localizedName?.lowercased().hasPrefix(n) == true }
            ?? apps.first { $0.localizedName?.lowercased().contains(n) == true }
    }

    static func open(_ name: String) throws {
        guard !name.isEmpty else { throw CLIError("usage: mac open <app>") }
        if let app = find(name) {
            app.activate()
            print("→ \(app.localizedName ?? name)")
            return
        }
        try shell("/usr/bin/open", ["-a", name])
        print("→ \(name)")
    }

    static func quit(_ name: String) throws {
        guard !name.isEmpty else { throw CLIError("usage: mac quit <app>") }
        guard let app = find(name) else { throw CLIError("no running app matches '\(name)'") }
        app.terminate()
        print("quit \(app.localizedName ?? name)")
    }
}

enum Clip {
    static func run(_ args: [String]) throws {
        let pb = NSPasteboard.general
        var text: String?
        if !args.isEmpty {
            text = args.joined(separator: " ")
        } else if !stdinIsTTY() {
            // Only treat stdin as input when something was actually piped in;
            // an empty non-TTY stdin (scripts, cron) must not wipe the clipboard.
            let data = FileHandle.standardInput.readDataToEndOfFile()
            if !data.isEmpty { text = String(data: data, encoding: .utf8) }
        }
        if let text {
            pb.clearContents()
            pb.setString(text, forType: .string)
            print("copied \(text.count) chars")
        } else {
            print(pb.string(forType: .string) ?? "")
        }
    }
}

enum Volume {
    static func current() throws -> (Int, Bool) {
        let v = try osa("output volume of (get volume settings)")
        let m = try osa("output muted of (get volume settings)")
        return (Int(v) ?? 0, m == "true")
    }

    static func run(_ args: [String]) throws {
        if let a = args.first {
            switch a {
            case "mute": try osa("set volume with output muted")
            case "unmute": try osa("set volume without output muted")
            case "up", "down":
                let step = args.count > 1 ? (Int(args[1]) ?? 10) : 10
                let (v, _) = try current()
                let nv = max(0, min(100, v + (a == "up" ? step : -step)))
                try osa("set volume output volume \(nv)")
            default:
                guard let n = Int(a), (0...100).contains(n) else {
                    throw CLIError("usage: mac vol <0-100|up|down|mute|unmute>")
                }
                try osa("set volume output volume \(n) without output muted")
            }
        }
        let (v, muted) = try current()
        print("volume \(v)\(muted ? " (muted)" : "")")
    }
}

enum Shortcuts {
    static func run(_ args: [String]) throws {
        if args.isEmpty || args == ["list"] {
            print(try shell("/usr/bin/shortcuts", ["list"]))
            return
        }
        let name = args[0]
        let input = args.dropFirst().joined(separator: " ")
        var cmd = ["run", name]
        if !input.isEmpty {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("mac-sc-\(getpid()).txt")
            try input.write(to: tmp, atomically: true, encoding: .utf8)
            defer { try? FileManager.default.removeItem(at: tmp) }
            cmd += ["-i", tmp.path]
            let out = try shell("/usr/bin/shortcuts", cmd)
            if !out.isEmpty { print(out) }
            return
        }
        let out = try shell("/usr/bin/shortcuts", cmd)
        if !out.isEmpty { print(out) }
    }
}

enum Media {
    static let players = ["Spotify", "Music"]

    static func runningPlayers() -> [String] {
        let names = Set(Apps.regular().compactMap { $0.localizedName })
        return players.filter { names.contains($0) }
    }

    static func now() throws {
        let running = runningPlayers()
        if running.isEmpty { print("nothing playing (Music and Spotify are not running)"); return }
        var printed = false
        for p in running {
            let script = """
            tell application "\(p)"
              if player state is stopped then return ""
              set t to current track
              return (player state as text) & "|" & (name of t) & "|" & (artist of t) & "|" & (album of t)
            end tell
            """
            let out = (try? osa(script)) ?? ""
            let parts = out.components(separatedBy: "|")
            guard parts.count >= 4 else { continue }
            let icon = parts[0] == "playing" ? "▶" : "⏸"
            print("\(icon) \(parts[1]) — \(parts[2])  [\(parts[3])]  (\(p))")
            printed = true
        }
        if !printed { print("nothing playing") }
    }

    static func control(_ cmd: String) throws {
        let verb: String
        switch cmd {
        case "play": verb = "play"
        case "pause": verb = "pause"
        case "toggle": verb = "playpause"
        case "next": verb = "next track"
        default: verb = "previous track"
        }
        let running = runningPlayers()
        guard !running.isEmpty else { throw CLIError("Music and Spotify are not running") }
        // Prefer the player that is currently playing; otherwise the first one running.
        var target = running[0]
        for p in running where (try? osa("tell application \"\(p)\" to player state as text")) == "playing" {
            target = p
            break
        }
        try osa("tell application \"\(target)\" to \(verb)")
        try now()
    }
}

enum Power {
    static func lock() throws {
        // Ctrl+Cmd+Q is the system "Lock Screen" shortcut. Needs Accessibility for the terminal.
        do {
            try osa("tell application \"System Events\" to keystroke \"q\" using {control down, command down}")
        } catch {
            throw CLIError("lock needs Accessibility permission for your terminal (System Settings → Privacy & Security → Accessibility). \(error)")
        }
    }

    static func sleep() throws {
        try shell("/usr/bin/pmset", ["sleepnow"])
    }
}
