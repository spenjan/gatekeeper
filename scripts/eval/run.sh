#!/bin/bash
# Builds and runs the reason eval on a Mac with Apple Intelligence (macOS 26, Xcode 26).
#   scripts/eval/run.sh [runs per sample] [only first N samples]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
out="${OKIE_EVAL_OUT:-$here/out}"
mkdir -p "$out"
xcrun --sdk macosx swiftc -O -target "$(uname -m)-apple-macos26.0" -o "$out/okie-eval" \
  "$root/Gatekeeper/Judge.swift" "$root/Shared/Rules.swift" "$here/Stubs.swift" "$here/main.swift"
"$out/okie-eval" "$here/samples.json" "$out/results.json" "${1:-5}" ${2:+"$2"} | tee "$out/summary.txt"
