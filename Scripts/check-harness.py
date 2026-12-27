#!/usr/bin/env python3
"""Offline structural checks; actual native/runtime acceptance is separate."""
from pathlib import Path
import hashlib
import plistlib
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
RES = ROOT / "Resources"
SRC = ROOT / "Sources" / "HelloWord"
passed = 0
failed = 0

def check(ok, label):
    global passed, failed
    print(("PASS " if ok else "FAIL ") + label)
    if ok:
        passed += 1
    else:
        failed += 1

meta = plistlib.loads((RES / "Info.plist").read_bytes())
version = meta.get("CFBundleShortVersionString", "")
check(meta.get("CFBundleIdentifier") == "com.morad.helloword", "bundle identity")
check(bool(re.fullmatch(r"[0-9]+(?:\.[0-9]+)+", version)), "numeric bundle version")
check(meta.get("CFBundleExecutable") == "HelloWord", "executable identity")
check("v" + version in (ROOT / "README.md").read_text(), "documented preview version")
check("## " + version in (ROOT / "CHANGELOG.md").read_text(), "changelog version")
check(meta.get("LSMinimumSystemVersion") == "13.0", "macOS 13 minimum")
check((RES / "AppIcon.icns").is_file(), "native icon")
check(not any(p.suffix.lower() in {".m4a",".wav",".mp3",".aif",".aiff",".caf",".aac",".mid",".midi"} for p in RES.rglob("*")), "no bundled audio")
check(not (ROOT / "Tools" / "generate_placeholder_music.py").exists(), "no bundled music generator")
check("var isEnabled = false" in (SRC / "TypingAudioController.swift").read_text(), "typing effects default off")
check("var isEnabled = false" in (SRC / "MusicLibrary.swift").read_text(), "music defaults off")
check("Placeholder Music" not in (SRC / "MusicLibrary.swift").read_text(), "no bundled music fallback")
for name in ["Hell.png", "Midnight Library.png", "Still.png", "Typewriter.png"]:
    check((RES / "World Art" / name).is_file(), "existing artwork " + name)
archive = RES / "Harper" / "harper-cli-aarch64-apple-darwin.tar.gz"
check(hashlib.sha256(archive.read_bytes()).hexdigest() == "218d9f2003425b334ee9c3dc2f17196761deb4fa8864b24f261cd95d61dcef3f", "reviewed bundled Harper input digest")
check((RES / "Harper" / "LICENSE.txt").is_file(), "Harper license")
check((RES / "Typing Sounds" / "TYPEWRITER_LICENSE.txt").is_file(), "typewriter attribution")
check(not any("isMovableByWindowBackground = true" in x.read_text() for x in SRC.glob("*.swift")), "no full-window drag-region churn")
check("NSApp" in (SRC / "AppDelegate.swift").read_text(), "native application delegate")
print(f"{passed} passed; {failed} failed")
sys.exit(bool(failed))
