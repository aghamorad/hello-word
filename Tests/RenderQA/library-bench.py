"""Matched disposable 2,000-entry selection; prepare/play are quiet receipts, not audio."""
from pathlib import Path
import tempfile,subprocess,sys,os
test=Path(__file__).resolve().parent
src=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else test.parents[1]
src=src/"Sources/HelloWord"
with tempfile.TemporaryDirectory(prefix="hello-library-") as raw:
    t=Path(raw); (t/"Home").mkdir()
    old=(src/"MusicLibrary.swift").read_text();candidate="protocol WorldAudioPlaying" in old
    if not candidate:
        a=old.index("    var rootURL: URL {");b=old.index("\n    }",a)
        old=old[:a]+'''    var rootURL: URL {
        URL(fileURLWithPath: ProcessInfo.processInfo.environment["HW_LIBRARY_ROOT"]!)'''+old[b:]
        old=old.replace("private var player: AVAudioPlayer?","private var player: SilentPlayer?").replace("try AVAudioPlayer(contentsOf: track)","SilentPlayer(contentsOf: track)")
        # Nonthrowing fake would leave catch unreachable, so retain throwable initializer.
        old=old.replace("let audio = SilentPlayer(contentsOf: track)","let audio = try SilentPlayer(contentsOf: track)")
    (t/"MusicLibrary.swift").write_text(old)
    (t/"Probe.swift").write_text('''import Foundation
import AppKit
final class SilentPlayer {
    var volume:Float=0,numberOfLoops=0
    var delegate:AnyObject?
    init(contentsOf url:URL) throws { Probe.count += 1; Probe.onMain = Thread.isMainThread }
    @discardableResult func prepareToPlay()->Bool { true }
    @discardableResult func play()->Bool { false }
    func stop(){}
}
#if CANDIDATE
extension SilentPlayer: WorldAudioPlaying {}
#endif
@main enum Probe {
    static var count=0, onMain=false
    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let root=URL(fileURLWithPath:ProcessInfo.processInfo.environment["HW_LIBRARY_ROOT"]!)
#if CANDIDATE
        let lib=MusicLibrary(libraryRoot:root,resourceRoot:nil,makePlayer:{try SilentPlayer(contentsOf:$0)})
        var received=0;lib.onPlaybackResult={_ in received+=1}
#else
        let lib=MusicLibrary()
#endif
        let dir=root.appendingPathComponent("calm")
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        for i in stride(from:2000,to:0,by:-1) { try Data([0]).write(to:dir.appendingPathComponent("Local \\(i).wav")) }
        let start=ProcessInfo.processInfo.systemUptime
        lib.isEnabled=true
        print("selection UI-call ms",(ProcessInfo.processInfo.systemUptime-start)*1000)
#if CANDIDATE
        let end=Date(timeIntervalSinceNow:10)
        while received==0,Date()<end { RunLoop.current.run(until:Date(timeIntervalSinceNow:0.001)) }
        precondition(received==1)
#endif
        print("selection total ms",(ProcessInfo.processInfo.systemUptime-start)*1000,"prepare on main",onMain,"play rejection reported playing",lib.currentTrackName != nil)
        lib.activate(.calm);lib.activate(.calm)
        print("initial + 2 identical activations player constructions",count)
    }
}
''')
    flags=["-D","CANDIDATE"] if candidate else []
    subprocess.run(["swiftc","-parse-as-library","-O",*flags,src/"WritingTheme.swift",t/"MusicLibrary.swift",t/"Probe.swift","-o",t/"probe"],check=True)
    env=dict(os.environ,HOME=str(t/"Home"),CFFIXED_USER_HOME=str(t/"Home"),HW_LIBRARY_ROOT=str(t/"Synthetic Music"))
    subprocess.run([t/"probe"],env=env,check=True)
