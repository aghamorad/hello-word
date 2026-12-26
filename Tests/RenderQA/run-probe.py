"""Instrument only a disposable copy: no sound playback, real user files or foreground windows."""
from pathlib import Path
import tempfile,subprocess,shutil,os,sys,plistlib
test=Path(__file__).resolve().parent
src=Path(sys.argv[1]).resolve() if len(sys.argv)>1 else test.parents[1]
with tempfile.TemporaryDirectory(prefix="hello-render-probe-") as directory:
    tmp=Path(directory); app=tmp/"RenderProbe.app/Contents"; exe=app/"MacOS/RenderProbe"
    exe.parent.mkdir(parents=True)
    (app/"Info.plist").write_bytes(plistlib.dumps({"CFBundleIdentifier":"org.example.HelloWordRenderQA","CFBundlePackageType":"APPL","CFBundleExecutable":"RenderProbe","CFBundleVersion":"1","CFBundleName":"RenderProbe"}))
    assets=app/"Resources"; assets.mkdir()
    shutil.copytree(src/"Resources/World Art",assets/"World Art")
    shutil.copytree(src/"Resources/Typing Sounds",assets/"Typing Sounds")
    # App uses Bundle.main for its own bundled images and recorded key SOUND EFFECTS only.
    old=src/"Sources/HelloWord"; files=[]
    candidate="isWorldArtReady" in (old/"BackdropView.swift").read_text()
    for name in ["WritingTheme","BackdropView","TypingAudioController","MusicLibrary"]:
        code=(old/(name+".swift")).read_text()
        if not candidate and name=="TypingAudioController":
            assert "sound.play()" in code; code=code.replace("sound.play()","_ = sound // silent QA sink")
        if not candidate and name=="MusicLibrary":
            a=code.index("    var rootURL: URL {"); b=code.index("\n    }",a)
            code=code[:a]+'''    var rootURL: URL {
        URL(fileURLWithPath: ProcessInfo.processInfo.environment["HW_QA_MUSIC_ROOT"]!)'''+code[b:]
        dest=tmp/(name+".swift");dest.write_text(code);files.append(dest)
    flags=["-D","PREPARES_ASYNC"] if candidate else []
    subprocess.run(["swiftc","-parse-as-library","-warnings-as-errors","-O","-target","arm64-apple-macos13.0",*flags,*files,test/"RenderProbe.swift","-o",exe],check=True)
    for i in range(int(os.environ.get("HW_QA_RUNS","1"))):
        home=tmp/f"Home{i}"; home.mkdir()
        env=dict(os.environ,HW_QA_MUSIC_ROOT=str(tmp/f"TEST-MUSIC{i}"),CFFIXED_USER_HOME=str(home),HOME=str(home))
        subprocess.run([exe],env=env,check=True)
