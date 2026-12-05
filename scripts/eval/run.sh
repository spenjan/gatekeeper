#!/bin/bash
# Builds and runs the reason eval on a Mac with Apple Intelligence (macOS 26, Xcode 26).
#   scripts/eval/run.sh [new|old] [samples file] [runs per sample] [only first N samples]
# "old" measures the prompt from before reasons were sorted into kinds, for comparison.
set -euo pipefail
which="${1:-new}"
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
samples="${2:-$here/samples.json}"
out="${OKIE_EVAL_OUT:-$here/out}"
name="$which-$(basename "$samples" .json)"
mkdir -p "$out"
judge="$root/Gatekeeper/Judge.swift"
rules="$root/Shared/Rules.swift"
if [ "$which" = old ]; then
  ref=2d0d864d2ae0d9238dcf15ac5321914918ef4e33
  git -C "$root" cat-file -e "$ref" 2>/dev/null || git -C "$root" fetch -q --depth 1 origin "$ref"
  mkdir -p "$out/old-src"
  git -C "$root" show "$ref:Gatekeeper/Judge.swift" > "$out/old-src/Judge.swift"
  git -C "$root" show "$ref:Shared/Rules.swift" > "$out/old-src/Rules.swift"
  judge="$out/old-src/Judge.swift"; rules="$out/old-src/Rules.swift"
fi
xcrun --sdk macosx swiftc -O -target "$(uname -m)-apple-macos26.0" -o "$out/okie-eval-$which" \
  "$judge" "$rules" "$here/Stubs.swift" "$here/Common.swift" "$here/$which/main.swift"
"$out/okie-eval-$which" "$samples" "$out/$name-results.json" "${3:-5}" ${4:+"$4"} | tee "$out/$name-summary.txt"
