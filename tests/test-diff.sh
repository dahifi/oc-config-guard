#!/usr/bin/env bash
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="${TEST_DIR}/.."
source "${PROJECT_DIR}/lib/validate.sh"
source "${PROJECT_DIR}/lib/diff.sh"

PASS=0
FAIL=0

assert_eq() {
  local desc="$1" expected="$2" actual="$3"
  if [[ "$expected" == "$actual" ]]; then
    echo "  ✅ ${desc}"
    ((PASS++)) || true
  else
    echo "  🔴 ${desc}: expected '${expected}', got '${actual}'"
    ((FAIL++)) || true
  fi
}

echo "=== Diff Tests ==="
echo ""

# Test 1: Diff identical files
echo "Test 1: Identical configs — no changes"
result=$(diff_configs "${TEST_DIR}/fixtures/valid-config.json" "${TEST_DIR}/fixtures/valid-config.json" "false" 2>/dev/null)
removed=$(echo "$result" | jq '.channels.removed | map(select(. != "")) | length')
assert_eq "No removed channels" "0" "$removed"

# Test 2: Diff valid vs invalid — detect added channel
echo "Test 2: Valid → Invalid — detect channel addition"
result=$(diff_configs "${TEST_DIR}/fixtures/valid-config.json" "${TEST_DIR}/fixtures/invalid-config.json" "true" 2>/dev/null)
added=$(echo "$result" | jq '.channels.added | map(select(. != "")) | length')
assert_eq "Detected added channel" "1" "$added"

# Test 3: Diff invalid vs valid — detect channel removal
echo "Test 3: Invalid → Valid — detect channel removal"
result=$(diff_configs "${TEST_DIR}/fixtures/invalid-config.json" "${TEST_DIR}/fixtures/valid-config.json" "true" 2>/dev/null)
removed=$(echo "$result" | jq '.channels.removed | map(select(. != "")) | length')
assert_eq "Detected removed channel" "1" "$removed"

# Test 4: Safety — block zero-channel config
echo "Test 4: Safety — block zero enabled channels"
TMPFILE=$(mktemp)
echo '{"channels":{"discord":{"guilds":{}}}}' > "$TMPFILE"
if diff_configs "${TEST_DIR}/fixtures/valid-config.json" "$TMPFILE" "false" 2>/dev/null; then
  echo "  🔴 Should have blocked zero-channel config"
  ((FAIL++)) || true
else
  echo "  ✅ Blocked zero-channel config"
  ((PASS++)) || true
fi
rm -f "$TMPFILE"

echo ""
echo "Results: ${PASS} passed, ${FAIL} failed"
[[ "$FAIL" -eq 0 ]]
