#!/usr/bin/env bash
# Runs every headless test suite. Exit code is non-zero if any check fails.
set -u
cd "$(dirname "$0")"
GODOT="${GODOT:-godot}"
status=0
for suite in tests/*_test.gd; do
  echo "== $suite"
  out=$("$GODOT" --headless --path . -s "$suite" 2>&1)
  echo "$out" | grep -E '^  (ok|FAIL)|PASS|FAIL \(|SCRIPT ERROR' | grep -E 'FAIL|PASS|SCRIPT ERROR'
  echo "$out" | grep -q 'PASS (0 failures)' || { status=1; echo "$out" | grep -E '^  FAIL|SCRIPT ERROR'; }
done
exit $status
