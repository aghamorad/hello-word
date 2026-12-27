import AppKit

// Recording doubles. No editor, file read, live window, network check, audio,
// installed app or user defaults. Exercise the exact delegate event methods.
@MainActor final class MainViewController {
    static var allowOpen=true, allowQuit=true, opens=[URL](), confirms=0
    func openDocument(at url:URL)->Bool { Self.opens.append(url);return Self.allowOpen }
    func confirmTermination()->Bool { Self.confirms+=1;return Self.allowQuit }
}
@MainActor final class MainWindowController {
    static var made=0, shown=0
    let editorController=MainViewController()
    var window:NSWindow? { nil }
    init(){Self.made+=1}
    func showWindow(_ sender: Any?){Self.shown+=1}
}
@MainActor final class QuietApp:NSApplication {
    var last:DelegateReply?
    override func reply(toOpenOrPrint reply:NSApplication.DelegateReply) {last=reply}
}
@main enum Lifecycle {
    @MainActor static func main() {
        let app=QuietApp();app.setActivationPolicy(.prohibited)
        let d=AppDelegate();var n=0
        func check(_ ok:Bool,_ why:String){ if !ok{print("FAIL",why);exit(1)};print("PASS",why);n+=1 }
        check(d.applicationShouldTerminate(app) == .terminateNow,"never-opened editor can quit")
        for paths in [[],["relative.md"],["/tmp/synthetic-a.pdf"],["/tmp/a.md","/tmp/b.md"]] {
            d.application(app,openFiles:paths)
            check(app.last == .failure && MainWindowController.made == 0,"invalid or multiple opens never prepare a window")
        }
        d.application(app,openFiles:["/tmp/synthetic-a.RTF"])
        check(app.last == .success && MainWindowController.made == 1 && MainWindowController.shown==1,"one supported file opened and acknowledged")
        MainViewController.allowOpen=false
        d.application(app,openFiles:["/tmp/synthetic-b.txt"])
        check(app.last == .failure && MainWindowController.made == 1 && MainWindowController.shown==1,"refusal preserves existing window and is not acknowledged")
        MainViewController.allowQuit=false
        check(d.applicationShouldTerminate(app) == .terminateCancel && MainViewController.confirms==1,"dirty editor can veto quit once")
        MainViewController.allowQuit=true
        check(d.applicationShouldTerminate(app) == .terminateNow && MainViewController.confirms==2,"successful save/discard allows quit")
        print("\(n)/\(n) document event routing checks passed")
    }
}
