import Darwin
import Foundation

struct HarperCorrection {
    let characterRange: Range<Int>
    let replacement: String
    let matchedText: String
    let message: String
}

final class HarperCorrectionService {
    private struct Report: Decodable {
        let lints: [Lint]
    }

    private struct Lint: Decodable {
        struct Span: Decodable {
            let charStart: Int
            let charEnd: Int

            enum CodingKeys: String, CodingKey {
                case charStart = "char_start"
                case charEnd = "char_end"
            }
        }

        let kind: String
        let span: Span
        let message: String
        let suggestions: [String]
        let matchedText: String

        enum CodingKeys: String, CodingKey {
            case kind, span, message, suggestions
            case matchedText = "matched_text"
        }
    }

    private let executableURL: URL
    private let dictionaryURL: URL
    let isAvailable: Bool
    private let queue = DispatchQueue(label: "HelloWord.Harper", qos: .userInitiated)
    private let lock = NSLock()
    private var generation = UUID()
    private var active: Process?
    init(executableURL: URL? = nil, dictionaryURL: URL? = nil) {
        self.executableURL =
            executableURL
            ?? (Bundle.main.resourceURL ?? URL(fileURLWithPath: "/missing")).appendingPathComponent(
                "Helpers/harper-cli")
        self.dictionaryURL =
            dictionaryURL
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Hello, Word/harper-dictionary.txt")
        self.isAvailable = FileManager.default.isExecutableFile(atPath: self.executableURL.path)
    }
    func cancel() {
        lock.lock()
        generation = UUID()
        let p = active
        if let p, p.isRunning { p.terminate() }
        lock.unlock()
    }
    private func current(_ id: UUID) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return id == generation
    }
    func check(_ text: String, completion: @escaping ([HarperCorrection]) -> Void) {
        cancel()
        guard isAvailable, text.count >= 3, text.utf8.count <= 8192 else {
            completion([])
            return
        }
        lock.lock()
        let id = generation
        lock.unlock()
        queue.async {
            guard self.current(id) else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            let corrections = self.run(text, id: id)
            DispatchQueue.main.async { completion(self.current(id) ? corrections : []) }
        }
    }

    private func run(_ text: String, id: UUID) -> [HarperCorrection] {
        let fm = FileManager.default
        do {
            try fm.createDirectory(
                at: dictionaryURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Exclusive create: never race an existing dictionary back to zero bytes.
            if !fm.fileExists(atPath: dictionaryURL.path) {
                try Data().write(to: dictionaryURL, options: .withoutOverwriting)
            }
        } catch { return [] }
        let p = Process()
        let input = Pipe()
        let output = Pipe()
        p.executableURL = executableURL
        p.arguments = ["lint", "--format", "json", "--quiet", "--user-dict-path", dictionaryURL.path]
        p.standardInput = input
        p.standardOutput = output
        p.standardError = FileHandle.nullDevice
        // Harper accepts either text OR a file as an argument. stdin makes
        // document text unambiguously literal and keeps writing out of ps argv.
        do { try p.run() } catch { return [] }
        lock.lock()
        active = p
        let stillCurrent = generation == id
        lock.unlock()
        defer {
            lock.lock()
            active = nil
            lock.unlock()
        }
        let fd = output.fileHandleForReading.fileDescriptor
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        let deadline = ProcessInfo.processInfo.systemUptime + 4.0
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        var okay = stillCurrent
        var eof = false
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        if okay {
            do { try input.fileHandleForWriting.write(contentsOf: Data(text.utf8)) } catch { okay = false }
        }
        try? input.fileHandleForWriting.close()
        while okay && !eof {
            if !current(id) || ProcessInfo.processInfo.systemUptime >= deadline {
                okay = false
                break
            }
            var event = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let signalled = poll(&event, 1, 50)
            if signalled < 0 && errno != EINTR {
                okay = false
                break
            }
            if signalled <= 0 { continue }
            let n = read(fd, &buffer, buffer.count)
            if n == 0 {
                eof = true
            } else if n > 0 {
                guard data.count + n <= 1_048_576 else {
                    okay = false
                    break
                }
                data.append(buffer, count: n)
            } else if errno != EAGAIN && errno != EINTR {
                okay = false
            }
        }
        // EOF is not proof of child exit. Keep even a child that closes stdout
        // then hangs within the same wall-time budget.
        while okay && p.isRunning {
            if !current(id) || ProcessInfo.processInfo.systemUptime >= deadline {
                okay = false
                break
            }
            Thread.sleep(forTimeInterval: 0.005)
        }
        if !okay && p.isRunning { _ = kill(p.processIdentifier, SIGKILL) }
        p.waitUntilExit()
        guard okay, p.terminationReason == .exit, [0, 1].contains(p.terminationStatus),
            let reports = try? JSONDecoder().decode([Report].self, from: data)
        else { return [] }
        return reports.flatMap(\.lints).compactMap(safeCorrection(from:))
    }

    private func safeCorrection(from lint: Lint) -> HarperCorrection? {
        guard lint.suggestions.count == 1,
            let replacement = replacementText(from: lint.suggestions[0]),
            !replacement.isEmpty,
            replacement != lint.matchedText,
            replacement.count <= max(80, lint.matchedText.count * 3),
            lint.span.charStart >= 0,
            lint.span.charEnd > lint.span.charStart
        else {
            return nil
        }
        return HarperCorrection(
            characterRange: lint.span.charStart..<lint.span.charEnd,
            replacement: replacement,
            matchedText: lint.matchedText,
            message: lint.message
        )
    }

    private func replacementText(from suggestion: String) -> String? {
        let prefixes = ["Replace with: “", "Replace with: \""]
        for prefix in prefixes where suggestion.hasPrefix(prefix) {
            let suffix: Character = prefix.hasSuffix("“") ? "”" : "\""
            guard suggestion.last == suffix else { continue }
            return String(suggestion.dropFirst(prefix.count).dropLast())
        }
        return nil
    }
}
