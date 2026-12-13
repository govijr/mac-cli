import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

/// Grabs the main display (or part of it) with ScreenCaptureKit, scaled to the size we need.
final class Capturer {
    let filter: SCContentFilter
    let displayID: CGDirectDisplayID
    /// Display size in points, and its origin in global coordinates.
    let size: CGSize
    let origin: CGPoint
    /// Physical pixels per point (2 on Retina).
    let scale: Double
    /// Apps left out of the picture (the terminal running us, so it doesn't film itself).
    let hidden: [String]

    private final class Box<T> { var value: T?; var error: Error? }

    init(hideSelf: Bool, hideNames: [String]) throws {
        let sem = DispatchSemaphore(value: 0)
        let box = Box<SCShareableContent>()
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { content, error in
            box.value = content; box.error = error; sem.signal()
        }
        sem.wait()
        guard let content = box.value,
              let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first
        else {
            throw CLIError("can't capture the screen\(box.error.map { " (\($0.localizedDescription))" } ?? ""). Give your terminal Screen Recording permission (System Settings → Privacy & Security → Screen & System Audio Recording), then restart it.")
        }

        let ancestors = hideSelf ? Set(Capturer.ancestorPIDs()) : []
        let names = Set(hideNames.map { $0.lowercased() })
        let excluded = content.applications.filter {
            ancestors.contains($0.processID) || names.contains($0.applicationName.lowercased())
        }
        hidden = excluded.map(\.applicationName)
        filter = SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: [])

        displayID = display.displayID
        let bounds = CGDisplayBounds(display.displayID)
        size = bounds.size
        origin = bounds.origin
        if let mode = CGDisplayCopyDisplayMode(display.displayID), mode.width > 0 {
            scale = Double(mode.pixelWidth) / Double(mode.width)
        } else {
            scale = 1
        }
    }

    /// Our parent, grandparent, … up to launchd. The terminal app is usually one of them.
    static func ancestorPIDs() -> [pid_t] {
        var out: [pid_t] = []
        var pid = getppid()
        for _ in 0..<32 where pid > 1 {
            out.append(pid)
            var info = kinfo_proc()
            var size = MemoryLayout<kinfo_proc>.stride
            var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
            guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { break }
            pid = info.kp_eproc.e_ppid
        }
        return out
    }

    /// `rect` is in display points (top-left origin); the result is `width`×`height` pixels.
    func capture(_ rect: CGRect, width: Int, height: Int) -> CGImage? {
        let cfg = SCStreamConfiguration()
        cfg.sourceRect = rect
        cfg.width = max(2, width)
        cfg.height = max(2, height)
        cfg.showsCursor = false
        let sem = DispatchSemaphore(value: 0)
        let box = Box<CGImage>()
        SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg) { img, err in
            box.value = img; box.error = err; sem.signal()
        }
        sem.wait()
        return box.value
    }
}

// MARK: - terminal

private var savedTermios = termios()
private var termActive = false
private var termUsedGraphics = false

private func termWrite(_ s: String) {
    var s = s
    s.withUTF8 { buf in
        var off = 0
        while off < buf.count {
            let n = write(STDOUT_FILENO, buf.baseAddress! + off, buf.count - off)
            if n <= 0 { if errno == EINTR || errno == EAGAIN { continue }; return }
            off += n
        }
    }
}

private func termEnter() {
    tcgetattr(STDIN_FILENO, &savedTermios)
    var raw = savedTermios
    raw.c_iflag &= ~tcflag_t(ICRNL | IXON | BRKINT | INPCK | ISTRIP)
    raw.c_lflag &= ~tcflag_t(ECHO | ICANON | ISIG | IEXTEN)
    tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw)
    termActive = true
    // Alt screen, hide cursor, mouse press/release + drag motion, SGR coordinates.
    termWrite("\u{1B}[?1049h\u{1B}[?25l\u{1B}[?1000h\u{1B}[?1002h\u{1B}[?1006h\u{1B}[2J")
}

private func termLeave() {
    guard termActive else { return }
    termActive = false
    if termUsedGraphics { termWrite("\u{1B}_Ga=d,d=A,q=2\u{1B}\\") }
    termWrite("\u{1B}[0m\u{1B}[?1016l\u{1B}[?1006l\u{1B}[?1002l\u{1B}[?1000l\u{1B}[?25h\u{1B}[?1049l")
    tcsetattr(STDIN_FILENO, TCSAFLUSH, &savedTermios)
}

/// Asks the terminal what it can do. Ends with a DA1 query, which every terminal answers,
/// so we know when to stop waiting.
private func termProbe() -> (graphics: Bool, pixelMouse: Bool) {
    termWrite("\u{1B}_Gi=31,s=1,v=1,a=q,t=d,f=24;AAAA\u{1B}\\\u{1B}[?1016$p\u{1B}[c")
    var got: [UInt8] = []
    var buf = [UInt8](repeating: 0, count: 1024)
    let deadline = Date().addingTimeInterval(1.5)
    while Date() < deadline {
        var pfd = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
        guard poll(&pfd, 1, 100) > 0 else { continue }
        let n = read(STDIN_FILENO, &buf, buf.count)
        if n <= 0 { break }
        got += buf[0..<n]
        let s = String(decoding: got, as: UTF8.self)
        if s.range(of: "\u{1B}\\[\\?[0-9;]*c", options: .regularExpression) != nil { break }
    }
    let s = String(decoding: got, as: UTF8.self)
    let graphics = s.contains("_Gi=31;OK")
    let pixel = s.range(of: "\\[\\?1016;[12]\\$y", options: .regularExpression) != nil
    return (graphics, pixel)
}

// MARK: - viewer

/// `mac view`: a live view of the Mac in the terminal.
/// Tap to click, drag to drag, swipe/wheel to scroll, +/- to zoom, arrows to pan, `i` to type.
final class Viewer {
    enum Mode { case control, type, prompt }
    enum Render: String { case auto, kitty, blocks }

    let cap: Capturer
    var interval: TimeInterval
    var render: Render
    var graphics = false
    var pixelMouse = false
    var mode = Mode.control
    var prompt = ""
    var wheelPans = false
    var zoom: Double = 1
    var center: CGPoint
    var running = true

    var message = ""
    var messageUntil = Date.distantPast
    var nextFrame = Date()
    var lastLines: [String] = []
    var lastSize = TermSize()
    var layout = Layout()
    var buttonDown: CGMouseButton?
    var lastClick = (time: Date.distantPast, point: CGPoint.zero)
    var pressClicks = 1

    // kitty graphics state
    var imageID = 1
    var lastFrame: Data?
    var lastPlacement = ""

    struct TermSize: Equatable {
        var cols = 0, rows = 0, xpx = 0, ypx = 0
        /// Size of one character cell in terminal pixels (a Retina-sized 1:2 guess when the terminal doesn't say).
        var cellW: Double { xpx > 0 && cols > 0 ? Double(xpx) / Double(cols) : 16 }
        var cellH: Double { ypx > 0 && rows > 0 ? Double(ypx) / Double(rows) : 32 }
    }

    struct Layout: Equatable {
        var rect = CGRect.zero        // viewport in display points
        var cols = 0, rows = 0        // cells the picture covers
        var offX = 0, offY = 0        // letterbox offset in cells
        var outW = 0, outH = 0        // pixels to capture
    }

    init(_ cap: Capturer, fps: Double, render: Render) {
        self.cap = cap
        self.render = render
        interval = 1 / fps
        center = CGPoint(x: cap.size.width / 2, y: cap.size.height / 2)
    }

    static func termSize() -> TermSize {
        var ws = winsize()
        guard ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws) == 0, ws.ws_col > 0 else { return TermSize(cols: 80, rows: 24) }
        return TermSize(cols: Int(ws.ws_col), rows: Int(ws.ws_row), xpx: Int(ws.ws_xpixel), ypx: Int(ws.ws_ypixel))
    }

    // MARK: loop

    func run() {
        termEnter()
        signal(SIGTERM) { _ in termLeave(); exit(0) }
        signal(SIGHUP) { _ in termLeave(); exit(0) }
        defer { termLeave() }

        let caps = termProbe()
        graphics = render == .kitty || (render == .auto && caps.graphics)
        termUsedGraphics = graphics
        pixelMouse = caps.pixelMouse
        if pixelMouse { termWrite("\u{1B}[?1016h") }

        if !Synth.trusted {
            Synth.askForAccessibility()
            say("clicks and typing need Accessibility permission for this terminal", for: 6)
        } else if !cap.hidden.isEmpty {
            say("hiding \(cap.hidden.joined(separator: ", ")) so it doesn't film itself", for: 4)
        }

        var buf = [UInt8](repeating: 0, count: 4096)
        while running {
            let wait = max(0, nextFrame.timeIntervalSinceNow)
            var pfd = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
            if poll(&pfd, 1, Int32(wait * 1000)) > 0 {
                let n = read(STDIN_FILENO, &buf, buf.count)
                if n <= 0 { break }
                for ev in TermInput.parse(Array(buf[0..<n])) { handle(ev) }
            }
            if Date() >= nextFrame {
                draw()
                nextFrame = Date().addingTimeInterval(interval)
            } else {
                drawStatus()
            }
        }
    }

    /// Redraw soon, so actions feel responsive without waiting for the next tick.
    func soon(_ delay: TimeInterval = 0.15) {
        nextFrame = min(nextFrame, Date().addingTimeInterval(delay))
    }

    func say(_ s: String, for secs: TimeInterval = 2) {
        message = s
        messageUntil = Date().addingTimeInterval(secs)
    }

    // MARK: geometry

    var viewSize: CGSize { CGSize(width: cap.size.width / zoom, height: cap.size.height / zoom) }

    func clampCenter() {
        let v = viewSize
        center.x = min(max(center.x, v.width / 2), cap.size.width - v.width / 2)
        center.y = min(max(center.y, v.height / 2), cap.size.height - v.height / 2)
    }

    func computeLayout(_ t: TermSize) -> Layout {
        clampCenter()
        let v = viewSize
        var l = Layout()
        l.rect = CGRect(x: center.x - v.width / 2, y: center.y - v.height / 2, width: v.width, height: v.height)
        let usableRows = max(1, t.rows - 1)   // last row is the status bar
        // Half-blocks: a cell is 1 pixel wide and 2 tall. Graphics: real cell size.
        let cw = graphics ? t.cellW : 1, ch = graphics ? t.cellH : 2
        let areaW = Double(t.cols) * cw, areaH = Double(usableRows) * ch
        var w = areaW, h = areaW * v.height / v.width
        if h > areaH { h = areaH; w = areaH * v.width / v.height }
        l.cols = max(1, min(t.cols, Int((w / cw).rounded())))
        l.rows = max(1, min(usableRows, Int((h / ch).rounded())))
        l.offX = (t.cols - l.cols) / 2
        l.offY = (usableRows - l.rows) / 2
        if graphics {
            // Never ask for more than the screen really has.
            let maxW = v.width * cap.scale
            l.outW = Int(min(w, maxW))
            l.outH = Int(Double(l.outW) * v.height / v.width)
        } else {
            l.outW = l.cols
            l.outH = l.rows * 2
        }
        return l
    }

    /// Mouse report → global screen point, or nil outside the picture.
    /// Reports are in cells (1-based) or, with mode 1016, in pixels.
    func point(reportX: Int, reportY: Int) -> CGPoint? {
        let l = layout
        guard l.cols > 0, l.rows > 0 else { return nil }
        let fx: Double, fy: Double   // position in cells, fractional
        if pixelMouse {
            fx = Double(reportX - 1) / lastSize.cellW
            fy = Double(reportY - 1) / lastSize.cellH
        } else {
            fx = Double(reportX) - 0.5
            fy = Double(reportY) - 0.5
        }
        let u = (fx - Double(l.offX)) / Double(l.cols)
        let v = (fy - Double(l.offY)) / Double(l.rows)
        guard (0..<1).contains(u), (0..<1).contains(v) else { return nil }
        return CGPoint(x: l.rect.minX + u * l.rect.width + cap.origin.x,
                       y: l.rect.minY + v * l.rect.height + cap.origin.y)
    }

    // MARK: input

    func handle(_ ev: TermEvent) {
        switch ev {
        case let .mouse(button, x, y, pressed): mouse(button, x, y, pressed)
        case let .key(k):
            switch mode {
            case .control: controlKey(k)
            case .type: typeKey(k)
            case .prompt: promptKey(k)
            }
        }
    }

    func mouse(_ code: Int, _ x: Int, _ y: Int, _ pressed: Bool) {
        let base = code & ~(4 | 8 | 16)   // strip shift/meta/ctrl
        if base & 64 != 0 {
            let up = base & 1 == 0
            if wheelPans {
                pan(0, up ? -0.5 : 0.5)
            } else if let p = point(reportX: x, reportY: y) {
                Synth.scroll(lines: up ? 3 : -3, at: p)
                soon()
            }
            return
        }
        guard let p = point(reportX: x, reportY: y) else {
            if !pressed, let last = buttonDown {
                // Released outside the picture: finish the drag where the cursor is.
                Synth.mouse(last == .right ? .rightMouseUp : .leftMouseUp, at: Synth.cursor, button: last)
                buttonDown = nil
            }
            return
        }
        if base & 32 != 0 {
            if buttonDown == .left { Synth.mouse(.leftMouseDragged, at: p) }
            else if buttonDown == .right { Synth.mouse(.rightMouseDragged, at: p, button: .right) }
            return
        }
        let btn = base & 3
        guard btn == 0 || btn == 2 else { return }   // ignore middle button
        let right = btn == 2
        if pressed {
            let now = Date()
            let close = hypot(p.x - lastClick.point.x, p.y - lastClick.point.y) < 12
            let clicks = (!right && close && now.timeIntervalSince(lastClick.time) < 0.4) ? 2 : 1
            lastClick = (now, p)
            pressClicks = clicks
            Synth.move(p)
            if right { Synth.mouse(.rightMouseDown, at: p, button: .right) }
            else { Synth.mouse(.leftMouseDown, at: p, clicks: clicks) }
            buttonDown = right ? .right : .left
            say("\(right ? "right-" : clicks == 2 ? "double-" : "")click \(Int(p.x)),\(Int(p.y))")
        } else {
            if buttonDown == .right { Synth.mouse(.rightMouseUp, at: p, button: .right) }
            else { Synth.mouse(.leftMouseUp, at: p, clicks: pressClicks) }
            buttonDown = nil
            soon()
        }
    }

    func pan(_ dx: Double, _ dy: Double) {
        let v = viewSize
        center.x += dx * v.width / 4
        center.y += dy * v.height / 4
        soon(0)
    }

    func setZoom(_ z: Double) {
        zoom = min(16, max(1, z))
        soon(0)
    }

    func controlKey(_ k: TermEvent.Key) {
        switch k {
        case .char("q"), .ctrl("c"): running = false
        case .char("+"), .char("="): setZoom(zoom * 2)
        case .char("-"), .char("_"): setZoom(zoom / 2)
        case .char("0"): center = CGPoint(x: cap.size.width / 2, y: cap.size.height / 2); setZoom(1)
        case .left, .char("h"): pan(-1, 0)
        case .right, .char("l"): pan(1, 0)
        case .up, .char("k"): pan(0, -1)
        case .down, .char("j"): pan(0, 1)
        case .char("c"):
            // Center the view on the Mac's mouse pointer.
            let c = Synth.cursor
            center = CGPoint(x: c.x - cap.origin.x, y: c.y - cap.origin.y)
            soon(0)
        case .char("s"):
            wheelPans.toggle()
            say(wheelPans ? "swipe pans the view" : "swipe scrolls the Mac")
        case .char("i"):
            mode = .type
        case .char(":"):
            mode = .prompt
            prompt = ""
        case .char("r"): lastFrame = nil; lastLines = []; soon(0)
        default: break
        }
    }

    func typeKey(_ k: TermEvent.Key) {
        switch k {
        case .ctrl("]"): mode = .control
        case let .char(c): Synth.type(String(c))
        case .enter: Synth.key(Keys.code["return"]!)
        case .tab: Synth.key(Keys.code["tab"]!)
        case .backspace: Synth.key(Keys.code["delete"]!)
        case .forwardDelete: Synth.key(Keys.code["forwarddelete"]!)
        case .esc: Synth.key(Keys.code["escape"]!)
        case .up: Synth.key(Keys.code["up"]!)
        case .down: Synth.key(Keys.code["down"]!)
        case .left: Synth.key(Keys.code["left"]!)
        case .right: Synth.key(Keys.code["right"]!)
        case .home: Synth.key(Keys.code["home"]!)
        case .end: Synth.key(Keys.code["end"]!)
        case .pageUp: Synth.key(Keys.code["pageup"]!)
        case .pageDown: Synth.key(Keys.code["pagedown"]!)
        case let .ctrl(c):
            if let code = Keys.code[String(c)] { Synth.key(code, flags: .maskControl) }
        }
        soon(0.1)
    }

    func promptKey(_ k: TermEvent.Key) {
        switch k {
        case .esc, .ctrl("c"): mode = .control
        case .backspace: if !prompt.isEmpty { prompt.removeLast() }
        case let .char(c): prompt.append(c)
        case .enter:
            mode = .control
            runCommand(prompt.trimmingCharacters(in: .whitespaces))
        default: break
        }
    }

    func runCommand(_ line: String) {
        guard !line.isEmpty else { return }
        let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
        let arg = parts.count > 1 ? parts[1] : ""
        do {
            switch parts[0] {
            case "q", "quit": running = false
            case "type", "t": Synth.type(arg)
            case "key", "k":
                for combo in arg.split(separator: " ") { try Synth.combo(String(combo)) }
            case "open", "o": try Apps.open(arg)
            case "zoom", "z":
                if let n = Double(arg) { setZoom(n) }
                else { try zoomCell(arg) }
            case "fps":
                guard let f = Double(arg), f > 0, f <= 30 else { throw CLIError("fps 0.1–30") }
                interval = 1 / f
            default: throw CLIError("unknown: \(parts[0])  (type, key, open, zoom, fps, q)")
            }
            say("✓ \(line)")
        } catch let e as CLIError {
            say("✗ \(e.message)", for: 4)
        } catch {
            say("✗ \(error)", for: 4)
        }
        soon()
    }

    /// `zoom c3`: zoom into a cell of the same a–h × 1–6 grid `mac shot` uses, relative to the current view.
    func zoomCell(_ cell: String) throws {
        let chars = Array(cell.lowercased())
        guard chars.count >= 2, let col = Shot.letters.firstIndex(of: chars[0]),
              let row = Int(String(chars[1...])), (1...Shot.rows).contains(row) else {
            throw CLIError("bad cell '\(cell)'")
        }
        let r = layout.rect
        center = CGPoint(x: r.minX + (Double(col) + 0.5) * r.width / Double(Shot.cols),
                         y: r.minY + (Double(row) - 0.5) * r.height / Double(Shot.rows))
        setZoom(zoom * Double(Shot.rows))  // the whole cell stays in view
    }

    // MARK: drawing

    func draw() {
        let size = Viewer.termSize()
        if size != lastSize {
            lastSize = size
            lastLines = []
            lastFrame = nil
            termWrite("\u{1B}[0m\u{1B}[2J")
        }
        layout = computeLayout(size)
        let l = layout
        guard let shot = cap.capture(l.rect, width: graphics ? l.outW : l.outW * 2,
                                     height: graphics ? l.outH : l.outH * 2) else {
            say("capture failed: check Screen Recording permission", for: 3)
            drawStatus()
            return
        }
        if graphics { drawGraphics(shot) } else { drawBlocks(shot) }
        drawStatus()
    }

    /// Where the Mac's pointer is, as a fraction of the view (nil if outside it).
    func pointerFraction() -> (Double, Double)? {
        let c = Synth.cursor, r = layout.rect
        let u = (c.x - cap.origin.x - r.minX) / r.width
        let v = (c.y - cap.origin.y - r.minY) / r.height
        return (0..<1).contains(u) && (0..<1).contains(v) ? (Double(u), Double(v)) : nil
    }

    /// Full-resolution frames through the kitty graphics protocol (kitty, Ghostty, Rex, WezTerm…).
    func drawGraphics(_ shot: CGImage) {
        let l = layout
        let w = shot.width, h = shot.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.draw(shot, in: CGRect(x: 0, y: 0, width: w, height: h))
        if let (u, v) = pointerFraction() {
            // Pointer marker (CG origin is bottom-left).
            let r = max(4, Double(w) / 250)
            let c = CGPoint(x: u * Double(w), y: (1 - v) * Double(h))
            let dot = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
            ctx.setFillColor(CGColor(red: 1, green: 0.16, blue: 0.47, alpha: 0.9))
            ctx.fillEllipse(in: dot)
            ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.setLineWidth(max(1.5, r / 3))
            ctx.strokeEllipse(in: dot)
        }
        guard let img = ctx.makeImage(), let raw = img.dataProvider?.data as Data? else { return }

        let placement = "\(l.offX),\(l.offY),\(l.cols),\(l.rows)"
        // Nothing changed on screen: send nothing.
        if raw == lastFrame, placement == lastPlacement { return }
        lastFrame = raw
        guard let png = try? Shot.pngData(img) else { return }
        let b64 = png.base64EncodedString()

        // Place the new image, then delete the previous one: no flicker between frames.
        let old = imageID
        imageID = imageID == 1 ? 2 : 1
        var out = "\u{1B}[\(l.offY + 1);\(l.offX + 1)H"
        var start = b64.startIndex
        var first = true
        while start < b64.endIndex {
            let end = b64.index(start, offsetBy: 4096, limitedBy: b64.endIndex) ?? b64.endIndex
            let more = end < b64.endIndex ? 1 : 0
            let keys = first ? "a=T,f=100,i=\(imageID),p=1,c=\(l.cols),r=\(l.rows),C=1,q=2,m=\(more)" : "q=2,m=\(more)"
            out += "\u{1B}_G\(keys);\(b64[start..<end])\u{1B}\\"
            first = false
            start = end
        }
        out += "\u{1B}_Ga=d,d=I,i=\(old),q=2\u{1B}\\"
        if placement != lastPlacement {
            // The picture moved or resized: clear the text area so no old cells peek out.
            out = "\u{1B}[0m" + (0..<max(0, lastSize.rows - 1)).map { "\u{1B}[\($0 + 1);1H\u{1B}[K" }.joined() + out
            lastPlacement = placement
        }
        termWrite(out)
    }

    /// Truecolor half-blocks: works in any terminal, two pixels per character.
    func drawBlocks(_ shot: CGImage) {
        let l = layout
        guard let img = Shot.resize(shot, l.outW, l.outH),
              let data = img.dataProvider?.data, let px = CFDataGetBytePtr(data) else { return }
        let bpr = img.bytesPerRow
        let pointer = pointerFraction().map { (Int($0.0 * Double(l.outW)), Int($0.1 * Double(l.rows))) }

        var lines: [String] = []
        for row in 0..<max(0, lastSize.rows - 1) {
            let y = row - l.offY
            guard y >= 0, y < l.rows else { lines.append("\u{1B}[0m\u{1B}[K"); continue }
            var s = "\u{1B}[0m" + String(repeating: " ", count: l.offX)
            var lastFG = (-1, -1, -1), lastBG = (-1, -1, -1)
            for x in 0..<l.outW {
                let t = (2 * y) * bpr + x * 4, b = (2 * y + 1) * bpr + x * 4
                let fg = (Int(px[t]), Int(px[t + 1]), Int(px[t + 2]))
                let bg = (Int(px[b]), Int(px[b + 1]), Int(px[b + 2]))
                if let p = pointer, p.0 == x, p.1 == y {
                    s += "\u{1B}[38;2;255;40;120m\u{1B}[48;2;\(bg.0);\(bg.1);\(bg.2)m●"
                    lastFG = (-1, -1, -1); lastBG = (-1, -1, -1)
                    continue
                }
                if fg != lastFG { s += "\u{1B}[38;2;\(fg.0);\(fg.1);\(fg.2)m"; lastFG = fg }
                if bg != lastBG { s += "\u{1B}[48;2;\(bg.0);\(bg.1);\(bg.2)m"; lastBG = bg }
                s += "▀"
            }
            s += "\u{1B}[0m\u{1B}[K"
            lines.append(s)
        }

        // Only send rows that changed: keeps it usable over slow links.
        var out = ""
        for (i, line) in lines.enumerated() where i >= lastLines.count || lastLines[i] != line {
            out += "\u{1B}[\(i + 1);1H" + line
        }
        lastLines = lines
        termWrite(out)
    }

    var lastStatus = ""

    func drawStatus() {
        let cols = max(10, lastSize.cols)
        var text: String
        switch mode {
        case .prompt:
            text = ":" + prompt + "▏"
        case .type:
            text = " TYPE  keys go to the Mac · Ctrl-] back"
        case .control:
            let z = zoom == 1 ? "" : "  \(Int(zoom))×"
            let hd = graphics ? " HD" : ""
            text = " LIVE\(hd)\(z)  tap=click  swipe=\(wheelPans ? "pan" : "scroll")  +/- zoom  ←↑→↓ pan  i type  : cmd  q quit"
        }
        if Date() < messageUntil, mode != .prompt { text = " \(message)  ·" + text }
        if text.count > cols { text = String(text.prefix(cols)) }
        else { text += String(repeating: " ", count: cols - text.count) }
        let style = mode == .type ? "\u{1B}[30;42m" : mode == .prompt ? "\u{1B}[0m" : "\u{1B}[7m"
        let s = "\u{1B}[\(max(1, lastSize.rows));1H\(style)\(text)\u{1B}[0m"
        guard s != lastStatus else { return }
        lastStatus = s
        termWrite(s)
    }
}

enum View {
    static func run(_ args: [String]) throws {
        var fps = 2.0
        var render = Viewer.Render.auto
        var hideSelf = true
        var hide: [String] = []
        var i = 0
        func value() throws -> String {
            i += 1
            guard i < args.count else { throw CLIError("\(args[i - 1]) needs a value") }
            return args[i]
        }
        while i < args.count {
            switch args[i] {
            case "--fps":
                guard let f = Double(try value()), f > 0, f <= 30 else { throw CLIError("--fps needs 0.1–30") }
                fps = f
            case "--mode":
                guard let m = Viewer.Render(rawValue: try value()) else { throw CLIError("--mode auto|kitty|blocks") }
                render = m
            case "--hide": hide.append(try value())
            case "--show-self": hideSelf = false
            default:
                throw CLIError("unknown option \(args[i]). Usage: mac view [--fps N] [--mode auto|kitty|blocks] [--hide <app>] [--show-self]")
            }
            i += 1
        }
        guard isatty(STDIN_FILENO) != 0, isatty(STDOUT_FILENO) != 0 else {
            throw CLIError("mac view needs an interactive terminal")
        }
        let cap = try Capturer(hideSelf: hideSelf, hideNames: hide)
        Viewer(cap, fps: fps, render: render).run()
    }
}
