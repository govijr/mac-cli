import AppKit
import Network

struct PhoneRequest: Decodable {
    let token: String
    let action: String
    var app: String?
    var lease: String?
    var ratio: Double?
    var x: Double?
    var y: Double?
    var lines: Int?
    var text: String?
}

struct PhoneReply {
    var status = "200 OK"
    var mime = "application/json"
    var body = Data("{}".utf8)

    static func json(_ value: Any) throws -> Self {
        Self(body: try JSONSerialization.data(withJSONObject: value))
    }

    static func error(_ message: String, status: String = "400 Bad Request") -> Self {
        Self(status: status, mime: "text/plain", body: Data(message.utf8))
    }

    var wire: Data {
        var headers = [
            "HTTP/1.1 \(status)", "Content-Type: \(mime)",
            "Connection: close", "Cache-Control: no-store", "Referrer-Policy: same-origin",
            "X-Content-Type-Options: nosniff", "X-Frame-Options: DENY",
            "Content-Security-Policy: default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src blob:; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'"
        ]
        if status != "204 No Content" { headers.append("Content-Length: \(body.count)") }
        return Data((headers.joined(separator: "\r\n") + "\r\n\r\n").utf8) + body
    }
}

// One bounded request per connection. The fragment secret never appears in HTTP URLs.
enum PhoneHTTP {
    case page, api(PhoneRequest), reject

    static func parse(_ bytes: Data, token: String) -> Self? {
        guard bytes.count <= 32768 else { return .reject }
        guard let split = bytes.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: bytes[..<split.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        var headers = [String: String]()
        for line in lines.dropFirst() {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { return .reject }
            let key = parts[0].lowercased()
            guard headers[key] == nil else { return .reject }
            headers[key] = parts[1].trimmingCharacters(in: .whitespaces)
        }
        guard let host = headers["host"]?.lowercased(),
              host.range(of: #"^(localhost|127\.0\.0\.1|\[::1\])(:[0-9]+)?$"#, options: .regularExpression) != nil,
              headers["transfer-encoding"] == nil else { return .reject }
        if let origin = headers["origin"], origin != "http://" + host { return .reject }
        let line = lines[0].split(separator: " ")
        guard line.count == 3 else { return .reject }
        if line[0] == "GET", line[1] == "/" { return .page }
        guard line[0] == "POST", line[1] == "/api",
              let n = Int(headers["content-length"] ?? ""), (1...24576).contains(n) else { return .reject }
        let body = bytes[split.upperBound...]
        guard body.count >= n else { return nil }
        guard body.count == n, let req = try? JSONDecoder().decode(PhoneRequest.self, from: body),
              req.token == token else { return .reject }
        return .api(req)
    }
}

@MainActor
final class Phone {
    let desktop = PhoneDesktop()
    let token = UUID().uuidString + UUID().uuidString
    private var signals: [DispatchSourceSignal] = []
    private var connections = 0

    static func run(_ args: [String]) throws {
        if args == ["--help"] || args == ["-h"] {
            print("Usage: mac phone [--port 7842]\nOpen the private localhost link in Rex. Ctrl-C restores the window and stops the session.")
            return
        }
        let port = try parsePort(args)
        let params = NWParameters.tcp
        // NWListener requires the port here only, not again in its initializer.
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)
        let listener = try NWListener(using: params)
        let phone = Phone()
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                print("""
                mac phone · \(Host.current().localizedName ?? "Mac")
                Tap this link in Rex, or open it on this Mac:
                http://localhost:\(port.rawValue)/#\(phone.token)

                Keep this link private. It grants control of your Mac.
                Press Ctrl-C to restore the window and stop.
                """)
                fflush(stdout)
            case .failed(let e):
                MainActor.assumeIsolated { phone.desktop.restore() }
                let hint = e == .posix(.EADDRINUSE) ? " Try --port with another port." : ""
                fputs("mac phone: cannot listen on 127.0.0.1:\(port.rawValue) (\(e)).\(hint)\n", stderr)
                exit(1)
            default: break
            }
        }
        listener.newConnectionHandler = { connection in MainActor.assumeIsolated { phone.accept(connection) } }
        for sig in [SIGINT, SIGTERM, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { phone.desktop.restore(); exit(0) }
            source.resume()
            phone.signals.append(source)
        }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { phone.desktop.expire() }
        }
        listener.start(queue: .main)
        withExtendedLifetime(listener) { RunLoop.main.run() }
    }

    nonisolated static func parsePort(_ args: [String]) throws -> NWEndpoint.Port {
        if args.isEmpty { return 7842 }
        guard args.count == 2, args[0] == "--port", let n = UInt16(args[1]), n > 0,
              let port = NWEndpoint.Port(rawValue: n) else { throw CLIError("usage: mac phone [--port 1-65535]") }
        return port
    }

    private func accept(_ c: NWConnection) {
        guard connections < 40 else { c.cancel(); return }
        connections += 1
        c.stateUpdateHandler = { state in
            if case .cancelled = state { MainActor.assumeIsolated { self.connections -= 1 } }
            if case .failed = state { c.cancel() }
        }
        c.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak c] in c?.cancel() }
        read(c, Data())
    }

    private func read(_ c: NWConnection, _ bytes: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 32768) { chunk, _, done, error in
            guard error == nil, let chunk else { c.cancel(); return }
            let data = bytes + chunk
            guard let request = PhoneHTTP.parse(data, token: self.token) else {
                if done { c.cancel() } else { MainActor.assumeIsolated { self.read(c, data) } }
                return
            }
            Task { @MainActor in
                let reply: PhoneReply
                switch request {
                case .page: reply = PhoneReply(mime: "text/html; charset=utf-8", body: Data(phonePage.utf8))
                case .reject: reply = .error("Open the complete link printed by mac phone.", status: "403 Forbidden")
                case .api(let req):
                    do { reply = try await self.desktop.handle(req) }
                    catch let e as CLIError { reply = .error(e.message) }
                    catch { reply = .error(error.localizedDescription) }
                }
                c.send(content: reply.wire, contentContext: .finalMessage, completion: .contentProcessed { _ in c.cancel() })
            }
        }
    }
}
