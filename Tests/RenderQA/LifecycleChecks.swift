import AppKit
import Darwin

// Pure enums as in FocusTextView; that class is deliberately not launched in this test.
enum TypingKey: Hashable { case character, space, returnKey, delete }

final class Counter {
    private let lock = NSLock()
    private var storage: [String:Int] = [:]
    func inc(_ k:String) { lock.lock(); defer {lock.unlock()}; storage[k,default:0] += 1 }
    func get(_ k:String) -> Int { lock.lock(); defer {lock.unlock()}; return storage[k,default:0] }
}
final class FakeAudio: WorldAudioPlaying {
    var volume: Float = 0, numberOfLoops = 0
    let events:Counter, label:String, prepareOK:Bool, playOK:Bool
    init(_ events: Counter, _ label:String, _ prepareOK:Bool=true, _ playOK:Bool=true) {
        self.events=events; self.label=label;self.prepareOK=prepareOK; self.playOK=playOK
    }
    func prepareToPlay() -> Bool { events.inc(label+"-prepare"); events.inc(Thread.isMainThread ? "wrong-prepare":"worker-prepare");return prepareOK }
    func play() -> Bool { events.inc(label+"-play");events.inc(Thread.isMainThread ? "main-play":"wrong-play");return playOK }
    func stop() {events.inc(label+"-stop")}
}
@main enum LifecycleChecks {
    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        var passes=0, fails=0
        func ck(_ a:Bool,_ s:String){if a {passes+=1;print("PASS",s)}else{fails+=1;print("FAIL",s)}}
        func wait(_ done:()->Bool, seconds:TimeInterval=2)->Bool {
            let end=Date(timeIntervalSinceNow:seconds)
            while !done(), Date()<end { RunLoop.current.run(until: Date(timeIntervalSinceNow:0.002)) }
            return done()
        }
        let tmp=URL(fileURLWithPath:NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:tmp,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:tmp)}
        let musicRoot=tmp.appendingPathComponent("UserMusic"), resourceRoot=tmp.appendingPathComponent("Resources")
        let events=Counter()
        var revealed:URL?
        let lib=MusicLibrary(libraryRoot:musicRoot,makePlayer:{u in
            events.inc("make"); return FakeAudio(events,u.lastPathComponent)
        },revealFolder:{url in revealed=url;return false})
        lib.activate(.typewriter);lib.activate(.calm)
        ck(events.get("make")==0 && !FileManager.default.fileExists(atPath:musicRoot.path),"disabled theme changes never open or create user media")
        var openReceipt:Bool?
        lib.openCurrentThemeFolder {openReceipt=$0}
        ck(wait {openReceipt != nil} && openReceipt==false,"Finder refusal is visible")
        ck(revealed==lib.folder(for:.calm),"folder action selects clicked world")
        ck(ThemeID.allCases.allSatisfy{FileManager.default.fileExists(atPath:lib.folder(for:$0).path)},"explicit folder action creates all documented world folders")
        let dir=lib.folder(for:.calm)
        func file(_ path:String, _ d:URL) throws { try Data([0]).write(to:d.appendingPathComponent(path)) }
        for f in ["02 Local.m4a","10 Local.mp3","z.txt",".0 hidden.wav"] {try file(f,dir)}
        let invalid=dir.appendingPathComponent("00 Folder.wav",isDirectory:true)
        try FileManager.default.createDirectory(at:invalid,withIntermediateDirectories:true)
        try file("01 nested.mp3",invalid)
        try FileManager.default.createSymbolicLink(at:dir.appendingPathComponent("00 shortcut.mp3"), withDestinationURL:dir.appendingPathComponent("10 Local.mp3"))
        ck(MusicLibrary.firstTrack(in:dir,cancelled:{false})?.lastPathComponent=="02 Local.m4a","regular supported track wins, no hidden/nested/directory entries")
        ck(MusicLibrary.firstTrack(in:dir,cancelled:{true})==nil,"cancelled selection stops")
        var callbacks=0
        lib.onPlaybackResult={_ in callbacks+=1}
        lib.isEnabled=true
        ck(wait {callbacks==1} && lib.currentTrackName=="02 Local","confirmed fake playback named")
        ck(events.get("make")==1 && events.get("worker-prepare")==1 && events.get("main-play")==1,"prepare off-main; play only on UI owner")
        lib.activate(.calm);lib.isEnabled=true
        ck(events.get("make")==1 && events.get("02 Local.m4a-stop")==0,"unchanged theme/enable state does not interrupt track")
        lib.isEnabled=false
        ck(lib.currentTrackName==nil && events.get("02 Local.m4a-stop")==1,"disable stops playing owner once")
        lib.activate(.library);lib.isEnabled=true
        ck(wait {callbacks==2} && lib.currentTrackName==nil && !lib.isEnabled,"missing track disables the music control")
        let fallback=resourceRoot.appendingPathComponent("Placeholder Music")
        try FileManager.default.createDirectory(at:fallback,withIntermediateDirectories:true)
        try file("library.m4a",fallback)
        lib.isEnabled=false;lib.isEnabled=true
        ck(wait{callbacks==3} && lib.currentTrackName==nil && !lib.isEnabled,"bundled fallback is never used even if a fixture exists")
        let libraryFolder=lib.folder(for:.library)
        try file("library.m4a",libraryFolder)
        lib.isEnabled=true
        ck(wait{callbacks==4} && lib.currentTrackName=="library","user-authorized folder can play with mocked local player")
        lib.isEnabled=false

        let gate=DispatchSemaphore(value:0), entered=Counter()
        let raced=MusicLibrary(libraryRoot:musicRoot,makePlayer:{u in
            if u.lastPathComponent=="02 Local.m4a" {entered.inc("entered");_ = gate.wait(timeout:.now()+2)}
            return FakeAudio(events,"raced-"+u.lastPathComponent)
        })
        var results=0;raced.onPlaybackResult={ _ in results+=1 }
        raced.isEnabled=true;ck(wait{entered.get("entered")==1},"old track preparation began")
        raced.activate(.library)
        gate.signal()
        ck(wait{results==1} && raced.currentTrackName=="library" && events.get("raced-02 Local.m4a-play")==0,"superseded track cannot play or publish")
        raced.isEnabled=false
        let bad=MusicLibrary(libraryRoot:musicRoot,makePlayer:{_ in FakeAudio(events,"bad",true,false)})
        var rejected=false;bad.onPlaybackResult={rejected = $0==nil };bad.isEnabled=true
        ck(wait{rejected} && bad.currentTrackName==nil && !bad.isEnabled,"play rejection never reported as playing")
        bad.isEnabled=false
        let badPrep=MusicLibrary(libraryRoot:musicRoot,makePlayer:{_ in FakeAudio(events,"badprep",false)})
        var prepRejected=false;badPrep.onPlaybackResult={prepRejected = $0==nil };badPrep.isEnabled=true
        ck(wait{prepRejected} && !badPrep.isEnabled && events.get("badprep-play")==0,"prepare failure never played")
        var sent:[ObjectIdentifier]=[]
        let typing=TypingAudioController(output:{sent.append(ObjectIdentifier($0))})
        ck(!typing.isEnabled,"typing effects are off on fresh launch");typing.play(.character)
        ck(sent.isEmpty,"disabled typing emits nothing")
        typing.isEnabled=true
        for _ in 0..<6 { typing.play(.character) }
        ck(sent.count==6 && Set(sent.prefix(5)).count==5 && sent[0]==sent[5],"five exact active variants rotate as before")
        typing.profile = .typewriter; typing.play(.returnKey)
        ck(sent.count==7,"typewriter return routes through quiet test sink")
        let artEvents=Counter(), artGate=DispatchSemaphore(value:0)
        let v=BackdropView(frame:NSRect(x:0,y:0,width:400,height:300),artLoader:{name in
            artEvents.inc(name); if Thread.isMainThread {artEvents.inc("wrong-thread")}
            if name=="Still" { _=artGate.wait(timeout:.now()+2) }; return nil
        })
        ck(wait{artEvents.get("Still")==1},"initial artwork load started")
        v.theme = .theme(.hell);artGate.signal()
        ck(wait{v.isWorldArtReady} && v.theme.id == .hell && artEvents.get("Hell")==1 && artEvents.get("wrong-thread")==0,"only latest world accepts completion; loading off-main")
        for _ in 0..<100 { v.theme = .theme(.hell) }
        ck(artEvents.get("Hell")==1 && v.isWorldArtReady,"missing art negatively cached across unchanged theme assignments")
        v.theme = .theme(.dos)
        ck(v.isWorldArtReady,"procedural world needs no file load")
        if fails>0 {exit(1)};print("Verified",passes,"quiet lifecycle checks.")
    }
}
