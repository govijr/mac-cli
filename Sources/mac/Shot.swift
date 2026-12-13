import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// `mac shot`: capture the screen and draw it in the terminal.
/// The image is split into a lettered grid (columns a–h, rows 1–6); passing
/// cell names zooms into that cell, and cells can be chained to zoom further.
enum Shot {
    static let cols = 8
    static let rows = 6
    static let letters = Array("abcdefgh")

    enum Mode: String { case blocks, iterm, kitty }

    static func run(_ argv: [String]) throws {
        var cells: [String] = []
        var grid = true
        var mode = detectMode()
        var width: Int?
        var save: String?

        var i = 0
        while i < argv.count {
            let a = argv[i]
            switch a {
            case "--grid": grid = true
            case "--no-grid": grid = false
            case "--mode":
                i += 1
                guard i < argv.count, let m = Mode(rawValue: argv[i]) else {
                    throw CLIError("--mode must be blocks, iterm or kitty")
                }
                mode = m
            case "--width":
                i += 1
                guard i < argv.count, let w = Int(argv[i]), w > 10 else { throw CLIError("--width needs a number") }
                width = w
            case "--save":
                i += 1
                guard i < argv.count else { throw CLIError("--save needs a path") }
                save = argv[i]
            default:
                if a.hasPrefix("-") { throw CLIError("unknown option \(a)") }
                cells.append(a.lowercased())
            }
            i += 1
        }

        var image = try capture()
        var path: [String] = []
        for cell in cells {
            image = try zoom(image, cell: cell)
            path.append(cell)
        }

        if let save {
            try writePNG(image, to: URL(fileURLWithPath: (save as NSString).expandingTildeInPath))
        }

        let shown = grid ? drawGrid(on: image) : image
        let title = path.isEmpty ? "screen" : "zoom " + path.joined(separator: " → ")
        print("\u{1B}[1m\(title)\u{1B}[0m  \(image.width)×\(image.height)")

        switch mode {
        case .iterm: try showITerm(shown)
        case .kitty: try showKitty(shown)
        case .blocks: showBlocks(shown, grid: grid, width: width)
        }
        if grid {
            let next = path.isEmpty ? "mac shot c3" : "mac shot \(path.joined(separator: " ")) c3"
            print("zoom: \(next)   (columns a–h, rows 1–6)")
        }
    }

    // MARK: capture

    static func capture() throws -> CGImage {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("mac-shot-\(getpid()).png")
        defer { try? FileManager.default.removeItem(at: tmp) }
        // -x: no sound, -m: main display only
        try shell("/usr/sbin/screencapture", ["-x", "-m", "-t", "png", tmp.path])
        // Read into memory first: the temp file is deleted on return and CGImageSource decodes lazily.
        guard let data = try? Data(contentsOf: tmp),
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else {
            throw CLIError("could not capture the screen. Give your terminal Screen Recording permission (System Settings → Privacy & Security → Screen & System Audio Recording).")
        }
        return img
    }

    static func zoom(_ image: CGImage, cell: String) throws -> CGImage {
        let chars = Array(cell)
        guard chars.count >= 2,
              let col = letters.firstIndex(of: chars[0]),
              let row = Int(String(chars[1...])), (1...rows).contains(row) else {
            throw CLIError("bad cell '\(cell)'. Use a column a–h and a row 1–6, like c3.")
        }
        let cw = Double(image.width) / Double(cols)
        let ch = Double(image.height) / Double(rows)
        let rect = CGRect(x: (Double(col) * cw).rounded(.down),
                          y: (Double(row - 1) * ch).rounded(.down),
                          width: cw.rounded(.up), height: ch.rounded(.up))
        guard let cropped = image.cropping(to: rect) else { throw CLIError("could not zoom into \(cell)") }
        return cropped
    }

    // MARK: grid overlay

    static func drawGrid(on image: CGImage) -> CGImage {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))

        let cw = CGFloat(w) / CGFloat(cols), ch = CGFloat(h) / CGFloat(rows)
        let line = max(1, CGFloat(min(w, h)) / 400)
        ctx.setLineWidth(line)
        ctx.setStrokeColor(CGColor(red: 1, green: 0.2, blue: 0.6, alpha: 0.8))
        for c in 1..<cols {
            ctx.move(to: CGPoint(x: CGFloat(c) * cw, y: 0)); ctx.addLine(to: CGPoint(x: CGFloat(c) * cw, y: CGFloat(h)))
        }
        for r in 1..<rows {
            ctx.move(to: CGPoint(x: 0, y: CGFloat(r) * ch)); ctx.addLine(to: CGPoint(x: CGFloat(w), y: CGFloat(r) * ch))
        }
        ctx.strokePath()

        // Cell labels in each cell's top-left corner (CG origin is bottom-left).
        let fontSize = max(10, min(cw, ch) / 5)
        let font = CTFontCreateWithName("Menlo-Bold" as CFString, fontSize, nil)
        for r in 0..<rows {
            for c in 0..<cols {
                let label = "\(letters[c])\(r + 1)"
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: CGColor(red: 1, green: 1, blue: 1, alpha: 1),
                ]
                let ctLine = CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: attrs))
                let bounds = CTLineGetBoundsWithOptions(ctLine, [])
                let x = CGFloat(c) * cw + fontSize * 0.3
                let top = CGFloat(h) - CGFloat(r) * ch
                let y = top - fontSize * 1.1
                ctx.setFillColor(CGColor(red: 0.85, green: 0.1, blue: 0.5, alpha: 0.85))
                ctx.fill(CGRect(x: x - fontSize * 0.2, y: y - fontSize * 0.25,
                                width: bounds.width + fontSize * 0.4, height: fontSize * 1.25))
                ctx.textPosition = CGPoint(x: x, y: y)
                CTLineDraw(ctLine, ctx)
            }
        }
        return ctx.makeImage() ?? image
    }

    // MARK: output

    static func detectMode() -> Mode {
        let env = ProcessInfo.processInfo.environment
        let prog = env["TERM_PROGRAM"] ?? ""
        if prog == "iTerm.app" || prog == "WezTerm" || env["LC_TERMINAL"] == "iTerm2" { return .iterm }
        if env["KITTY_WINDOW_ID"] != nil || env["TERM"] == "xterm-kitty" || prog == "ghostty" { return .kitty }
        return .blocks
    }

    static func terminalSize() -> (cols: Int, rows: Int) {
        var ws = winsize()
        if ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws) == 0, ws.ws_col > 0 {
            return (Int(ws.ws_col), Int(ws.ws_row))
        }
        return (80, 24)
    }

    static func pngData(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw CLIError("could not encode PNG")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw CLIError("could not encode PNG") }
        return data as Data
    }

    static func writePNG(_ image: CGImage, to url: URL) throws {
        try pngData(image).write(to: url)
    }

    /// Shrink before sending so phones and remote sessions don't get a 5K PNG.
    static func scaled(_ image: CGImage, maxWidth: Int) -> CGImage {
        guard image.width > maxWidth else { return image }
        let w = maxWidth, h = Int(Double(image.height) * Double(maxWidth) / Double(image.width))
        return resize(image, w, h) ?? image
    }

    static func showITerm(_ image: CGImage) throws {
        let b64 = try pngData(scaled(image, maxWidth: 1600)).base64EncodedString()
        print("\u{1B}]1337;File=inline=1;width=100%;preserveAspectRatio=1:\(b64)\u{07}")
    }

    static func showKitty(_ image: CGImage) throws {
        let b64 = try pngData(scaled(image, maxWidth: 1600)).base64EncodedString()
        let cols = terminalSize().cols
        var start = b64.startIndex
        var first = true
        while start < b64.endIndex {
            let end = b64.index(start, offsetBy: 4096, limitedBy: b64.endIndex) ?? b64.endIndex
            let more = end < b64.endIndex ? 1 : 0
            let head = first ? "a=T,f=100,c=\(cols),m=\(more)" : "m=\(more)"
            FileHandle.standardOutput.write("\u{1B}_G\(head);\(b64[start..<end])\u{1B}\\".data(using: .utf8)!)
            first = false
            start = end
        }
        print("")
    }

    static func resize(_ image: CGImage, _ w: Int, _ h: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// Truecolor half-blocks: each character cell shows two vertical pixels. Works in any terminal.
    static func showBlocks(_ image: CGImage, grid: Bool, width: Int?) {
        let term = terminalSize()
        let gutter = grid ? 2 : 0
        var w = (width ?? term.cols) - gutter
        var h = Int(Double(image.height) * Double(w) / Double(image.width))
        let maxH = max(4, (term.rows - 4) * 2)
        if width == nil, h > maxH {
            h = maxH
            w = Int(Double(image.width) * Double(h) / Double(image.height))
        }
        h -= h % 2
        guard w > 0, h > 0, let small = resize(image, w, h),
              let data = small.dataProvider?.data, let px = CFDataGetBytePtr(data) else { return }
        let bpr = small.bytesPerRow

        var out = ""
        if grid {
            // Column letters centred over each grid column.
            var header = [Character](repeating: " ", count: w)
            for c in 0..<cols {
                let x = Int((Double(c) + 0.5) * Double(w) / Double(cols))
                if x < w { header[x] = letters[c] }
            }
            out += String(repeating: " ", count: gutter) + "\u{1B}[1m" + String(header) + "\u{1B}[0m\n"
        }
        let termRows = h / 2
        for y in 0..<termRows {
            if grid {
                // Row number at the middle of each grid row.
                let r = Int(Double(y) * Double(rows) / Double(termRows))
                let mid = Int((Double(r) + 0.5) * Double(termRows) / Double(rows))
                out += y == mid ? "\u{1B}[1m\(r + 1)\u{1B}[0m " : "  "
            }
            for x in 0..<w {
                let t = (2 * y) * bpr + x * 4
                let b = (2 * y + 1) * bpr + x * 4
                out += "\u{1B}[38;2;\(px[t]);\(px[t + 1]);\(px[t + 2])m\u{1B}[48;2;\(px[b]);\(px[b + 1]);\(px[b + 2])m▀"
            }
            out += "\u{1B}[0m\n"
        }
        FileHandle.standardOutput.write(out.data(using: .utf8)!)
    }
}
