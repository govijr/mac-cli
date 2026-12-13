import XCTest
@testable import mac

final class PhoneTests: XCTestCase {
    func testPort() throws {
        XCTAssertEqual(try Phone.parsePort([]).rawValue, 7842)
        XCTAssertEqual(try Phone.parsePort(["--port", "9001"]).rawValue, 9001)
        for args in [["--port"], ["--port", "0"], ["--port", "65536"], ["--host", "0.0.0.0"]] {
            XCTAssertThrowsError(try Phone.parsePort(args))
        }
    }

    func testFitsWithinSecondaryDisplay() throws {
        let screen = CGRect(x: -1440, y: -120, width: 1440, height: 900)
        let tall = PhoneGeometry.portrait(in: screen, ratio: 0.5)
        XCTAssertEqual(tall, CGRect(x: -945, y: -120, width: 450, height: 900))
        XCTAssertEqual(try PhoneGeometry.point(0.5, 0.5, in: tall), CGPoint(x: -720, y: 330))
        XCTAssertEqual(try PhoneGeometry.point(1, 1, in: tall), CGPoint(x: -496, y: 779))
        XCTAssertThrowsError(try PhoneGeometry.point(-0.01, 1, in: tall))
        XCTAssertThrowsError(try PhoneGeometry.point(0, .nan, in: tall))
        XCTAssertThrowsError(try PhoneGeometry.point(nil, nil, in: tall))
        let wide = PhoneGeometry.portrait(in: screen, ratio: 2)
        XCTAssertTrue(screen.contains(wide))
        XCTAssertEqual(wide.width, 1440)
        XCTAssertFalse(PhoneGeometry.matches(tall, wide))
        XCTAssertTrue(PhoneGeometry.matches(tall, tall.offsetBy(dx: 0.5, dy: 0)))
    }

    private func request(host: String = "localhost:9090", origin: String = "http://localhost:9090",
                         token: String = "secret", extra: String = "") -> Data {
        let body = #"{"token":"\#(token)","action":"type","text":"hi 👋"}"#
        return Data("POST /api HTTP/1.1\r\nHost: \(host)\r\nOrigin: \(origin)\r\n\(extra)Content-Length: \(body.utf8.count)\r\n\r\n\(body)".utf8)
    }

    func testFragmentedRequest() {
        let data = request()
        for i in data.indices {
            XCTAssertNil(PhoneHTTP.parse(data.prefix(i), token: "secret"))
        }
        guard case .api(let decoded) = PhoneHTTP.parse(data, token: "secret") else { return XCTFail() }
        XCTAssertEqual(decoded.text, "hi 👋")
        XCTAssertEqual(decoded.action, "type")
    }

    func testRejectInvalidRequests() {
        for data in [request(origin: "https://example.org"), request(token: "expired"),
                     request(host: "example.org", origin: "http://example.org"),
                     request(extra: "Content-Length: 2\r\n"), request(extra: "Transfer-Encoding: chunked\r\n"),
                     request() + request(), Data(repeating: 0, count: 32769)] {
            guard case .reject = PhoneHTTP.parse(data, token: "secret") else { return XCTFail() }
        }
    }

    func testOnlyLauncherIsPublic() {
        let get = { (path: String) in PhoneHTTP.parse(Data("GET \(path) HTTP/1.1\r\nHost: 127.0.0.1:7842\r\n\r\n".utf8), token: "secret") }
        guard case .page = get("/"), case .reject = get("/api") else { return XCTFail() }
    }

    @MainActor
    func testLauncherIncludesFinder() async throws {
        let desktop = PhoneDesktop()
        let reply = try await desktop.handle(PhoneRequest(token: "secret", action: "list"))
        let data = try XCTUnwrap(JSONSerialization.jsonObject(with: reply.body) as? [String: Any])
        let apps = try XCTUnwrap(data["apps"] as? [[String: Any]])
        XCTAssertTrue(apps.contains { ($0["id"] as? String)?.hasSuffix("/Finder.app") == true })
        XCTAssertEqual(Set(apps.compactMap { $0["id"] as? String }).count, apps.count)
    }

    @MainActor
    func testStaleSessionAndUnknownAppRejected() async {
        let desktop = PhoneDesktop()
        for action in ["open", "tap", "frame", "home", "type"] {
            do {
                _ = try await desktop.handle(PhoneRequest(token: "secret", action: action, app: "/tmp/unknown.app", lease: "old"))
                XCTFail("Accepted \(action)")
            } catch { XCTAssertTrue(error is CLIError) }
        }
    }
}
