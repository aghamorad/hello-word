import AppKit
import AVFoundation

protocol WorldAudioPlaying: AnyObject {
    var volume: Float { get set }
    var numberOfLoops: Int { get set }
    func prepareToPlay() -> Bool
    func play() -> Bool
    func stop()
}
extension AVAudioPlayer: WorldAudioPlaying {}

@MainActor
final class MusicLibrary {
    var isEnabled = false {
        didSet { if oldValue != isEnabled { refreshPlayback() } }
    }
    var volume: Float = 0.24 {
        didSet { if volume != oldValue { player?.volume = volume } }
    }
    private(set) var currentTheme: ThemeID = .calm
    private(set) var currentTrackName: String?
    var onPlaybackResult: ((String?) -> Void)?

    private var player: WorldAudioPlaying?
    private var revision: UInt64 = 0
    private let queue: OperationQueue = {
        let q = OperationQueue(); q.name = "HelloWord local track preparation"
        q.maxConcurrentOperationCount = 1; q.qualityOfService = .userInitiated
        return q
    }()
    private nonisolated static let supportedExtensions: Set<String> = ["mp3","m4a","aac","wav","aif","aiff","caf"]
    private let libraryRoot: URL?
    private let makePlayer: (URL) throws -> WorldAudioPlaying
    private let revealFolder: (URL) -> Bool

    init(libraryRoot: URL? = nil,
         makePlayer: @escaping (URL) throws -> WorldAudioPlaying = { try AVAudioPlayer(contentsOf: $0) },
         revealFolder: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
        self.libraryRoot = libraryRoot
        self.makePlayer = makePlayer
        self.revealFolder = revealFolder
        // Music is off by default. Launch must not enumerate or create a user media library.
    }

    var rootURL: URL {
        if let libraryRoot { return libraryRoot }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Hello, Word/Music", isDirectory: true)
    }

    func folder(for theme: ThemeID) -> URL {
        rootURL.appendingPathComponent(theme.rawValue, isDirectory: true)
    }

    func activate(_ theme: ThemeID) {
        guard currentTheme != theme else { return }
        currentTheme = theme
        refreshPlayback()
    }

    func openCurrentThemeFolder(completion: @escaping (Bool) -> Void) {
        let root = rootURL, theme = currentTheme
        let folder = root.appendingPathComponent(theme.rawValue, isDirectory: true)
        let reveal = revealFolder
        DispatchQueue.global(qos:.userInitiated).async {
            do {
                for id in ThemeID.allCases {
                    try FileManager.default.createDirectory(at: root.appendingPathComponent(id.rawValue, isDirectory:true),
                                                            withIntermediateDirectories:true)
                }
                DispatchQueue.main.async { completion(reveal(folder)) }
            } catch { DispatchQueue.main.async { completion(false) } }
        }
    }

    // One-pass selection avoids materializing and sorting every directory entry.
    // Read regular files only: a nested "song.wav" folder is not a playable track.
    nonisolated static func firstTrack(in directory: URL, cancelled: () -> Bool) -> URL? {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey]
        guard let directoryValues = try? directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              directoryValues.isDirectory == true, directoryValues.isSymbolicLink != true else { return nil }
        guard let files = FileManager.default.enumerator(at:directory, includingPropertiesForKeys:keys,
                options:[.skipsHiddenFiles,.skipsSubdirectoryDescendants,.skipsPackageDescendants]) else { return nil }
        var best: URL?
        for case let file as URL in files {
            if cancelled() { return nil }
            guard supportedExtensions.contains(file.pathExtension.lowercased()),
                  let values = try? file.resourceValues(forKeys:Set(keys)),
                  values.isRegularFile == true, values.isSymbolicLink != true else { continue }
            if let current = best {
                let name = file.lastPathComponent, previous = current.lastPathComponent
                let order = name.localizedStandardCompare(previous)
                if order == .orderedAscending || (order == .orderedSame && name < previous) { best = file }
            } else { best = file }
        }
        return best
    }

    private func refreshPlayback() {
        revision &+= 1
        let request = revision
        queue.cancelAllOperations()
        player?.stop()
        player = nil
        currentTrackName = nil
        guard isEnabled else { return }

        let directory = folder(for: currentTheme)
        let factory = makePlayer
        let job = BlockOperation()
        job.addExecutionBlock { [weak self, weak job] in
            guard job?.isCancelled == false else { return }
            let track = Self.firstTrack(in:directory, cancelled:{ job?.isCancelled != false })
            var prepared: WorldAudioPlaying?
            if job?.isCancelled == false, let track,
               FileManager.default.fileExists(atPath:track.path), let audio = try? factory(track) {
                audio.numberOfLoops = -1
                if audio.prepareToPlay() { prepared = audio }
            }
            guard job?.isCancelled == false else { return }
            let ready = prepared
            DispatchQueue.main.async { [weak self] in
                guard let self, self.revision == request, self.isEnabled else { return }
                if let ready {
                    ready.volume = self.volume
                    if ready.play() { self.player = ready; self.currentTrackName = track?.deletingPathExtension().lastPathComponent }
                }
                if self.currentTrackName == nil { self.isEnabled = false }
                self.onPlaybackResult?(self.currentTrackName)
            }
        }
        queue.addOperation(job)
    }
}
