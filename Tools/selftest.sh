#!/bin/zsh
# Run the self-test (or --snapshot) against build.noindex/Caffeinate.app, in the background, without
# stealing focus — then unregister that copy from Launch Services so Spotlight only ever lists /Applications.
#   Tools/selftest.sh [out-dir]            → report.txt + PNGs, exits non-zero on FAIL
#   Tools/selftest.sh --snapshot [out-dir]
set -uo pipefail
cd "$(dirname "$0")/.."
MODE=--selftest
[[ "${1:-}" == "--snapshot" ]] && { MODE=--snapshot; shift; }
OUT=${1:-$TMPDIR/caffeinate-selftest}
LSR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
APP=$PWD/build.noindex/Caffeinate.app
rm -rf "$OUT"
open -g -n -W "$APP" --args $MODE "$OUT"
$LSR -u "$APP" 2>/dev/null
if [[ $MODE == --selftest ]]; then
  grep -E "FAIL|RESULT" "$OUT/report.txt"
  grep -q "RESULT: PASS" "$OUT/report.txt"
fi
