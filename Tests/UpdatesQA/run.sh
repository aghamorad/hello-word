#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
d=$(mktemp -d)
trap 'rm -rf -- "$d"' EXIT
swiftc -parse-as-library -warnings-as-errors Sources/HelloWord/Updates.swift Tests/UpdatesQA/UpdateChecks.swift -o "$d/updates"
"$d/updates"
# The shipping menu references all editor features. Substitute its menu builder
# only so the actual launch/open/quit routing can be tested without any UI.
python3 - "$d/Delegate.swift" <<'PY'
from pathlib import Path
import sys
raw=Path("Sources/HelloWord/AppDelegate.swift").read_text()
assert raw.count("    private func buildMainMenu(target: MainViewController) {")==1
Path(sys.argv[1]).write_text(raw.split("    private func buildMainMenu(target: MainViewController) {")[0]+"    private func buildMainMenu(target: MainViewController) {}\n}\n")
PY
swiftc -parse-as-library -warnings-as-errors "$d/Delegate.swift" Tests/UpdatesQA/LifecycleChecks.swift -o "$d/lifecycle"
"$d/lifecycle"
