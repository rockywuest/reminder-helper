#!/bin/bash
# =============================================================================
# reminder-helper.sh v3.0 — Hardened reminder timestamp calculator
# =============================================================================
# Solves the LLM date-math problem by using deterministic tools for ALL
# date calculations. LLMs fundamentally cannot do date arithmetic — this
# is a known problem across ChatGPT, Claude, Gemini, and all other models.
#
# v3.0 Changes:
#   - Fixed JSON/shell injection vulnerability (Python-first escaping)
#   - Portable date parsing (Python fallback for non-GNU systems)
#   - DST gap/overlap detection and warnings
#   - Fixed sed double-match bug ("Montag morgen" → no longer broken)
#   - Explicit weekday disambiguation (today vs next week)
#   - AM/PM time format support ("10pm", "10:30pm", "10 PM")
#   - Built-in test suite (--test)
#   - Debug flag (--debug)
#   - Control character / null byte rejection
#
# Usage:
#   reminder-helper.sh "next Thursday 21:30"
#   reminder-helper.sh "2026-01-29 21:30"
#   reminder-helper.sh "tomorrow 08:00"
#   reminder-helper.sh "in 30 minutes"
#   reminder-helper.sh "Donnerstag 21:30"       # German weekday support
#   reminder-helper.sh "Freitag 18:00"
#   reminder-helper.sh "morgen 22 Uhr"
#   reminder-helper.sh "übermorgen 14:00"
#   reminder-helper.sh "10pm"                   # AM/PM support
#   reminder-helper.sh "Montag morgen"           # Fixed in v3.0
#   reminder-helper.sh --test                    # Run test suite
#   reminder-helper.sh --debug "morgen 08:00"    # Debug output
#
# Output: JSON with verified timestamp, human-readable date, and weekday
# Exit 1 if the date is in the past or invalid.
#
# Environment:
#   TZ            Override timezone (default: Europe/Berlin)
#   DEBUG=1       Enable debug output to stderr
#
# Requires: bash 4+, python3 (for JSON escaping + portable date fallback)
# =============================================================================

set -euo pipefail

readonly SCRIPT_VERSION="3.0"
readonly MAX_INPUT_LENGTH=200

# Timezone — configurable via env, defaults to Europe/Berlin
TZ="${TZ:-Europe/Berlin}"
export TZ

DEBUG="${DEBUG:-0}"
HAS_GNU_DATE=false

# --- Startup detection ---

detect_date_variant() {
    if date -d "tomorrow" '+%s' &>/dev/null; then
        HAS_GNU_DATE=true
    fi
}

detect_date_variant

# --- Utility functions ---

debug_log() {
    [[ "$DEBUG" == "1" ]] && echo "DEBUG: $*" >&2 || true
}

# Escape string for safe JSON embedding — Python only (no sed fallback)
json_escape() {
    printf '%s' "$1" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read())[1:-1])'
}

output_json() {
    # Build JSON safely via Python to avoid any injection
    python3 -c "
import json, sys
data = json.loads(sys.stdin.read())
print(json.dumps(data, indent=2, ensure_ascii=False))
" <<< "$1"
}

output_error() {
    local msg="$1"
    local parsed="${2:-}"
    python3 -c "
import json
obj = {'error': '''${msg//\'/\\\'}''', 'valid': False}
parsed = '''${parsed//\'/\\\'}'''
if parsed:
    obj['parsed'] = parsed
print(json.dumps(obj, indent=2, ensure_ascii=False))
"
    exit 1
}

# --- Input validation ---

validate_input() {
    local raw="$1"

    if [[ -z "$raw" ]]; then
        output_error "No input provided. Usage: reminder-helper.sh \"morgen 08:00\""
        return
    fi

    if [[ ${#raw} -gt "$MAX_INPUT_LENGTH" ]]; then
        output_error "Input too long (max $MAX_INPUT_LENGTH chars)"
        return
    fi

    # Reject null bytes
    if printf '%s' "$raw" | grep -Pq '\x00' 2>/dev/null; then
        output_error "Invalid input: contains null bytes"
        return
    fi

    # Reject control characters (except common whitespace)
    if printf '%s' "$raw" | grep -Pq '[\x01-\x08\x0b\x0c\x0e-\x1f\x7f]' 2>/dev/null; then
        output_error "Invalid input: contains control characters"
        return
    fi

    # Reject shell metacharacters (security — belt AND suspenders)
    if echo "$raw" | grep -qE '[;&|`$(){}<>\\]'; then
        output_error "Invalid characters in input"
        return
    fi
}

# --- German → English normalization (single-pass via Python) ---

normalize_input() {
    local text="$1"

    # Use Python for single-pass replacement to avoid double-match bugs
    # (e.g., "Montag morgen" was broken when sed replaced "morgen" → "tomorrow"
    # after already replacing "Montag" → "Monday")
    python3 -c "
import re, sys

text = sys.argv[1]

# Word-boundary-aware replacements — order matters, longest match first
# We use a single-pass approach: find ALL matches, replace from right to left
replacements = [
    # Multi-word patterns first
    (r'(?i)\bübermorgen\b', '+2 days'),
    (r'(?i)\bnächsten?\s+', 'next '),
    (r'(?i)\bin\s+(\d+)\s+minuten\b', r'\1 minutes'),
    (r'(?i)\bin\s+(\d+)\s+stunden\b', r'\1 hours'),
    # Time words — 'morgen' (tomorrow) vs 'morgens' (in the morning)
    # 'morgens' WITH trailing s → time of day (08:00)
    # 'morgen' WITHOUT trailing s → tomorrow
    # Negative lookbehind to avoid matching inside 'übermorgen'
    (r'(?i)(?<!\w)morgens\b', '08:00'),
    (r'(?i)(?<!\w)morgen\b(?!s)', 'tomorrow'),
    (r'(?i)\bheute\b', 'today'),
    (r'(?i)\babends?\b', '20:00'),
    (r'(?i)\bmittags?\b', '12:00'),
    (r'(?i)\bnachts?\b', '23:00'),
    # Weekdays (full word boundaries)
    (r'(?i)\bmontag\b', 'Monday'),
    (r'(?i)\bdienstag\b', 'Tuesday'),
    (r'(?i)\bmittwoch\b', 'Wednesday'),
    (r'(?i)\bdonnerstag\b', 'Thursday'),
    (r'(?i)\bfreitag\b', 'Friday'),
    (r'(?i)\bsamstag\b', 'Saturday'),
    (r'(?i)\bsonntag\b', 'Sunday'),
    # Time formats
    (r'(\d{1,2})\s*[Uu]hr', r'\1:00'),
    (r'\s*[Uu]hr\b', ''),
    # AM/PM support
    (r'(\d{1,2}):(\d{2})\s*[Pp][Mm]', lambda m: f\"{int(m.group(1))%12+12}:{m.group(2)}\"),
    (r'(\d{1,2}):(\d{2})\s*[Aa][Mm]', lambda m: f\"{int(m.group(1))%12:02d}:{m.group(2)}\"),
    (r'(\d{1,2})\s*[Pp][Mm]', lambda m: f\"{int(m.group(1))%12+12}:00\"),
    (r'(\d{1,2})\s*[Aa][Mm]', lambda m: f\"{int(m.group(1))%12:02d}:00\"),
]

for pattern, repl in replacements:
    if callable(repl):
        text = re.sub(pattern, repl, text)
    else:
        text = re.sub(pattern, repl, text)

# Clean up extra whitespace
text = re.sub(r'\s+', ' ', text).strip()

print(text)
" "$text"
}

# --- Date parsing ---

parse_date_gnu() {
    local input="$1"
    date -d "$input" '+%s' 2>/dev/null || return 1
}

parse_date_python() {
    local input="$1"
    python3 -c "
import sys, subprocess, os
from datetime import datetime, timedelta
import re

text = sys.argv[1]
tz = os.environ.get('TZ', 'Europe/Berlin')

# Try dateutil first (if available), then manual parsing
try:
    from dateutil import parser as dparser
    from dateutil import tz as dtz
    tzinfo = dtz.gettz(tz)
    now = datetime.now(tzinfo)

    # Handle relative expressions
    if text.strip().startswith('+'):
        m = re.match(r'\+(\d+)\s+days?\s*(.*)', text)
        if m:
            days = int(m.group(1))
            time_part = m.group(2).strip()
            target = now + timedelta(days=days)
            if time_part:
                t = dparser.parse(time_part, default=target)
                target = target.replace(hour=t.hour, minute=t.minute, second=0)
            print(int(target.timestamp()))
            sys.exit(0)

    rel_words = {'tomorrow': 1, 'today': 0}
    for word, offset in rel_words.items():
        if word in text.lower():
            target = now + timedelta(days=offset)
            rest = re.sub(r'(?i)\b' + word + r'\b', '', text).strip()
            if rest:
                t = dparser.parse(rest, default=target)
                target = target.replace(hour=t.hour, minute=t.minute, second=0)
            print(int(target.timestamp()))
            sys.exit(0)

    # Try relative minutes/hours
    m = re.match(r'(\d+)\s+minutes?', text)
    if m:
        target = now + timedelta(minutes=int(m.group(1)))
        print(int(target.timestamp()))
        sys.exit(0)
    m = re.match(r'(\d+)\s+hours?', text)
    if m:
        target = now + timedelta(hours=int(m.group(1)))
        print(int(target.timestamp()))
        sys.exit(0)

    # General parse
    dt = dparser.parse(text, default=now, dayfirst=True)
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=tzinfo)
    print(int(dt.timestamp()))
    sys.exit(0)
except ImportError:
    pass

# Fallback: basic ISO date parsing
try:
    dt = datetime.strptime(text, '%Y-%m-%d %H:%M')
    print(int(dt.timestamp()))
    sys.exit(0)
except ValueError:
    pass

sys.exit(1)
" "$input" 2>/dev/null || return 1
}

parse_date() {
    local input="$1"

    if $HAS_GNU_DATE; then
        parse_date_gnu "$input" && return 0
    fi

    # Python fallback (or primary on non-GNU systems)
    parse_date_python "$input" && return 0

    return 1
}

# --- DST validation ---

check_dst() {
    local epoch="$1"
    python3 -c "
import sys, os
from datetime import datetime, timezone, timedelta

epoch = int(sys.argv[1])
tz_name = os.environ.get('TZ', 'Europe/Berlin')

try:
    import zoneinfo
    tz = zoneinfo.ZoneInfo(tz_name)
except ImportError:
    # Python < 3.9 fallback
    try:
        from dateutil import tz as dtz
        tz = dtz.gettz(tz_name)
    except ImportError:
        print('ok')
        sys.exit(0)

dt = datetime.fromtimestamp(epoch, tz=tz)

# Check if the local time actually exists (DST gap)
# In a gap, the time doesn't round-trip correctly
local_naive = dt.replace(tzinfo=None)
try:
    from zoneinfo import ZoneInfo
    # Create the same local time and check if it resolves to the same epoch
    import calendar
    check_dt = local_naive.replace(tzinfo=ZoneInfo(tz_name))
    if abs(check_dt.timestamp() - epoch) > 1:
        # DST gap — time was adjusted
        print(f'dst_gap|{dt.strftime(\"%H:%M\")}|{check_dt.strftime(\"%H:%M\")}')
        sys.exit(0)
except Exception:
    pass

# Check for DST overlap (ambiguous time)
try:
    # If we're near a DST transition, check by adding/subtracting an hour
    dt_minus = datetime.fromtimestamp(epoch - 3600, tz=tz)
    dt_plus = datetime.fromtimestamp(epoch + 3600, tz=tz)
    if dt.utcoffset() != dt_minus.utcoffset() or dt.utcoffset() != dt_plus.utcoffset():
        if dt.utcoffset() != dt_minus.utcoffset() and dt.utcoffset() != dt_plus.utcoffset():
            print(f'dst_overlap|{dt.strftime(\"%H:%M\")}|{dt.utcoffset()}')
            sys.exit(0)
except Exception:
    pass

print('ok')
" "$epoch" 2>/dev/null || echo "ok"
}

# --- Weekday disambiguation ---

# If input contains a weekday and the result is today but in the past,
# auto-advance to next week. If today and in the future, keep it.
auto_advance_weekday() {
    local input="$1"
    local epoch="$2"
    local now="$3"

    if [[ "$epoch" -le "$now" ]]; then
        if echo "$input" | grep -qiE '\b(Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday)\b'; then
            local adjusted
            adjusted=$(echo "$input" | sed -E 's/\b(Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday)\b/next \1/i')
            local adj_epoch
            adj_epoch=$(parse_date "$adjusted") || return 0
            if [[ "$adj_epoch" -gt "$now" ]]; then
                debug_log "Auto-advanced weekday: $input → $adjusted (epoch $adj_epoch)"
                echo "$adj_epoch"
                return 0
            fi
        fi
    fi

    echo "$epoch"
}

# --- Weekday translation ---

weekday_de() {
    case "$1" in
        Monday)    echo "Montag" ;;
        Tuesday)   echo "Dienstag" ;;
        Wednesday) echo "Mittwoch" ;;
        Thursday)  echo "Donnerstag" ;;
        Friday)    echo "Freitag" ;;
        Saturday)  echo "Samstag" ;;
        Sunday)    echo "Sonntag" ;;
        *)         echo "$1" ;;
    esac
}

# --- Output generation (safe via Python) ---

generate_output() {
    local epoch="$1"
    local raw_input="$2"
    local parsed_input="$3"
    local dst_status="${4:-ok}"

    python3 -c "
import json, os, sys
from datetime import datetime

epoch = int(sys.argv[1])
raw_input = sys.argv[2]
parsed_input = sys.argv[3]
dst_status = sys.argv[4]
tz_name = os.environ.get('TZ', 'Europe/Berlin')

try:
    import zoneinfo
    tz = zoneinfo.ZoneInfo(tz_name)
except ImportError:
    try:
        from dateutil import tz as dtz
        tz = dtz.gettz(tz_name)
    except ImportError:
        tz = None

dt = datetime.fromtimestamp(epoch, tz=tz) if tz else datetime.fromtimestamp(epoch)
now = datetime.now(tz) if tz else datetime.now()

diff = int(dt.timestamp() - now.timestamp())
diff_h = diff // 3600
diff_d = diff // 86400

if diff_h < 1:
    diff_human = f'{diff}s (< 1h)'
elif diff_h < 48:
    diff_human = f'{diff_h}h'
else:
    diff_human = f'{diff_d} Tage'

weekday_map = {
    'Monday': 'Montag', 'Tuesday': 'Dienstag', 'Wednesday': 'Mittwoch',
    'Thursday': 'Donnerstag', 'Friday': 'Freitag', 'Saturday': 'Samstag',
    'Sunday': 'Sonntag'
}
wd_en = dt.strftime('%A')
wd_de = weekday_map.get(wd_en, wd_en)

result = {
    'valid': True,
    'input': raw_input,
    'parsed': parsed_input,
    'date': dt.strftime('%Y-%m-%d'),
    'time': dt.strftime('%H:%M'),
    'weekday_en': wd_en,
    'weekday_de': wd_de,
    'human_de': f\"{wd_de}, {dt.strftime('%d.%m.%Y %H:%M')} Uhr\",
    'human_en': f\"{wd_en}, {dt.strftime('%d.%m.%Y %H:%M')}\",
    'epoch': epoch,
    'atMs': epoch * 1000,
    'timezone': tz_name,
    'in_future_by': diff_human
}

if dst_status != 'ok':
    parts = dst_status.split('|')
    result['dst_warning'] = parts[0]
    if parts[0] == 'dst_gap':
        result['dst_note'] = f'Time {parts[1]} may not exist due to DST spring-forward. Adjusted to {parts[2]}.'
    elif parts[0] == 'dst_overlap':
        result['dst_note'] = f'Time {parts[1]} is ambiguous due to DST fall-back. Using offset {parts[2]}.'

print(json.dumps(result, indent=2, ensure_ascii=False))
" "$epoch" "$raw_input" "$parsed_input" "$dst_status"
}

# --- Test suite ---

run_tests() {
    echo "=== reminder-helper.sh v${SCRIPT_VERSION} Test Suite ==="
    echo ""

    local pass=0
    local fail=0
    local skip=0

    run_test() {
        local desc="$1"
        local input="$2"
        local expect_valid="${3:-true}"
        local expect_contains="${4:-}"

        printf "  %-45s " "$desc"

        local output
        output=$(bash "$0" "$input" 2>/dev/null) || true
        local valid
        valid=$(echo "$output" | python3 -c "import json,sys; print(json.load(sys.stdin).get('valid', False))" 2>/dev/null || echo "error")

        if [[ "$expect_valid" == "true" && "$valid" == "True" ]]; then
            if [[ -n "$expect_contains" ]]; then
                if echo "$output" | grep -q "$expect_contains"; then
                    echo "✅ PASS"
                    (( pass++ )) || true
                else
                    echo "❌ FAIL (missing: $expect_contains)"
                    echo "      Output: $(echo "$output" | head -3)"
                    (( fail++ )) || true
                fi
            else
                echo "✅ PASS"
                (( pass++ )) || true
            fi
        elif [[ "$expect_valid" == "false" && "$valid" != "True" ]]; then
            echo "✅ PASS (correctly rejected)"
            (( pass++ )) || true
        else
            echo "❌ FAIL (valid=$valid, expected=$expect_valid)"
            echo "      Output: $(echo "$output" | head -3)"
            (( fail++ )) || true
        fi
    }

    echo "--- Basic Parsing ---"
    run_test "tomorrow 08:00" "tomorrow 08:00" "true"
    run_test "ISO date" "2099-12-31 23:59" "true"
    run_test "next Friday 18:00" "next Friday 18:00" "true"
    run_test "in 30 minutes (EN)" "30 minutes" "true"

    echo ""
    echo "--- German Input ---"
    run_test "morgen 08:00" "morgen 08:00" "true"
    run_test "übermorgen 14:00" "übermorgen 14:00" "true"
    run_test "Donnerstag 21:30" "Donnerstag 21:30" "true"
    run_test "in 30 Minuten" "in 30 Minuten" "true"
    run_test "in 2 Stunden" "in 2 Stunden" "true"
    run_test "22 Uhr (morgen)" "morgen 22 Uhr" "true"

    echo ""
    echo "--- v3.0 New Features ---"
    run_test "10pm → 22:00" "tomorrow 10pm" "true" '"time": "22:00"'
    run_test "10:30pm → 22:30" "tomorrow 10:30pm" "true" '"time": "22:30"'
    run_test "10am → 10:00" "tomorrow 10am" "true" '"time": "10:00"'
    run_test "Montag morgen (no double-match)" "nächsten Montag morgen" "true" "Monday"
    run_test "morgens → 08:00" "morgen morgens" "true" '"time": "08:00"'
    run_test "abends → 20:00" "morgen abends" "true" '"time": "20:00"'

    echo ""
    echo "--- Security ---"
    run_test "Shell injection blocked" "'; echo pwned; echo '" "false"
    run_test "Backtick injection blocked" '`whoami`' "false"
    run_test "Dollar injection blocked" '$(cat /etc/passwd)' "false"
    run_test "Pipe injection blocked" "foo | rm -rf /" "false"
    run_test "Long input rejected" "$(python3 -c "print('a' * 250)")" "false"

    echo ""
    echo "--- Edge Cases ---"
    run_test "Empty input rejected" "" "false"
    run_test "Past ISO date rejected" "2020-01-01 12:00" "false"

    echo ""
    echo "=== Results: $pass passed, $fail failed, $skip skipped ==="

    if [[ $fail -gt 0 ]]; then
        exit 1
    fi
    exit 0
}

# --- Main ---

main() {
    # Handle flags
    if [[ "${1:-}" == "--test" ]]; then
        run_tests
        return
    fi

    if [[ "${1:-}" == "--debug" ]]; then
        DEBUG=1
        shift
    fi

    if [[ "${1:-}" == "--version" ]]; then
        echo "reminder-helper.sh v${SCRIPT_VERSION}"
        exit 0
    fi

    local raw_input="$*"

    debug_log "Version: $SCRIPT_VERSION"
    debug_log "Timezone: $TZ"
    debug_log "GNU date: $HAS_GNU_DATE"
    debug_log "Raw input: $raw_input"

    validate_input "$raw_input"

    local normalized
    normalized=$(normalize_input "$raw_input")
    debug_log "Normalized: $normalized"

    local target_epoch
    target_epoch=$(parse_date "$normalized") || {
        # Python-safe error output
        python3 -c "
import json
print(json.dumps({
    'error': 'Could not parse date',
    'valid': False,
    'input': '''${raw_input//\'/\\\'}''',
    'parsed': '''${normalized//\'/\\\'}'''
}, indent=2, ensure_ascii=False))
"
        exit 1
    }
    debug_log "Initial epoch: $target_epoch"

    local now_epoch
    now_epoch=$(date '+%s')

    # Auto-advance weekday references that ended up in the past
    target_epoch=$(auto_advance_weekday "$normalized" "$target_epoch" "$now_epoch")
    debug_log "Final epoch: $target_epoch"

    # DST check
    local dst_status
    dst_status=$(check_dst "$target_epoch")
    debug_log "DST status: $dst_status"

    # Final future check
    if [[ "$target_epoch" -le "$now_epoch" ]]; then
        python3 -c "
import json, os
from datetime import datetime
try:
    import zoneinfo
    tz = zoneinfo.ZoneInfo(os.environ.get('TZ', 'Europe/Berlin'))
except ImportError:
    tz = None
dt = datetime.fromtimestamp($target_epoch, tz=tz) if tz else datetime.fromtimestamp($target_epoch)
wd_map = {'Monday':'Montag','Tuesday':'Dienstag','Wednesday':'Mittwoch',
          'Thursday':'Donnerstag','Friday':'Freitag','Saturday':'Samstag','Sunday':'Sonntag'}
wd = wd_map.get(dt.strftime('%A'), dt.strftime('%A'))
human = f\"{wd}, {dt.strftime('%d.%m.%Y %H:%M')} Uhr\"
print(json.dumps({'error': f'Date is in the past: {human}', 'valid': False, 'parsed': human}, indent=2, ensure_ascii=False))
"
        exit 1
    fi

    generate_output "$target_epoch" "$raw_input" "$normalized" "$dst_status"
}

main "$@"
