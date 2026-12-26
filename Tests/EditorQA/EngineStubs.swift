import AppKit

// Never play audio, inspect the real music library, or issue update traffic.
final class TypingAudioController {
    var isEnabled = false
    var profile: TypingProfile = .soft
    func play(_ key: TypingKey) {}
}
final class MusicLibrary {
    var isEnabled = false
    var currentTrackName: String?
    var onPlaybackResult: ((String?) -> Void)?
    func activate(_ t: ThemeID) {}
    func openCurrentThemeFolder() {}
    func openCurrentThemeFolder(completion: @escaping (Bool) -> Void) { completion(false) }
}
