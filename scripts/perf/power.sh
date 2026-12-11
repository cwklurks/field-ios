#!/bin/bash
# Saving battery, before and after, on a simulator: PowerTour visits eight
# ticking tabs, then leaves them a minute, once not saving and once saving.
# While it waits, power.py reads the CPU time and idle wakeups of Field and
# its WebKit processes from the Mac. See docs/perf.md, "Saving battery".
#
#   scripts/perf/power.sh "Field-saver"
#
# The simulator has no energy gauge, so this is CPU time and wakeups, not
# joules; only a phone's Energy Log says that.
set -euo pipefail
cd "$(dirname "$0")/../.."

name=${1:?usage: power.sh <simulator name>}
udid=$(xcrun simctl list devices available -j | jq -r --arg d "$name" '[.devices[][] | select(.name == $d)][0].udid')
[ "$udid" != null ] || { echo "No simulator named $name." >&2; exit 1; }
xcrun simctl boot "$udid" 2>/dev/null || true

[ -d Field.xcodeproj ] || xcodegen generate --quiet
out=build/perf/power
mkdir -p "$out"
xcodebuild build-for-testing -project Field.xcodeproj -scheme FieldPerf \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath build/perf -quiet

for test in testIdleNotSaving testIdleSaving; do
    log="$out/$test.log"
    tsv="$out/$test.tsv"
    uv run --no-project python scripts/perf/power.py sample "$udid" "$tsv" &
    sampler=$!
    xcodebuild test-without-building -project Field.xcodeproj -scheme FieldPerf \
        -destination "platform=iOS Simulator,id=$udid" -derivedDataPath build/perf \
        -collect-test-diagnostics never -only-testing "FieldPerfTests/PowerTour/$test" >"$log" 2>&1 || true
    kill "$sampler" 2>/dev/null || true
    wait "$sampler" 2>/dev/null || true
    echo "== $test"
    uv run --no-project python scripts/perf/power.py report "$tsv" "$log"
done
