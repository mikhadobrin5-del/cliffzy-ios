#!/bin/bash
# test.sh <name> <simulator udid> <test target or class>...
# Runs tests that are already built, prints one line per test and what failed. A test that fails is
# run once more, so a slow simulator does not turn the build red.
set -u
name=$1; udid=$2; shift 2
only=(); for t in "$@"; do only+=("-only-testing:$t"); done
status=0
xcodebuild test-without-building \
  -project Cliffzy.xcodeproj \
  -scheme Cliffzy \
  -destination "id=$udid" \
  -derivedDataPath build \
  -parallel-testing-enabled NO \
  -retry-tests-on-failure -test-iterations 2 \
  "${only[@]}" \
  > "test-$name.log" 2>&1 || status=$?
grep -E "^LIVE|error:|Test Case .*(passed|failed|skipped)|Executed [0-9]+ test|Testing failed|\*\* .* \*\*" "test-$name.log" | awk '!seen[$0]++' | tail -150
if [ $status -ne 0 ]; then
  echo "--- What the tests did:"
  grep -E "^ *t = .*(Start Test|Tap|Swipe|Scroll|Waiting|idle|Synthesize)" "test-$name.log" | cut -c1-200 | tail -150
fi
exit $status
