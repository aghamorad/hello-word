import AppKit
import CryptoKit
import Darwin

// This host has no production app delegate or visible window. The runner replaces
// NSSound.play with a no-op, and MusicLibrary's user root with a disposable path.
enum TypingKey: Hashable { case character, space, returnKey, delete }

func footprint() -> (Double, Double) {
    var info = task_vm_info_data_t()
    var n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let ok = withUnsafeMutablePointer(to: &info) { p in
        p.withMemoryRebound(to: integer_t.self, capacity: Int(n)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n)
        }
    }
    precondition(ok == KERN_SUCCESS)
    return (Double(info.phys_footprint)/1048576, Double(info.ledger_phys_footprint_peak)/1048576)
}
func cpu() -> Double {
    var u = rusage()
    getrusage(RUSAGE_SELF,&u)
    return [u.ru_utime,u.ru_stime].reduce(0) { $0 + Double($1.tv_sec) + Double($1.tv_usec)/1e6 }
}
func elapsed(_ f: () -> Void) -> Double {
    let start = ProcessInfo.processInfo.systemUptime
    f()
    return (ProcessInfo.processInfo.systemUptime-start)*1000
}
@main enum RenderProbe {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["HW_QA_MUSIC_ROOT"]!)
        precondition(FileManager.default.fileExists(atPath:Bundle.main.resourceURL!.appendingPathComponent("World Art/Still.png").path))
        print("initial MiB",footprint())
        let before = ProcessInfo.processInfo.systemUptime
#if PREPARES_ASYNC
        let typing = TypingAudioController(output:{ _ in })
#else
        let typing = TypingAudioController()
#endif
        print("typing init ms", (ProcessInfo.processInfo.systemUptime-before)*1000, "MiB",footprint())
#if PREPARES_ASYNC
        let music = MusicLibrary(libraryRoot:root, makePlayer:{ _ in fatalError("no actual audio") })
#else
        let music = MusicLibrary()
#endif
        let created = FileManager.default.fileExists(atPath:root.path)
        print("idle music directory created", created)
        typing.isEnabled = true // explicit opt-in; fixture does not play audio
        print("first silent character ms",elapsed { typing.play(.character) })
        let hot = elapsed { for _ in 0..<1000 {typing.play(.character)} }
        print("1000 simulated character calls ms",hot)
        let backdrop = BackdropView(frame: NSRect(x:0,y:0,width:720,height:540))
        let formats:[ThemeID] = [.calm,.typewriter,.library,.hell,.liquidGlass,.dos,.mac1999,.system95,.spaceAge,.cyberdeck]
        for id in formats {
            autoreleasepool {
                backdrop.theme = .theme(id)
#if PREPARES_ASYNC
                let deadline = Date(timeIntervalSinceNow: 3)
                while !backdrop.isWorldArtReady && Date() < deadline {
                    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.001))
                }
                precondition(backdrop.isWorldArtReady, "art did not settle")
#endif
                let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:720,pixelsHigh:540,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)!
                backdrop.draw(backdrop.bounds)
                NSGraphicsContext.restoreGraphicsState()
                let bytes = Data(bytes:rep.bitmapData!,count:rep.bytesPerRow*rep.pixelsHigh)
                let digest = SHA256.hash(data:bytes).map { String(format:"%02x",$0) }.joined()
                print("render", id.rawValue, digest)
            }
        }
        let stable = WritingTheme.theme(.calm); backdrop.theme = stable; backdrop.needsDisplay = false
        let equal = elapsed { for _ in 0..<1000 {backdrop.theme = stable} }
        print("1000 unchanged theme assignments ms",equal,"invalidated",backdrop.needsDisplay)
        print("after themes MiB",footprint())
        let start = ProcessInfo.processInfo.systemUptime, used = cpu()
        RunLoop.current.run(until: Date(timeIntervalSinceNow:5.1))
        let dt = ProcessInfo.processInfo.systemUptime-start
        print("settled/peak MiB",footprint(),"idle seconds",dt,"CPU %",(cpu()-used)/dt*100)
        withExtendedLifetime((typing,music,backdrop)) {}
    }
}
