#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
d=$(mktemp -d)
trap 'rm -rf -- "$d"' EXIT
swiftc -parse-as-library -warnings-as-errors Sources/HelloWord/Updates.swift Tests/UpdatesQA/UpdateChecks.swift -o "$d/updates"
"$d/updates"
