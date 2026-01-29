#!/bin/bash
# Test suite for reminder-helper.sh
set -euo pipefail

SCRIPT="$(dirname "$0")/reminder-helper.sh"
PASS=0
FAIL=0

assert_valid() {
    local desc="$1"
    local input="$2"
    local result
    result=$("$SCRIPT" "$input" 2>/dev/null) || { echo "FAIL: $desc — script exited with error"; FAIL=$((FAIL+1)); return; }
    if echo "$result" | grep -q '"valid": true'; then
        echo "✅ $desc"
        PASS=$((PASS+1))
    else
        echo "❌ $desc — expected valid, got: $result"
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
        echo "❌ $desc — expected invalid, got: $result"
        FAIL=$((FAIL+1))
    fi
}

assert_field() {
    local desc="$1"
    local input="$2"
    local field="$3"
    local expected="$4"
    local result
    result=$("$SCRIPT" "$input" 2>/dev/null) || { echo "FAIL: $desc — script error"; FAIL=$((FAIL+1)); return; }
    local actual
    actual=$(echo "$result" | grep "\"$field\"" | sed -E 's/.*"'"$field"'": "?([^",}]*)"?.*/\1/' | tr -d ' ')
    if [ "$actual" = "$expected" ]; then
        echo "✅ $desc ($field=$actual)"
        PASS=$((PASS+1))
    else
        echo "❌ $desc — expected $field=$expected, got $field=$actual"
        FAIL=$((FAIL+1))
    fi
}

echo "=== reminder-helper.sh Test Suite ==="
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
assert_valid "Time only (future)" "23:59"
assert_valid "Next week" "next Monday 10:00"

echo ""
echo "--- Invalid/Rejected Inputs ---"
assert_invalid "Empty input" ""
assert_invalid "Shell injection semicolon" "tomorrow; echo PWNED"
assert_invalid "Shell injection pipe" "tomorrow | cat /etc/passwd"
assert_invalid "Shell injection backtick" 'tomorrow `whoami`'
assert_invalid "Nonsense" "asdfghjkl"
assert_invalid "Past date" "1999-01-01 12:00"

echo ""
echo "--- Field Checks ---"
assert_field "morgen weekday_de" "morgen 08:00" "weekday_de" "$(TZ=Europe/Berlin date -d 'tomorrow' '+%A' | sed -E 's/Monday/Montag/;s/Tuesday/Dienstag/;s/Wednesday/Mittwoch/;s/Thursday/Donnerstag/;s/Friday/Freitag/;s/Saturday/Samstag/;s/Sunday/Sonntag/')"
assert_field "Timezone in output" "morgen 08:00" "timezone" "Europe/Berlin"

echo ""
echo "=== Results: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ] && exit 0 || exit 1
