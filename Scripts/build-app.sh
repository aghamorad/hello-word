#!/bin/zsh
# Private same-volume staging. Do not remove/replace a previous candidate.
set -euo pipefail
umask 077
PROJECT_ROOT="${0:A:h:h}"
ARCHITECTURE=arm64
if [[ "${1:-}" == arm64 ]]; then shift; fi
if (( $# > 0 )); then
    [[ $# == 2 && "$1" == "--out-dir" && "$2" == /* ]] || {
        print -u2 "Usage: build-app.sh [arm64] [--out-dir /absolute/output-directory]"; exit 2
    }
    OUT_DIR="$2"
else
    OUT_DIR="$PROJECT_ROOT/dist/arm64"
fi
mkdir -p "$OUT_DIR"
OUT_DIR="${OUT_DIR:A}"
DEST="$OUT_DIR/Hello, Word.app"
[[ ! -e "$DEST" && ! -L "$DEST" ]] || { print -u2 "Output exists; choose a fresh directory. Nothing was replaced."; exit 1; }
STAGE=$(mktemp -d "$OUT_DIR/.hello-word-build.XXXXXX")
trap '[[ -d "$STAGE" ]] && /bin/rm -rf -- "$STAGE"' EXIT
APP="$STAGE/Hello, Word.app"
RES="$APP/Contents/Resources"
mkdir -p "$APP/Contents/MacOS" "$RES/Helpers"
# Bind every compiled or bundled byte to the reviewed immutable Git tree.
# Refuse dirty tracked product inputs rather than stamping them as an older build.
git -C "$PROJECT_ROOT" diff --quiet HEAD -- Sources/HelloWord Resources Scripts/build-app.sh || {
    print -u2 "Commit reviewed app/build inputs before packaging."; exit 1
}
COMMIT=$(git -C "$PROJECT_ROOT" rev-parse --verify HEAD)
TREE=$(git -C "$PROJECT_ROOT" rev-parse --verify "$COMMIT^{tree}")
ARCHIVE="$STAGE/harper.tar.gz"
python3 - "$PROJECT_ROOT" "$COMMIT" "$STAGE" "$RES" <<'PYFILES'
import os,subprocess,sys
from pathlib import Path
root,commit,stage,out=sys.argv[1:];stage,out=Path(stage),Path(out)
listing=subprocess.check_output(["git","-C",root,"ls-tree","-r","-z",commit,"--","Resources","Sources/HelloWord"])
paths={}
for row in listing.split(b"\0"):
    if not row:continue
    head,name=row.split(b"\t",1);mode,kind,oid=head.split()
    paths[os.fsdecode(name)]=(mode,kind,oid.decode("ascii"))
def copy(rel,target):
    if rel not in paths: raise SystemExit("Required input not present in the commit: "+rel)
    mode,kind,oid=paths[rel]
    if mode not in (b"100644",b"100755") or kind!=b"blob": raise SystemExit("Resource is not a regular Git blob: "+rel)
    target.parent.mkdir(parents=True,exist_ok=True)
    with target.open("xb") as f:subprocess.run(["git","-C",root,"cat-file","blob",oid],stdout=f,check=True)
singles={"Resources/Info.plist":out.parent/"Info.plist","Resources/AppIcon.icns":out/"AppIcon.icns","Resources/Harper/LICENSE.txt":out/"Harper LICENSE.txt","Resources/Typing Sounds/TYPEWRITER_LICENSE.txt":out/"Typewriter Sound License.txt","Resources/Harper/harper-cli-aarch64-apple-darwin.tar.gz":stage/"harper.tar.gz"}
for source,target in singles.items(): copy(source,target)
for prefix,suffix,dest in [("Resources/Placeholder Music",".m4a",out/"Placeholder Music"),("Resources/Typing Sounds/typewriter",".wav",out/"Typing Sounds/typewriter"),("Resources/World Art",".png",out/"World Art"),("Sources/HelloWord",".swift",stage/"sources")]:
    selected=sorted(path for path in paths if Path(path).parent==Path(prefix) and Path(path).suffix==suffix)
    if not selected:raise SystemExit("No tracked product inputs: "+prefix)
    for rel in selected: copy(rel,dest/Path(rel).name)
PYFILES
python3 - "$ARCHIVE" "$RES/Helpers/harper-cli" <<'PY'
import hashlib,shutil,sys,tarfile
from pathlib import Path
archive,out=map(Path,sys.argv[1:])
if archive.resolve()!=archive.absolute() or not archive.is_file(): raise SystemExit("Invalid helper input")
with archive.open("rb") as f:
    h=hashlib.sha256()
    for block in iter(lambda:f.read(1048576),b""):h.update(block)
    if h.hexdigest()!="218d9f2003425b334ee9c3dc2f17196761deb4fa8864b24f261cd95d61dcef3f":raise SystemExit("Harper archive fingerprint mismatch")
    f.seek(0)
    with tarfile.open(fileobj=f,mode="r:gz") as t:
        m=t.getmembers()
        if len(m)!=1 or m[0].name!="harper-cli" or not m[0].isfile(): raise SystemExit("Unexpected helper archive shape")
        with t.extractfile(m[0]) as src, out.open("xb") as dst: shutil.copyfileobj(src,dst)
out.chmod(0o755)
PY
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
/usr/libexec/PlistBuddy -c "Add :HelloWordBuildCommit string $COMMIT" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :HelloWordSourceTree string $TREE" "$APP/Contents/Info.plist"
/usr/bin/swiftc -sdk "$SDK_PATH" -module-cache-path "$STAGE/module-cache" -target arm64-apple-macosx13.0 -O \
    -framework AppKit -framework AVFoundation -framework CoreImage -framework UniformTypeIdentifiers \
    "$STAGE"/sources/*.swift -o "$APP/Contents/MacOS/HelloWord"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"
python3 - "$APP" "$DEST" <<'PY'
# Atomic, no-replace rename on the same APFS volume (RENAME_EXCL = 4).
import ctypes,os,sys
lib=ctypes.CDLL(None,use_errno=True)
if lib.renamex_np(os.fsencode(sys.argv[1]),os.fsencode(sys.argv[2]),4)!=0:
    n=ctypes.get_errno();raise OSError(n,os.strerror(n))
PY
print "Built $DEST ($COMMIT)"
