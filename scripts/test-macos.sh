#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$root/dist/module-cache"
swiftc -module-cache-path "$root/dist/module-cache" "$root/macos/VisualClassifier.swift" "$root/test/macos/VisualClassifierTests.swift" -o "$root/dist/visual-tests"
"$root/dist/visual-tests"
