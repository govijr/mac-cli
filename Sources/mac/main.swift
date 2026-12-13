import Foundation

let usage = """
mac - control your Mac from a terminal

  apps                    list running apps (* = frontmost)
  front                   print the frontmost app
  open <app>              open or switch to an app
  quit <app>              quit an app
  clip                    print the clipboard
  clip <text> | ... | clip   set the clipboard
  vol                     print the output volume
  vol <0-100|up|down|mute|unmute>
  sc                      list Shortcuts
  sc <name> [input]       run a Shortcut
  now                     what's playing in Music or Spotify
  play | pause | next | prev
  lock                    lock the screen
  sleep                   put the Mac to sleep
  type <text>             type text on the Mac
  key <combo>...          press keys, e.g. `mac key cmd+tab`, `mac key cmd+shift+4`
  phone [--port N]        touch launcher and window control via a private localhost link
  view [--fps N]          live view: tap to click, drag, swipe to scroll,
                          +/- zoom, arrows pan, i to type (Ctrl-] back), : for commands
                          (:type hi  :key cmd+tab  :open Safari  :zoom c3  :fps 4)
  shot [cells...] [opts]  screenshot in the terminal
       cells   zoom into a grid cell, e.g. `mac shot c3`, `mac shot c3 b2`
       --grid  draw the lettered grid (on by default when zooming is possible)
       --no-grid
       --mode blocks|iterm|kitty   how to draw (auto-detected)
       --width N               columns to use (blocks mode)
       --save <file.png>       also save the (zoomed) image

"""

var args = Array(CommandLine.arguments.dropFirst())
guard let cmd = args.first else { print(usage, terminator: ""); exit(0) }
args.removeFirst()

func requireAccessibility() throws {
    guard Synth.trusted else {
        Synth.askForAccessibility()
        throw CLIError("needs Accessibility permission for your terminal (System Settings → Privacy & Security → Accessibility)")
    }
}

do {
    switch cmd {
    case "apps": Apps.list()
    case "front": Apps.front()
    case "open": try Apps.open(args.joined(separator: " "))
    case "quit": try Apps.quit(args.joined(separator: " "))
    case "clip": try Clip.run(args)
    case "vol", "volume": try Volume.run(args)
    case "sc", "shortcut", "shortcuts": try Shortcuts.run(args)
    case "now": try Media.now()
    case "play", "pause", "next", "prev", "previous", "toggle": try Media.control(cmd)
    case "lock": try Power.lock()
    case "sleep": try Power.sleep()
    case "shot": try Shot.run(args)
    case "phone": try MainActor.assumeIsolated { try Phone.run(args) }
    case "view": try View.run(args)
    case "type":
        guard !args.isEmpty else { throw CLIError("usage: mac type <text>") }
        try requireAccessibility()
        Synth.type(args.joined(separator: " "))
    case "key":
        guard !args.isEmpty else { throw CLIError("usage: mac key <combo>...") }
        try requireAccessibility()
        for combo in args { try Synth.combo(combo) }
    case "-h", "--help", "help": print(usage, terminator: "")
    default:
        throw CLIError("unknown command '\(cmd)'. Run `mac help`.")
    }
} catch let e as CLIError {
    FileHandle.standardError.write("mac: \(e.message)\n".data(using: .utf8)!)
    exit(1)
} catch {
    FileHandle.standardError.write("mac: \(error)\n".data(using: .utf8)!)
    exit(1)
}
