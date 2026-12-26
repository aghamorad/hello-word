#!/bin/bash
# Compare two source trees with the same compiler, 4x24 requests, text, delay,
# offscreen controller, and inert audio. Includes completed background work.
set -euo pipefail
cd "$(dirname "$0")/../.."
d=$(mktemp -d)
trap 'rm -rf -- "$d"' EXIT
base="${1:-9e4c16dc4e8ca3de9d17e3a2be538b3eae71c64d}"
git archive "$base" Sources/HelloWord | tar -xf - -C "$d"
for label in base candidate; do
    s="Sources/HelloWord"; [[ "$label" != base ]] || s="$d/Sources/HelloWord"
    home="$d/test-home-$label"; mkdir "$home"
    cat "$s/MainViewController.swift" > "$d/Controller.swift"
    cat >> "$d/Controller.swift" <<'SWIFT'
extension MainViewController {
    func wordCountBenchRequest() { updateWordCount() }
    var wordCountBenchResult: String { countLabel.stringValue }
}
SWIFT
    extra=(); [[ ! -f "$s/EditorDocumentIO.swift" ]] || extra+=("$s/EditorDocumentIO.swift")
    swiftc -O -warnings-as-errors -parse-as-library "$d/Controller.swift" "$s"/{BackdropView,WritingTheme,Updates,FocusTextView,CorrectionEngine,HarperCorrectionService}.swift "${extra[@]+"${extra[@]}"}" Tests/EditorQA/{EngineStubs,CountBench}.swift -o "$d/probe-$label"
    for trial in 1 2; do
        printf '%s trial %s: ' "$label" "$trial"
        CFFIXED_USER_HOME="$home" HOME="$home" "$d/probe-$label"
    done
done
