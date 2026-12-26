import Foundation

@main struct HelperTests {
    static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let fixture = root.appendingPathComponent("helper.py")
        let script = #"""
            #!/usr/bin/python3
            import sys,json,time,os
            text=sys.stdin.buffer.read().decode()
            if text in sys.argv: sys.exit(6)
            if text=='hang after closing output':
             os.close(1)
             time.sleep(20)
            elif text=='closed output deleted':
             sys.stdout.write('{'*1100000)
            elif text=='invalid exit code':
             print('[{"lints":[{"kind":"typo","span":{"char_start":0,"char_end":3},"message":"x","suggestions":["Replace with: “the”"],"matched_text":"teh"}]}]')
             sys.exit(3)
            else:
             sys.stderr.write('diagnostics '*40000)
             print(' '*250000+'[{"lints":[{"kind":"typo","span":{"char_start":0,"char_end":3},"message":"x","suggestions":["Replace with: “the”"],"matched_text":"teh"}]}]')
             sys.exit(1)
            """#
        try script.write(to: fixture, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fixture.path)
        let dict = root.appendingPathComponent("fixture-dict.txt")
        try "keep dictionary".write(to: dict, atomically: true, encoding: .utf8)
        let h = HarperCorrectionService(executableURL: fixture, dictionaryURL: dict)
        func run(_ s: String) async -> [HarperCorrection] {
            await withCheckedContinuation { c in h.check(s) { c.resume(returning: $0) } }
        }
        var n = 0
        func check(_ ok: Bool, _ what: String) {
            print(ok ? "PASS" : "FAIL", what)
            if !ok { exit(1) }
            n += 1
        }
        let result = await run("private words supplied literally")
        check(
            result.count == 1 && result[0].matchedText == "teh",
            "stdin-only literal text; 250KB stdout and verbose stderr drained")
        check(await run("invalid exit code").isEmpty, "genuine helper failure cannot provide corrections")
        check(await run("closed output deleted").isEmpty, "oversized helper reply refused without applying")
        check(
            try String(contentsOf: dict, encoding: .utf8) == "keep dictionary",
            "existing private dictionary not overwritten")
        let t = ProcessInfo.processInfo.systemUptime
        let child = Task { await run("hang after closing output") }
        try await Task.sleep(nanoseconds: 150_000_000)
        h.cancel()
        check(
            await child.value.isEmpty && ProcessInfo.processInfo.systemUptime - t < 2,
            "cancel stopped synthetic hung child")
        let start = ProcessInfo.processInfo.systemUptime
        check(
            await run("hang after closing output").isEmpty && ProcessInfo.processInfo.systemUptime - start < 6,
            "closed-output hung child bounded by deadline")
        if CommandLine.arguments.count > 2 {
            let actual = HarperCorrectionService(
                executableURL: URL(fileURLWithPath: CommandLine.arguments[2]), dictionaryURL: dict)
            let x: [HarperCorrection] = await withCheckedContinuation { c in
                actual.check("👩🏽‍💻 e\u{301} I could of done this.") { c.resume(returning: $0) }
            }
            check(
                x.contains {
                    $0.characterRange == 10..<18 && $0.matchedText == "could of"
                        && $0.replacement == "could have"
                }, "exact bundled Harper stdin scalar offsets verified")
        }
        print("Helper checks:", n)
    }
}
