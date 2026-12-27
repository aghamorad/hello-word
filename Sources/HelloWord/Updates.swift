import AppKit

// Advisory only: never download, install, replace, or quit for an update.
struct ReleaseNotice: Decodable, Equatable {
    let tag_name: String
    let html_url: String
    let draft: Bool
    let prerelease: Bool

    static let api = URL(string: "https://api.github.com/repos/aghamorad/hello-word/releases/latest")!
    static let pagePrefix = "https://github.com/aghamorad/hello-word/releases/tag/"

    static func numbers(_ value: String) -> [Int]? {
        let bytes = value.utf8
        guard !bytes.isEmpty, bytes.count <= 40 else { return nil }
        let bare = (value.hasPrefix("v") || value.hasPrefix("V")) ? value.dropFirst() : value[...]
        let parts = bare.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(parts.count) else { return nil }
        var result: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.utf8.count <= 9,
                  part.count == 1 || part.first != "0",
                  part.utf8.allSatisfy({ (48...57).contains($0) }), let n = Int(part) else { return nil }
            result.append(n)
        }
        return result
    }

    var verified: (String, URL)? {
        guard !draft, !prerelease, Self.numbers(tag_name) != nil,
              html_url == Self.pagePrefix + tag_name, let link = URL(string: Self.pagePrefix + tag_name) else { return nil }
        let bare = (tag_name.hasPrefix("v") || tag_name.hasPrefix("V")) ? String(tag_name.dropFirst()) : tag_name
        return (bare, link)
    }
}

// One ephemeral request, no redirect, no shared cookies/cache/credential store.
// A release response is metadata, not an asset download. Limit actual received
// bytes as well as a declared length, including chunked/dishonest responses.
final class ReleaseHTTP: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let limit = 1_048_576
    private var data = Data()
    private var failure: Error?
    private var completion: ((Result<ReleaseNotice, Error>) -> Void)?

    static func fetch(configuration: URLSessionConfiguration = .ephemeral) async throws -> ReleaseNotice {
        let c = configuration
        c.urlCache = nil; c.httpCookieStorage = nil; c.urlCredentialStorage = nil
        c.httpShouldSetCookies = false; c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 9; c.timeoutIntervalForResource = 10
        let delegate = ReleaseHTTP()
        return try await withCheckedThrowingContinuation { continuation in
            delegate.completion = { continuation.resume(with: $0) }
            // URLSession invokes delegate callbacks on its private serial queue.
            let session = URLSession(configuration: c, delegate: delegate, delegateQueue: nil)
            var request = URLRequest(url: ReleaseNotice.api)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            session.dataTask(with: request).resume()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse, http.url == ReleaseNotice.api, http.statusCode == 200,
              response.expectedContentLength <= Int64(Self.limit) else {
            failure = URLError(.badServerResponse); completionHandler(.cancel); return
        }
        completionHandler(.allow)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        guard failure == nil else { return }
        guard chunk.count <= Self.limit - data.count else {
            failure = URLError(.dataLengthExceedsMaximum); dataTask.cancel(); return
        }
        data.append(chunk)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        defer { completion = nil; session.finishTasksAndInvalidate() }
        if let error = failure ?? error { completion?(.failure(error)); return }
        completion?(Result { try JSONDecoder().decode(ReleaseNotice.self, from: data) })
    }
}

@MainActor
final class UpdateChecker {
    enum State: Equatable { case idle, checking, current, stale, unknown }
    static let repository = "aghamorad/hello-word"
    private(set) var state: State = .idle
    private(set) var latest: String?
    private(set) var releaseURL: URL?
    var onChange: (() -> Void)?
    private let load: () async throws -> ReleaseNotice
    private let opener: (URL) -> Void
    let version: String?
    init(version: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
         load: @escaping () async throws -> ReleaseNotice = { try await ReleaseHTTP.fetch() },
         opener: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) }) {
        self.version = version.flatMap { ReleaseNotice.numbers($0) == nil ? nil : $0 }
        self.load = load; self.opener = opener
    }
    var hasUpdate: Bool { state == .stale }
    var stamp: String {
        guard let version else { return "HELLO, WORD" }
        if let latest, hasUpdate { return "v\(latest) IS OUT" }
        return "v\(version)"
    }
    func check() {
        guard state != .checking else { return }
        latest = nil; releaseURL = nil
        guard let version else { state = .unknown; onChange?(); return }
        state = .checking; onChange?()
        let fetch = load
        Task { [weak self] in
            do {
                guard let (number, url) = try await fetch().verified else { throw URLError(.cannotParseResponse) }
                guard let self else { return }
                self.latest = number; self.releaseURL = url
                self.state = Self.isNewer(number, than: version) ? .stale : .current
            } catch { self?.state = .unknown }
            self?.onChange?()
        }
    }
    func openRelease() {
        guard hasUpdate, let url = releaseURL else { return }
        opener(url)
    }
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard let a = ReleaseNotice.numbers(candidate), let b = ReleaseNotice.numbers(current) else { return false }
        for i in 0..<max(a.count,b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

// MARK: - The card

/// Reached only by clicking the stamp or choosing "Check for Updates…", and
/// never opened on its own: a card that threw itself over the room on launch
/// would be the app interrupting a sentence to talk about itself.
@MainActor
final class UpdateCardController: NSViewController {
    private let updates: UpdateChecker

    private let titleLabel = NSTextField(labelWithString: "UPDATES")
    private let captionLabel = NSTextField(labelWithString: "Version")
    private let versionLabel = NSTextField(labelWithString: "")
    private let sentenceLabel = NSTextField(wrappingLabelWithString: "")
    private let primaryButton = NSButton()
    private let closeButton = NSButton()

    private static let width: CGFloat = 470
    private static let inset: CGFloat = 18

    init(updates: UpdateChecker) {
        self.updates = updates
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let root = NSVisualEffectView()
        root.material = .hudWindow
        root.blendingMode = .behindWindow
        root.state = .active
        root.wantsLayer = true

        titleLabel.font = .systemFont(ofSize: 10, weight: .bold)
        titleLabel.textColor = .secondaryLabelColor

        captionLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        captionLabel.alignment = .right
        captionLabel.setContentHuggingPriority(.required, for: .horizontal)

        versionLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)

        sentenceLabel.font = .systemFont(ofSize: 12)
        sentenceLabel.textColor = .secondaryLabelColor
        sentenceLabel.preferredMaxLayoutWidth = Self.width - Self.inset * 2

        primaryButton.bezelStyle = .rounded
        primaryButton.target = self
        primaryButton.action = #selector(primaryTapped(_:))
        primaryButton.keyEquivalent = "\r"

        closeButton.title = "Close"
        closeButton.bezelStyle = .rounded
        closeButton.target = self
        closeButton.action = #selector(closeTapped(_:))
        closeButton.keyEquivalent = "\u{1b}"

        let versionRow = NSStackView(views: [captionLabel, versionLabel])
        versionRow.orientation = .horizontal
        versionRow.alignment = .firstBaseline

        let buttonRow = NSStackView(views: [primaryButton, closeButton])
        buttonRow.orientation = .horizontal
        buttonRow.alignment = .centerY
        buttonRow.spacing = 10

        let stack = NSStackView(views: [titleLabel, versionRow, sentenceLabel, buttonRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: Self.inset, left: Self.inset, bottom: Self.inset, right: Self.inset)
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        let content = Self.width - Self.inset * 2
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            stack.topAnchor.constraint(equalTo: root.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            root.widthAnchor.constraint(equalToConstant: Self.width),
            captionLabel.widthAnchor.constraint(equalToConstant: 62),
            sentenceLabel.widthAnchor.constraint(equalToConstant: content),
            buttonRow.widthAnchor.constraint(equalToConstant: content)
        ])

        view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        refresh()
    }

    /// Reads the checker's current answer. Called on appearance and again by the
    /// editor whenever the answer changes, so a card left open while a check
    /// lands is never showing yesterday's sentence.
    func refresh() {
        versionLabel.stringValue = updates.version.map { "v\($0)" } ?? "unknown"
        sentenceLabel.stringValue = sentence

        if updates.hasUpdate {
            primaryButton.title = "Get v\(updates.latest ?? "")"
            primaryButton.isEnabled = true
        } else {
            switch updates.state {
            case .checking:
                primaryButton.title = "Checking…"
                primaryButton.isEnabled = false
            case .unknown:
                primaryButton.title = "Try again"
                primaryButton.isEnabled = true
            default:
                primaryButton.title = "Check for updates"
                primaryButton.isEnabled = true
            }
        }
    }

    /// What the check found, said plainly. An unanswered check is never dressed
    /// up as good news: "could not reach it" is its own sentence, and the room
    /// runs the same either way.
    private var sentence: String {
        switch updates.state {
        case .idle:
            return "Hello, Word has not asked yet. Checking reaches GitHub once; nothing is downloaded and nothing is installed."
        case .checking:
            return "Asking GitHub which release is newest…"
        case .current:
            return "You’re running the latest release or a newer build."
        case .stale:
            return "A newer release is out — v\(updates.latest ?? ""). You are running v\(updates.version ?? "unknown")."
        case .unknown:
            return "Could not verify the latest release. You can keep writing and try again later."
        }
    }

    @objc private func primaryTapped(_ sender: Any?) {
        if updates.hasUpdate {
            updates.openRelease()
        } else {
            updates.check()
        }
    }

    @objc private func closeTapped(_ sender: Any?) {
        dismiss(self)
    }
}
