#!/bin/bash
# =============================================================================
# Test suite for reminder-helper.sh
# =============================================================================
# This external test file supplements the built-in --test suite.
# Run: bash test.sh
# Or use the built-in tests: ./reminder-helper.sh --test
# =============================================================================
set -euo pipefail

SCRIPT="$(dirname "$0")/reminder-helper.sh"
PASS=0
FAIL=0

assert_valid() {
    local desc="$1"
    local input="$2"
    local result
    result=$("$SCRIPT" "$input" 2>/dev/null) || { echo "❌ FAIL: $desc — script exited with error"; FAIL=$((FAIL+1)); return; }
    if echo "$result" | grep -q '"valid": true'; then
        echo "✅ $desc"
        PASS=$((PASS+1))
    else
        echo "❌ $desc — expected valid, got: $(echo "$result" | head -1)"
        FAIL=$((FAIL+1))
    fi
}

assert_invalid() {
    local desc="$1"
    local input="$2"
    local result
    result=$("$SCRIPT" "$input" 2>/dev/null) && true
    if echo "$result" | grep -q '"valid": false'; then
        echo "✅ $desc (correctly rejected)"
        PASS=$((PASS+1))
    else
        echo "❌ $desc — expected invalid, got: $(echo "$result" | head -1)"
        FAIL=$((FAIL+1))
    fi
}

assert_field() {
    local desc="$1"
    local input="$2"
    local field="$3"
    local expected="$4"
    local result
    result=$("$SCRIPT" "$input" 2>/dev/null) || { echo "❌ FAIL: $desc — script error"; FAIL=$((FAIL+1)); return; }
    local actual
    actual=$(echo "$result" | python3 -c "import json,sys; print(json.load(sys.stdin).get('$field',''))" 2>/dev/null || echo "PARSE_ERROR")
    if [ "$actual" = "$expected" ]; then
        echo "✅ $desc ($field=$actual)"
        PASS=$((PASS+1))
    else
        echo "❌ $desc — expected $field=$expected, got $field=$actual"
        FAIL=$((FAIL+1))
    fi
}

echo "=== reminder-helper.sh External Test Suite ==="
echo "Script: $SCRIPT"
echo "Version: $("$SCRIPT" --version 2>/dev/null)"
echo ""

echo "--- Valid Inputs ---"
assert_valid "tomorrow 08:00" "tomorrow 08:00"
assert_valid "German: morgen 08:00" "morgen 08:00"
assert_valid "German: Freitag 18:00" "Freitag 18:00"
assert_valid "German: nächsten Montag 09:00" "nächsten Montag 09:00"
assert_valid "German: übermorgen 14:00" "übermorgen 14:00"
assert_valid "German: in 30 Minuten" "in 30 Minuten"
assert_valid "German: in 2 Stunden" "in 2 Stunden"
assert_valid "German: morgen 22 Uhr" "morgen 22 Uhr"
assert_valid "ISO date" "2099-12-31 23:59"
assert_valid "Next week" "next Monday 10:00"

echo ""
echo "--- v3.0 New Features ---"
assert_valid "AM/PM: 10pm" "tomorrow 10pm"
assert_valid "AM/PM: 10:30am" "tomorrow 10:30am"
assert_valid "Time-of-day: morgens" "morgen morgens"
assert_valid "Time-of-day: abends" "morgen abends"
assert_valid "Time-of-day: mittags" "morgen mittags"
assert_valid "Montag morgen (no double-match)" "nächsten Montag morgen"
assert_field "10pm → 22:00" "tomorrow 10pm" "time" "22:00"
assert_field "10:30pm → 22:30" "tomorrow 10:30pm" "time" "22:30"
assert_field "10am → 10:00" "tomorrow 10am" "time" "10:00"
assert_field "morgens → 08:00" "morgen morgens" "time" "08:00"
assert_field "abends → 20:00" "morgen abends" "time" "20:00"
assert_field "mittags → 12:00" "morgen mittags" "time" "12:00"

echo ""
echo "--- Invalid/Rejected Inputs ---"
assert_invalid "Empty input" ""
assert_invalid "Shell injection: semicolon" "tomorrow; echo PWNED"
assert_invalid "Shell injection: pipe" "tomorrow | cat /etc/passwd"
assert_invalid "Shell injection: backtick" 'tomorrow `whoami`'
assert_invalid "Shell injection: dollar" '$(cat /etc/passwd)'
assert_invalid "Past date" "1999-01-01 12:00"
assert_invalid "Input too long" "$(python3 -c "print('a' * 250)")"

echo ""
echo "--- Field Checks ---"
assert_field "morgen → tomorrow in parsed" "morgen 08:00" "parsed" "tomorrow 08:00"
assert_field "Timezone in output" "morgen 08:00" "timezone" "Europe/Berlin"

echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="
echo ""
[ "$FAIL" -eq 0 ] && exit 0 || exit 1
