import AppKit
import ApplicationServices
import ScreenCaptureKit

private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return value
}

private func focusedWindow(_ pid: pid_t) -> AXUIElement? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.6)
    guard let value = attribute(app, kAXFocusedWindowAttribute),
          CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
}

enum PhoneGeometry {
    static func portrait(in visible: CGRect, ratio: Double) -> CGRect {
        let h = min(visible.height, visible.width / ratio)
        let w = h * ratio
        return CGRect(x: (visible.midX - w / 2).rounded(), y: (visible.midY - h / 2).rounded(),
                      width: floor(w), height: floor(h))
    }

    static func matches(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 2 && abs(a.minY - b.minY) < 2 &&
        abs(a.width - b.width) < 2 && abs(a.height - b.height) < 2
    }

    static func point(_ x: Double?, _ y: Double?, in frame: CGRect) throws -> CGPoint {
        guard let x, let y, (0...1).contains(x), (0...1).contains(y) else { throw CLIError("Invalid touch.") }
        return CGPoint(x: frame.minX + min(frame.width - 1, x * frame.width),
                       y: frame.minY + min(frame.height - 1, y * frame.height))
    }
}

private extension AXUIElement {
    var bounds: CGRect? {
        guard let position = attribute(self, kAXPositionAttribute), let size = attribute(self, kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &rect.origin),
              AXValueGetValue(size as! AXValue, .cgSize, &rect.size), !rect.isEmpty else { return nil }
        return rect
    }

    func place(_ frame: CGRect) {
        var size = frame.size, origin = frame.origin
        guard let s = AXValueCreate(.cgSize, &size), let p = AXValueCreate(.cgPoint, &origin) else { return }
        AXUIElementSetAttributeValue(self, kAXSizeAttribute as CFString, s)
        AXUIElementSetAttributeValue(self, kAXPositionAttribute as CFString, p)
        AXUIElementSetAttributeValue(self, kAXSizeAttribute as CFString, s)
    }
}

@MainActor
final class PhoneWindow {
    let pid: pid_t
    let element: AXUIElement
    let original: CGRect
    private var changed = false
    private var filter: SCContentFilter?
    private var captured: CGRect?
    private var drawing = false
    private var previousJPEG: Data?
    private var drag: CGPoint?
    private var lastTap: (CGPoint, Date)?

    init(pid: pid_t, element: AXUIElement) throws {
        guard let frame = element.bounds else { throw CLIError("No usable window. Open a document on the Mac first.") }
        self.pid = pid
        self.element = element
        original = frame
    }

    func restore() {
        endDrag()
        if changed { element.place(original); changed = false }
    }

    func fit(_ ratio: Double) {
        guard let first = NSScreen.screens.first, attribute(element, "AXFullScreen") as? Bool != true else { return }
        let screens = NSScreen.screens.map { screen -> CGRect in
            let v = screen.visibleFrame
            return CGRect(x: v.minX, y: first.frame.maxY - v.maxY, width: v.width, height: v.height)
        }
        let area = screens.first { $0.contains(CGPoint(x: original.midX, y: original.midY)) } ?? screens[0]
        changed = true
        element.place(PhoneGeometry.portrait(in: area, ratio: ratio))
        // Respect apps with a minimum width and keep the entire window on screen.
        if let actual = element.bounds, !area.contains(actual) {
            element.place(CGRect(x: max(area.minX, area.midX - actual.width / 2), y: area.minY,
                                 width: actual.width, height: actual.height))
        }
    }

    private func focusedFrame() throws -> CGRect {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let focused = focusedWindow(pid), CFEqual(element, focused), let frame = element.bounds else {
            throw CLIError("Window lost focus. Tap the app to reopen it.")
        }
        return frame
    }

    func screenshot() async throws -> PhoneReply {
        guard !drawing else { throw CLIError("Capture already in progress.") }
        drawing = true
        defer { drawing = false }
        let frame = try focusedFrame()
        if filter == nil {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let matches = content.windows.filter {
                $0.owningApplication?.processID == pid && $0.windowLayer == 0 && PhoneGeometry.matches(frame, $0.frame)
            }
            let title = attribute(element, kAXTitleAttribute) as? String
            let candidates = matches.count > 1 ? matches.filter { $0.title == title } : matches
            guard candidates.count == 1, let window = candidates.first else {
                throw CLIError("Couldn’t identify this window. Try a standard, visible window.")
            }
            filter = SCContentFilter(desktopIndependentWindow: window)
        }
        let config = SCStreamConfiguration()
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false
        let scale = min(2, 1080 / frame.width, 1920 / frame.height)
        config.width = max(2, Int(frame.width * scale))
        config.height = max(2, Int(frame.height * scale))
        guard let filter else { throw CLIError("Capture unavailable.") }
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard PhoneGeometry.matches(frame, try focusedFrame()) else { throw CLIError("Window moved. Reopen the app.") }
        captured = frame
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.76]) else {
            throw CLIError("Couldn’t encode the window.")
        }
        // The client polls sequentially and keeps the last decoded image on screen.
        if previousJPEG == data { return PhoneReply(status: "204 No Content", body: Data()) }
        previousJPEG = data
        return PhoneReply(mime: "image/jpeg", body: data)
    }

    private func endDrag() {
        if let drag { Synth.mouse(.leftMouseUp, at: drag) }
        drag = nil
    }

    func input(_ req: PhoneRequest) throws {
        let frame = try focusedFrame()
        guard let captured, PhoneGeometry.matches(frame, captured) else { throw CLIError("Wait for the next frame.") }
        switch req.action {
        case "key": try Synth.combo(req.text ?? "")
        case "type":
            guard let text = req.text, text.utf16.count <= 512 else { throw CLIError("Send up to 512 characters at once.") }
            Synth.type(text)
        case "up": endDrag()
        default:
            let p = try PhoneGeometry.point(req.x, req.y, in: frame)
            if req.action != "move" {
                var hit: AXUIElement?
                guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &hit) == .success,
                      let hit, let window = attribute(hit, kAXWindowAttribute) ?? (CFEqual(hit, element) ? hit : nil),
                      CFEqual(window, element) else { throw CLIError("That part of the window is covered.") }
            }
            switch req.action {
            case "tap":
                let double = lastTap.map { hypot($0.0.x - p.x, $0.0.y - p.y) < 16 && Date().timeIntervalSince($0.1) < 0.45 } ?? false
                Synth.click(at: p, clicks: double ? 2 : 1)
                lastTap = double ? nil : (p, Date())
            case "scroll": Synth.scroll(lines: Int32(clamping: max(-12, min(12, req.lines ?? 0))), at: p)
            case "down": endDrag(); Synth.move(p); Synth.mouse(.leftMouseDown, at: p); drag = p
            case "move":
                if drag != nil { Synth.mouse(.leftMouseDragged, at: p); drag = p }
            default: throw CLIError("Unknown gesture.")
            }
        }
    }
}

@MainActor
final class PhoneDesktop {
    private var apps = [String: URL]()
    private var window: PhoneWindow?
    private var lease: String?
    private var lastSeen = ProcessInfo.processInfo.systemUptime
    private let workspace = NSWorkspace.shared

    func restore() {
        window?.restore()
        window = nil
        lease = nil
    }

    func expire() {
        if lease != nil && ProcessInfo.processInfo.systemUptime - lastSeen > 12 { restore() }
    }

    private func list() throws -> PhoneReply {
        let running = Set(Apps.regular().compactMap { $0.bundleURL?.standardizedFileURL })
        var urls = running
        urls.insert(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app").standardizedFileURL)
        for dir in ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities",
                    NSHomeDirectory() + "/Applications"] {
            let files = try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: dir),
                includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            for url in files ?? [] where url.pathExtension == "app" { urls.insert(url.standardizedFileURL) }
        }
        apps.removeAll()
        var entries = [[String: Any]]()
        for url in urls {
            let id = url.path
            apps[id] = url
            entries.append(["id": id, "name": FileManager.default.displayName(atPath: id).replacingOccurrences(of: ".app", with: ""),
                            "running": running.contains(url)])
        }
        return try .json(["host": Host.current().localizedName ?? "Mac", "apps": entries])
    }

    private func open(_ url: URL, ratio: Double, id: String) async throws {
        try requireAccessibility()
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            throw CLIError("Allow Screen & System Audio Recording for the Mac host in System Settings, then restart it.")
        }
        let app = try await workspace.openApplication(at: url, configuration: .init())
        for _ in 0..<45 {
            try await Task.sleep(for: .milliseconds(110))
            guard lease == id else { throw CLIError("Session ended.") }
            if workspace.frontmostApplication?.processIdentifier == app.processIdentifier,
               let element = focusedWindow(app.processIdentifier), element.bounds != nil {
                let target = try PhoneWindow(pid: app.processIdentifier, element: element)
                window = target
                target.fit(ratio)
                try await Task.sleep(for: .milliseconds(240))
                return
            }
        }
        throw CLIError("No focused window. Open a document or unminimize the app on your Mac.")
    }

    func handle(_ req: PhoneRequest) async throws -> PhoneReply {
        if req.action == "list" { return try list() }
        if req.action == "icon" || req.action == "open" {
            guard let key = req.app, let url = apps[key] else { throw CLIError("Refresh the app list.") }
            if req.action == "icon" {
                let icon = workspace.icon(forFile: url.path)
                let size = NSSize(width: 144, height: 144)
                let small = NSImage(size: size)
                small.lockFocus()
                icon.draw(in: NSRect(origin: .zero, size: size))
                small.unlockFocus()
                guard let tiff = small.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
                else { throw CLIError("Icon unavailable.") }
                return PhoneReply(mime: "image/png", body: png)
            }
            guard let id = req.lease, !id.isEmpty, let ratio = req.ratio, (0.2...6).contains(ratio) else { throw CLIError("Invalid window size.") }
            restore()
            lease = id
            lastSeen = ProcessInfo.processInfo.systemUptime
            do { try await open(url, ratio: ratio, id: id) }
            catch { if lease == id { restore() }; throw error }
            return PhoneReply()
        }
        guard let id = lease, id == req.lease else { throw CLIError("Session ended. Reopen the app.") }
        if req.action == "home" { restore(); return PhoneReply() }
        guard let window else { throw CLIError("Window not ready.") }
        lastSeen = ProcessInfo.processInfo.systemUptime
        if req.action == "frame" {
            let reply: PhoneReply
            do { reply = try await window.screenshot() }
            catch {
                if lease == id { restore() }
                throw error
            }
            guard lease == id else { throw CLIError("Session ended.") }
            return reply
        }
        try window.input(req)
        return PhoneReply()
    }
}
