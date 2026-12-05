#!/bin/bash
# Builds and runs the reason eval on a Mac with Apple Intelligence (macOS 26, Xcode 26).
#   scripts/eval/run.sh new [samples file] [runs per sample] [only first N samples]
set -euo pipefail
which="${1:-new}"
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
samples="${2:-$here/samples.json}"
out="${OKIE_EVAL_OUT:-$here/out}"
name="$which-$(basename "$samples" .json)"
mkdir -p "$out"
brain="$root/AskOkie/OkieBrain.swift"
rules="$root/Shared/Rules.swift"
xcrun --sdk macosx swiftc -O -target "$(uname -m)-apple-macos26.0" -o "$out/okie-eval-$which" \
  "$brain" "$rules" "$here/Stubs.swift" "$here/Common.swift" "$here/$which/main.swift"
"$out/okie-eval-$which" "$samples" "$out/$name-results.json" "${3:-5}" ${4:+"$4"} | tee "$out/$name-summary.txt"
