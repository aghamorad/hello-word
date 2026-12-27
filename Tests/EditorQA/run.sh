#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
d=$(mktemp -d)
trap 'rm -rf -- "$d"' EXIT
mkdir "$d/home" "$d/documents"
s=Sources/HelloWord
cat "$s/MainViewController.swift" Tests/EditorQA/ProbeExtension.txt > "$d/Controller.swift"
swiftc -O -warnings-as-errors -parse-as-library "$d/Controller.swift" "$s"/{BackdropView,WritingTheme,Updates,FocusTextView,CorrectionEngine,EditorDocumentIO,HarperCorrectionService}.swift Tests/EditorQA/{EngineStubs,EditorTests}.swift -o "$d/probe"
CFFIXED_USER_HOME="$d/home" HOME="$d/home" "$d/probe" "$d/documents"
archive="Resources/Harper/harper-cli-aarch64-apple-darwin.tar.gz"
[[ "$(shasum -a 256 "$archive" | awk '{print $1}')" == "218d9f2003425b334ee9c3dc2f17196761deb4fa8864b24f261cd95d61dcef3f" ]]
tar -xzf "$archive" -C "$d" harper-cli
swiftc -O -warnings-as-errors -parse-as-library "$s/HarperCorrectionService.swift" Tests/EditorQA/HarperTests.swift -o "$d/harper-tests"
CFFIXED_USER_HOME="$d/home" HOME="$d/home" "$d/harper-tests" "$d/documents" "$d/harper-cli"
