#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
d="$(mktemp -d)"; trap 'rm -rf -- "$d"' EXIT
mkdir "$d/Home"
swiftc -parse-as-library -O -warnings-as-errors -target arm64-apple-macos13.0 Sources/HelloWord/{WritingTheme,BackdropView,TypingAudioController,MusicLibrary}.swift Tests/RenderQA/LifecycleChecks.swift -o "$d/Checks"
HOME="$d/Home" CFFIXED_USER_HOME="$d/Home" "$d/Checks"
python3 Tests/RenderQA/run-probe.py
