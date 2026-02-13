#!/usr/bin/env bash
set -euo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="${TEST_DIR}/.."
source "${PROJECT_DIR}/lib/validate.sh"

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

assert_gt() {
  local desc="$1" threshold="$2" actual="$3"
  if [[ "$actual" -gt "$threshold" ]]; then
    echo "  ✅ ${desc}"
    ((PASS++)) || true
  else
    echo "  🔴 ${desc}: expected > ${threshold}, got ${actual}"
    ((FAIL++)) || true
  fi
}

echo "=== Schema Validation Tests ==="
echo ""

# Test 1: Valid config should pass schema check
echo "Test 1: Valid config — schema check"
reset_counters
validate_schema "${TEST_DIR}/fixtures/valid-config.json" 2>/dev/null
assert_eq "No schema errors" "0" "$ERROR_COUNT"

# Test 2: Invalid config should find deprecated keys
echo "Test 2: Invalid config — deprecated keys"
reset_counters
validate_schema "${TEST_DIR}/fixtures/invalid-config.json" 2>/dev/null
assert_gt "Found schema errors" 0 "$ERROR_COUNT"

# Test 3: Valid config secrets check
echo "Test 3: Valid config — secrets check"
reset_counters
validate_secrets "${TEST_DIR}/fixtures/valid-config.json" 2>/dev/null
assert_eq "No secret errors" "0" "$ERROR_COUNT"

# Test 4: Invalid config has inline token
echo "Test 4: Invalid config — inline credentials"
reset_counters
validate_secrets "${TEST_DIR}/fixtures/invalid-config.json" 2>/dev/null
assert_gt "Found inline credentials" 0 "$ERROR_COUNT"

# Test 5: Agent validation — valid config
echo "Test 5: Valid config — agent references"
reset_counters
validate_agents "${TEST_DIR}/fixtures/valid-config.json" 2>/dev/null
assert_eq "No agent warnings" "0" "$WARN_COUNT"

# Test 6: Agent validation — invalid config has orphan
echo "Test 6: Invalid config — orphan agent reference"
reset_counters
validate_agents "${TEST_DIR}/fixtures/invalid-config.json" 2>/dev/null
assert_gt "Found orphan agent" 0 "$WARN_COUNT"

echo ""
echo "Results: ${PASS} passed, ${FAIL} failed"
[[ "$FAIL" -eq 0 ]]
