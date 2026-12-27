import AppKit
import Darwin

@main struct EditorTests {
    @MainActor static func main() async throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        var successes = 0
        func check(_ ok: Bool, _ what: String) {
            print(ok ? "PASS" : "FAIL", what)
            if !ok { exit(1) }
            successes += 1
        }
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let a = root.appendingPathComponent("A.txt")
        let b = root.appendingPathComponent("B.rtf")
        try "original".write(to: a, atomically: true, encoding: .utf8)
        let note = URL(string: "helloword-footnote://note/3")!
        let rich = NSMutableAttributedString(string: "My 🖋 draft [3]\nمتن فارسی")
        rich.addAttribute(.link, value: note, range: (rich.string as NSString).range(of: "[3]"))
        let ps = NSMutableParagraphStyle()
        ps.alignment = .center
        ps.baseWritingDirection = .leftToRight
        rich.addAttribute(.paragraphStyle, value: ps, range: NSRange(location: 0, length: rich.length))
        let sourceRich = try rich.data(
            from: NSRange(location: 0, length: rich.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        try sourceRich.write(to: b)
        var answer: NSApplication.ModalResponse = .alertSecondButtonReturn
        var alerts = 0
        let c = MainViewController(presentAlert: { _ in
            alerts += 1
            return answer
        })
        check(c.openDocument(at: a) && c.textView.string == "original", "early Finder open retains bytes")
        c.textView.string = "unsaved A"
        c.probeDirtyNow()
        check(
            !c.openDocument(at: b) && c.probeURL == a && c.textView.string == "unsaved A",
            "cancel open preserves unsaved original")
        check(
            !c.probeSave(root) && c.probeURL == a && c.probeDirty,
            "failed Save As retains prior URL and unsaved state")
        let bad = root.appendingPathComponent("bad.txt")
        try Data([0xff, 0xff]).write(to: bad)
        check(
            !c.openDocument(at: bad) && c.probeDirty && c.textView.string == "unsaved A",
            "failed parse preserves prior draft")
        answer = .alertThirdButtonReturn
        check(c.openDocument(at: b), "open rich document after discard")
        check(c.textView.string == rich.string, "RTF multilingual import fidelity")
        let store = c.textView.textStorage!
        let linkRange = (store.string as NSString).range(of: "[3]")
        check(
            store.attribute(.link, at: linkRange.location, effectiveRange: nil) != nil,
            "rich hyperlink retained")
        check(
            (store.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.alignment
                == .center, "imported centered paragraph not restyled")
        c.textView.setSelectedRange(NSRange(location: 1, length: 0))
        c.probeLanguage()
        check(
            (store.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.alignment
                == .center, "automatic edit styling respects authored RTF indentation and alignment")
        try await Task.sleep(nanoseconds: 1_400_000_000)
        check(
            try Data(contentsOf: b) == sourceRich, "previous document autosave cannot rewrite newly opened RTF")
        check(
            try String(contentsOf: a, encoding: .utf8) == "original",
            "discarded edits not autosaved to original")
        let edited = "I could of called [1]."
        store.setAttributedString(NSAttributedString(string: edited))
        store.addAttribute(.link, value: note, range: (edited as NSString).range(of: "[1]"))
        c.probeSetMode(.wonderwriter)
        func fix(_ text: String, _ replacement: String, _ loc: Int, _ n: Int) -> HarperCorrection {
            HarperCorrection(
                characterRange: loc..<loc + n, replacement: replacement, matchedText: text, message: "fixture")
        }
        c.probeCorrection([fix("could of", "could have", 2, 8)], edited)
        check(store.string == "I could have called [1].", "contextual span corrected")
        check(
            store.attribute(
                .link, at: (store.string as NSString).range(of: "[1]").location, effectiveRange: nil) != nil,
            "unrelated link survives contextual change")
        let mixed = "👩🏽‍💻 e\u{301} I could of done this."
        store.setAttributedString(NSAttributedString(string: mixed))
        let i = mixed.unicodeScalars.distance(
            from: mixed.unicodeScalars.startIndex, to: mixed.range(of: "could of")!.lowerBound)
        c.probeCorrection([fix("wrong", "could have", i, 8)], mixed)
        check(store.string == mixed, "refuse stale/mismatched expected span")
        c.probeCorrection([fix("could of", "could have", i, 8)], mixed)
        check(
            store.string == mixed.replacingOccurrences(of: "could of", with: "could have"),
            "Harper scalar offsets after emoji and combining mark")
        store.setAttributedString(NSAttributedString(string: edited))
        store.addAttribute(.link, value: note, range: NSRange(location: 2, length: 8))
        c.probeCorrection([fix("could of", "could have", 2, 8)], edited)
        check(store.string == edited, "linked source text not rewritten")
        let prev = c.probeRequest
        c.probeSetMode(.off)
        check(prev != c.probeRequest, "mode change invalidates already running correction")
        c.probeCorrection([fix("could of", "could have", 2, 8)], edited)
        check(store.string == edited, "disabled mode refuses delayed results")
        store.setAttributedString(NSAttributedString(string: "Hello there.\n"))
        c.textView.setSelectedRange(NSRange(location: store.length, length: 0))
        c.setParagraphRightToLeft(nil)
        check(
            (c.textView.typingAttributes[.paragraphStyle] as? NSParagraphStyle)?.baseWritingDirection
                == .rightToLeft, "trailing empty paragraph direction without out-of-bounds crash")
        c.textView.setSelectedRange(NSRange(location: 0, length: 0))
        c.setParagraphRightToLeft(nil)
        c.probeLanguage()
        check(
            (store.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?
                .baseWritingDirection == .rightToLeft, "manual direction survives automatic style detection")
        let big = String(repeating: "Field notes متن synthetic words here.\n", count: 6000)
        store.setAttributedString(NSAttributedString(string: big))
        let t = ProcessInfo.processInfo.systemUptime
        for _ in 0..<24 { c.probeCountNow() }
        let scheduled = ProcessInfo.processInfo.systemUptime - t
        try await Task.sleep(nanoseconds: 450_000_000)
        print("METRIC 24 count requests (228000 UTF16) calling thread seconds:", scheduled)
        check(c.probeCount == "36000 words", "coalesced count eventually exact")
        for sample in ["", "\u{2003}a\u{00a0}ب\r\n🫠", "سلام\u{200c}ها \u{2028}سطر\nline"] {
            check(
                EditorWordCount.count(sample) == sample.split { $0.isWhitespace || $0.isNewline }.count,
                "word boundaries equal baseline")
        }
        let copy = root.appendingPathComponent("copy.txt")
        check(c.probeSave(copy), "explicit Save As succeeds")
        check(c.probeURL == copy && !c.probeDirty, "Save As adopts new target only after success")
        try "external change".write(to: copy, atomically: true, encoding: .utf8)
        c.textView.string = "private unsaved"
        c.probeDirtyNow()
        check(!c.probeSave(copy) && c.probeDirty, "external modification detected before explicit write")
        check(try String(contentsOf: copy, encoding: .utf8) == "external change", "external edits preserved")
        answer = .alertFirstButtonReturn
        check(!c.confirmTermination() && c.probeDirty, "failed save blocks quit")
        let long =
            (String(repeating: "early 🪴 ", count: 200) + String(repeating: "late 🦊 ", count: 200)) as NSString
        let r = MainViewController.correctionRange(in: long, cursor: 4)!
        check(
            r.location == 0 && r.length <= 1_232 && !long.substring(with: r).contains("late"),
            "bounded helper range follows cursor not distant tail")
        let storeURL = root.appendingPathComponent("first.txt")
        let ref = try EditorDocumentIO(url: storeURL)
        try "late arrival".write(to: storeURL, atomically: true, encoding: .utf8)
        var refused = false
        do { try ref.write(Data("do not write".utf8)) } catch { refused = true }
        check(
            refused && (try? String(contentsOf: storeURL, encoding: .utf8)) == "late arrival",
            "late new destination retained")
        let identityURL = root.appendingPathComponent("identity.txt")
        try Data("same".utf8).write(to: identityURL)
        let (oldFile, _) = try EditorDocumentIO.open(url: identityURL)
        try Data("same".utf8).write(to: identityURL, options: .atomic)
        var refusedIdentity = false
        do { try oldFile.write(Data("wrong file".utf8)) } catch { refusedIdentity = true }
        check(
            refusedIdentity && (try? String(contentsOf: identityURL, encoding: .utf8)) == "same",
            "same-content inode replacement cannot receive obsolete autosave")
        let symlink = root.appendingPathComponent("link.txt")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: identityURL)
        var refusedLink = false
        do { _ = try EditorDocumentIO.open(url: symlink) } catch { refusedLink = true }
        check(refusedLink, "reject a symlink rather than following an unexpected document")
        answer = .alertSecondButtonReturn
        check(!c.confirmTermination() && c.probeDirty, "cancel quit retains dirty writing")
        answer = .alertThirdButtonReturn
        check(c.confirmTermination(), "explicit discard allows termination")
        let n = alerts
        check(c.confirmTermination() && n == alerts, "close and subsequent quit prompt only once")
        let d = root.appendingPathComponent("Named.log")
        try "seed".write(to: d, atomically: true, encoding: .utf8)
        check(c.openDocument(at: d), "UTF-8 file supported independent of extension")
        c.textView.string = "pending"
        c.probeDirtyNow()
        c.textView.string = "newest 🪴"
        c.probeDirtyNow()
        for _ in 0..<160 where c.probeDirty { try await Task.sleep(nanoseconds: 25_000_000) }
        check(
            !c.probeDirty && (try? String(contentsOf: d, encoding: .utf8)) == "newest 🪴",
            "latest burst autosaves exact bytes and clears dirty on success")
        c.textView.string = "new same-file edit"
        c.probeDirtyNow()
        answer = .alertFirstButtonReturn
        check(
            c.openDocument(at: d) && c.textView.string == "new same-file edit"
                && (try? String(contentsOf: d, encoding: .utf8)) == "new same-file edit",
            "Finder reopen with Save cannot restore stale pre-dialog bytes")
        check(c.openDocument(at: b), "reopen source RTF")
        let richCopy = root.appendingPathComponent("roundtrip.rtf")
        check(c.probeSave(richCopy), "save rich copy")
        let saved = try NSAttributedString(
            url: richCopy, options: [.documentType: NSAttributedString.DocumentType.rtf],
            documentAttributes: nil)
        check(
            saved.string == rich.string
                && saved.attribute(.link, at: linkRange.location, effectiveRange: nil) != nil
                && (saved.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?
                    .alignment == .center,
            "RTF save preserves link text and authored paragraph style")
        for (lhs, rhs, ok) in [
            ("form", "from", false), ("سلام", "سلا", true), ("hello", "hullo", true), ("", "a", true),
            ("a", "", true), ("hey", "hey!", true), ("👩🏽‍💻e", "👩🏽‍💻a", true), ("abc", "axcd", false),
        ] {
            check(LocalCorrectionEngine.isWithinOneEdit(lhs, rhs) == ok, "one-edit spell threshold")
        }
        print("Editor checks:", successes)
    }
}
