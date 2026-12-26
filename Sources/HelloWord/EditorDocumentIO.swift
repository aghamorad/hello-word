import CryptoKit
import Foundation

/// One file identity per editor session. Serialize autosave and explicit saves;
/// never silently replace an externally modified, removed, or substituted file.
final class EditorDocumentIO {
    let url: URL
    private enum Version: Equatable {
        case absent
        case existing(Data, UInt64)
    }
    private var version: Version
    private let queue = DispatchQueue(label: "HelloWord.DocumentIO", qos: .userInitiated)
    private let lock = NSLock()
    private var valid = true
    init(url: URL, openedBytes: Data? = nil) throws {
        self.url = url
        if let bytes = openedBytes {
            let actual = try Self.observed(url)
            guard case .existing(let digest, _) = actual, digest == Self.hash(bytes) else {
                throw Self.conflict()
            }
            version = actual
        } else {
            version = try Self.observed(url)
        }
    }
    private static func hash(_ bytes: Data) -> Data { Data(SHA256.hash(data: bytes)) }
    private static func conflict() -> NSError {
        NSError(
            domain: "HelloWord.Document", code: 1,
            userInfo: [
                NSLocalizedDescriptionKey:
                    "The file changed outside Hello, Word. Your edits are still here. Use Save As to keep a separate copy."
            ])
    }
    private static func observed(_ url: URL) throws -> Version {
        do {
            let a = try FileManager.default.attributesOfItem(atPath: url.path)
            guard a[.type] as? FileAttributeType == .typeRegular, let id = a[.systemFileNumber] as? NSNumber
            else { throw conflict() }
            return .existing(hash(try Data(contentsOf: url)), id.uint64Value)
        } catch let e as NSError
            where e.domain == NSCocoaErrorDomain
            && (e.code == NSFileNoSuchFileError || e.code == NSFileReadNoSuchFileError)
        { return .absent }
    }
    func invalidate() {
        lock.lock()
        valid = false
        lock.unlock()
    }
    private func writeLocked(_ bytes: Data) throws {
        lock.lock()
        let allowed = valid
        lock.unlock()
        guard allowed else { throw CocoaError(.userCancelled) }
        var e: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &e) { target in
            result = Result {
                guard try Self.observed(target) == version else { throw Self.conflict() }
                if version == .absent {
                    try bytes.write(to: target, options: .withoutOverwriting)
                } else {
                    try bytes.write(to: target, options: .atomic)
                }
                let attr = try FileManager.default.attributesOfItem(atPath: target.path)
                guard let id = attr[.systemFileNumber] as? NSNumber else { throw Self.conflict() }
                version = .existing(Self.hash(bytes), id.uint64Value)
            }
        }
        if let e { throw e }
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        try result.get()
    }
    func write(_ bytes: Data) throws { try queue.sync { try writeLocked(bytes) } }
    func autosave(_ bytes: Data, completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async {
            let r = Result { try self.writeLocked(bytes) }
            DispatchQueue.main.async { completion(r) }
        }
    }
}

/// One paused edit burst yields one count; scans execute on a serial queue and
/// a superseded result can never replace the count for a different document.
final class EditorWordCount {
    private let worker = DispatchQueue(label: "HelloWord.WordCount", qos: .utility)
    private var generation = 0
    private var work: DispatchWorkItem?
    private var running = false
    private var ready: (() -> Void)?
    func cancel() {
        generation &+= 1
        work?.cancel()
        work = nil
        ready = nil
    }
    func schedule(snapshot: @escaping () -> String, deliver: @escaping (Int) -> Void) {
        cancel()
        let id = generation
        let request: () -> Void = { [weak self] in
            guard let self, self.generation == id else { return }
            self.running = true
            let text = snapshot()
            self.worker.async {
                let value = Self.count(text)
                DispatchQueue.main.async {
                    self.running = false
                    if self.generation == id { deliver(value) }
                    let next = self.ready
                    self.ready = nil
                    next?()
                }
            }
        }
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.generation == id else { return }
            if self.running { self.ready = request } else { request() }
        }
        work = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: item)
    }
    static func count(_ text: String) -> Int {
        var count = 0
        var inWord = false
        for c in text {
            let word = !c.isWhitespace && !c.isNewline
            if word && !inWord { count += 1 }
            inWord = word
        }
        return count
    }
}
