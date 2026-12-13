import Foundation

struct CLIError: Error {
    let message: String
    init(_ m: String) { message = m }
}

@discardableResult
func shell(_ path: String, _ args: [String], input: String? = nil) throws -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let out = Pipe(), err = Pipe()
    p.standardOutput = out
    p.standardError = err
    if let input {
        let inp = Pipe()
        p.standardInput = inp
        try p.run()
        inp.fileHandleForWriting.write(input.data(using: .utf8)!)
        try inp.fileHandleForWriting.close()
    } else {
        try p.run()
    }
    let o = out.fileHandleForReading.readDataToEndOfFile()
    let e = err.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    if p.terminationStatus != 0 {
        let msg = String(data: e, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        throw CLIError(msg.isEmpty ? "\(path) exited with \(p.terminationStatus)" : msg)
    }
    return String(data: o, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
}

@discardableResult
func osa(_ script: String) throws -> String {
    try shell("/usr/bin/osascript", ["-e", script])
}

func stdinIsTTY() -> Bool { isatty(STDIN_FILENO) != 0 }
