"""Private, read-only package verification plus disposable no-overwrite guards. No app is run."""
import hashlib,os,plistlib,subprocess,sys,tempfile
from pathlib import Path
src=Path(__file__).resolve().parents[2]
def run(*a,**kw): return subprocess.run(a,check=True,capture_output=True,**kw).stdout
def git(*a):return run("git","-C",str(src),*a)
count=0
def check(ok,label):
    global count
    if not ok: raise AssertionError(label)
    print("PASS",label);count+=1
with tempfile.TemporaryDirectory() as tmp:
    tmp=Path(tmp).resolve()
    app=tmp/"Hello, Word.app";app.mkdir();marker=app/"marker";marker.write_bytes(b"old")
    proc=subprocess.run(["zsh",src/"Scripts/build-app.sh","arm64","--out-dir",tmp],capture_output=True)
    check(proc.returncode!=0 and marker.read_bytes()==b"old","occupied output refuses before compilation")
    marker.unlink();app.rmdir();app.symlink_to(tmp/"missing",target_is_directory=True)
    proc=subprocess.run(["zsh",src/"Scripts/build-app.sh","--out-dir",tmp],capture_output=True)
    check(proc.returncode!=0 and app.is_symlink() and app.readlink()==tmp/"missing","dangling destination remains untouched")
    proc=subprocess.run(["zsh",src/"Scripts/build-app.sh","x86_64","--out-dir",tmp],capture_output=True)
    check(proc.returncode!=0,"refuses unsupported architecture")
    proc=subprocess.run(["zsh",src/"Scripts/build-app.sh","arm64","--out-dir","relative"],capture_output=True)
    check(proc.returncode!=0,"refuses ambiguous relative destination")
# Synthetic minimum repository, containing only marker bytes. No external
# content, credentials, actual music or program is generated or executed here.
with tempfile.TemporaryDirectory() as tmp:
    repo=Path(tmp).resolve()/"fixture";repo.mkdir()
    run("git","init","-q",repo);run("git","-C",repo,"config","user.name","QA")
    run("git","-C",repo,"config","user.email","qa@invalid.example")
    for rel in ["Sources/HelloWord/main.swift","Resources/Info.plist","Resources/AppIcon.icns","Resources/Harper/LICENSE.txt","Resources/Typing Sounds/TYPEWRITER_LICENSE.txt","Resources/Harper/harper-cli-aarch64-apple-darwin.tar.gz","Resources/Placeholder Music/calm.m4a","Resources/Typing Sounds/typewriter/return-1.wav","Resources/World Art/Still.png"]:
        path=repo/rel;path.parent.mkdir(parents=True,exist_ok=True);path.write_bytes(b"synthetic path fixture")
    script=repo/"Scripts/build-app.sh";script.parent.mkdir();script.write_bytes((src/"Scripts/build-app.sh").read_bytes())
    run("git","-C",repo,"add","--",".");run("git","-C",repo,"-c","commit.gpgsign=false","commit","-qm","isolated synthetic fixture")
    out=repo/"fresh"
    result=subprocess.run(["zsh",script,"--out-dir",out],capture_output=True)
    check(result.returncode!=0 and b"fingerprint mismatch" in result.stderr and not list(out.iterdir()),"helper checksum mismatch publishes nothing")
    (repo/"Resources/Info.plist").write_bytes(b"changed after review")
    result=subprocess.run(["zsh",script,"--out-dir",out],capture_output=True)
    check(result.returncode!=0 and b"Commit reviewed" in result.stderr and not list(out.iterdir()),"dirty product inputs cannot masquerade as committed package")
if len(sys.argv)>1:
    app=Path(sys.argv[1]).resolve();p=plistlib.loads((app/"Contents/Info.plist").read_bytes());head=git("rev-parse","HEAD").decode().strip();tree=git("rev-parse","HEAD^{tree}").decode().strip()
    check(p["HelloWordBuildCommit"]==head and p["HelloWordSourceTree"]==tree,"exact Git commit and tree")
    check(p["CFBundleIdentifier"]=="com.morad.helloword" and p["CFBundleExecutable"]=="HelloWord","native bundle identity")
    check(run("/usr/bin/lipo","-archs",app/"Contents/MacOS/HelloWord").strip()==b"arm64","Apple silicon executable")
    run("/usr/bin/codesign","--verify","--strict","--deep",app);check(True,"strict nested bundle signature")
    base=app/"Contents/Resources"
    source={
       "AppIcon.icns":"Resources/AppIcon.icns","Harper LICENSE.txt":"Resources/Harper/LICENSE.txt",
       "Typewriter Sound License.txt":"Resources/Typing Sounds/TYPEWRITER_LICENSE.txt"}
    tracked=[os.fsdecode(f) for f in git("ls-tree","-r","-z","--name-only",head,"--","Resources").split(b"\0") if f]
    for prefix,suffix in [("Placeholder Music",".m4a"),("Typing Sounds/typewriter",".wav"),("World Art",".png")]:
        for f in tracked:
            if Path(f).parent==Path("Resources")/prefix and Path(f).suffix==suffix:source[str(Path(f).relative_to("Resources"))]=f
    actual={str(f.relative_to(base)) for f in base.rglob("*") if f.is_file()};check(actual==set(source)|{"Helpers/harper-cli"},"bundle includes exactly expected assets, no stray files")
    for dest,name in source.items():check((base/dest).read_bytes()==git("show",head+":"+name),"matches committed "+dest)
    # codesign --deep can alter the helper's signature; archive identity was already
    # verified at build time. Check this delivered binary's architecture/signature.
    helper=base/"Helpers/harper-cli"
    check(os.access(helper,os.X_OK) and run("/usr/bin/lipo","-archs",helper).strip()==b"arm64","Harper helper present, executable, arm64")
    run("/usr/bin/codesign","--verify","--strict",helper);check(True,"delivered helper signature verifies")
print(f"{count}/{count} package checks passed")
