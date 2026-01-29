#!/bin/bash
# reminder-helper.sh v2.0 — Bulletproof reminder timestamp calculator
# Solves the LLM date-math problem by using `date` for ALL calculations.
#
# LLMs fundamentally cannot do date arithmetic. This is a known problem
# across ChatGPT, Claude, Gemini, and all other models. The only reliable
# solution: never let the LLM compute dates — use a deterministic tool.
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
#
# Output: JSON with verified timestamp, human-readable date, and weekday
# Exit 1 if the date is in the past or invalid.
#
# Environment:
#   TZ            Override timezone (default: Europe/Berlin)
#   DEBUG=1       Enable debug output to stderr
#
# Requires: GNU date (Linux, Raspberry Pi, WSL — NOT macOS/BSD)

set -euo pipefail

readonly SCRIPT_VERSION="2.0"
readonly MAX_INPUT_LENGTH=200

# Timezone — configurable via env, defaults to Europe/Berlin
TZ="${TZ:-Europe/Berlin}"
export TZ

DEBUG="${DEBUG:-0}"

# --- Utility functions ---

debug_log() {
    [ "$DEBUG" = "1" ] && echo "DEBUG: $*" >&2 || true
}

# Escape string for safe JSON embedding
json_escape() {
    printf '%s' "$1" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read())[1:-1])' 2>/dev/null \
        || printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\t/\\t/g'
}

output_error() {
    local msg
    msg=$(json_escape "$1")
    local parsed="${2:-}"
    if [ -n "$parsed" ]; then
        parsed=$(json_escape "$parsed")
        echo "{\"error\": \"$msg\", \"valid\": false, \"parsed\": \"$parsed\"}"
    else
        echo "{\"error\": \"$msg\", \"valid\": false}"
    fi
    exit 1
}

# --- Input validation ---

validate_input() {
    local raw="$1"
    
    if [ -z "$raw" ]; then
        output_error "No input provided. Usage: reminder-helper.sh \"morgen 08:00\""
    fi
    
    if [ ${#raw} -gt "$MAX_INPUT_LENGTH" ]; then
        output_error "Input too long (max $MAX_INPUT_LENGTH chars)"
    fi
    
    # Reject shell metacharacters (security)
    if echo "$raw" | grep -qE '[;&|`$(){}<>\\]'; then
        output_error "Invalid characters in input"
    fi
}

# --- German → English normalization ---

normalize_input() {
    local text="$1"
    
    # Order matters! More specific patterns first.
    text=$(echo "$text" | sed -E \
        -e 's/[Üü]bermorgen/+2 days/g' \
        -e 's/[Mm]ontag/Monday/g' \
        -e 's/[Dd]ienstag/Tuesday/g' \
        -e 's/[Mm]ittwoch/Wednesday/g' \
        -e 's/[Dd]onnerstag/Thursday/g' \
        -e 's/[Ff]reitag/Friday/g' \
        -e 's/[Ss]amstag/Saturday/g' \
        -e 's/[Ss]onntag/Sunday/g' \
        -e 's/[Mm]orgen/tomorrow/g' \
        -e 's/[Hh]eute/today/g' \
        -e 's/[Ii]n ([0-9]+) [Mm]inuten/\1 minutes/g' \
        -e 's/[Ii]n ([0-9]+) [Ss]tunden/\1 hours/g' \
        -e 's/[Nn]ächsten? /next /g' \
        -e 's/([0-9]{1,2}) [Uu]hr/\1:00/g' \
        -e 's/ [Uu]hr//g' \
    )
    
    echo "$text"
}

# --- Date parsing ---

parse_date() {
    local input="$1"
    local epoch
    
    epoch=$(date -d "$input" '+%s' 2>/dev/null) || return 1
    echo "$epoch"
}

# If date is in the past and contains a weekday, try "next <weekday>"
auto_advance_weekday() {
    local input="$1"
    local epoch="$2"
    local now="$3"
    
    if [ "$epoch" -le "$now" ]; then
        if echo "$input" | grep -qiE '(Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday)'; then
            local adjusted
            adjusted=$(echo "$input" | sed -E 's/(Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday)/next \1/i')
            local adj_epoch
            adj_epoch=$(date -d "$adjusted" '+%s' 2>/dev/null) || return 1
            if [ "$adj_epoch" -gt "$now" ]; then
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

# --- Output generation ---

generate_output() {
    local epoch="$1"
    local raw_input="$2"
    local parsed_input="$3"
    
    local target_date target_time weekday_en wd_de target_ms
    target_date=$(date -d "@$epoch" '+%Y-%m-%d')
    target_time=$(date -d "@$epoch" '+%H:%M')
    weekday_en=$(date -d "@$epoch" '+%A')
    wd_de=$(weekday_de "$weekday_en")
    target_ms=$((epoch * 1000))
    
    local now_epoch diff_seconds diff_hours diff_days diff_human
    now_epoch=$(date '+%s')
    diff_seconds=$((epoch - now_epoch))
    diff_hours=$((diff_seconds / 3600))
    diff_days=$((diff_seconds / 86400))
    
    if [ "$diff_hours" -lt 1 ]; then
        diff_human="${diff_seconds}s (< 1h)"
    elif [ "$diff_hours" -lt 48 ]; then
        diff_human="${diff_hours}h"
    else
        diff_human="${diff_days} Tage"
    fi
    
    local safe_input safe_parsed
    safe_input=$(json_escape "$raw_input")
    safe_parsed=$(json_escape "$parsed_input")

    cat <<ENDJSON
{
  "valid": true,
  "input": "$safe_input",
  "parsed": "$safe_parsed",
  "date": "$target_date",
  "time": "$target_time",
  "weekday_en": "$weekday_en",
  "weekday_de": "$wd_de",
  "human_de": "$wd_de, $(date -d "@$epoch" '+%d.%m.%Y %H:%M') Uhr",
  "human_en": "$(date -d "@$epoch" '+%A, %d.%m.%Y %H:%M')",
  "epoch": $epoch,
  "atMs": $target_ms,
  "timezone": "$TZ",
  "in_future_by": "$diff_human"
}
ENDJSON
}

# --- Main ---

main() {
    local raw_input="$*"
    
    debug_log "Version: $SCRIPT_VERSION"
    debug_log "Timezone: $TZ"
    debug_log "Raw input: $raw_input"
    
    validate_input "$raw_input"
    
    local normalized
    normalized=$(normalize_input "$raw_input")
    debug_log "Normalized: $normalized"
    
    local target_epoch
    target_epoch=$(parse_date "$normalized") || {
        output_error "Could not parse date: $raw_input" "$normalized"
    }
    debug_log "Initial epoch: $target_epoch"
    
    local now_epoch
    now_epoch=$(date '+%s')
    
    # Auto-advance weekday references that ended up in the past
    target_epoch=$(auto_advance_weekday "$normalized" "$target_epoch" "$now_epoch")
    debug_log "Final epoch: $target_epoch"
    
    # Final future check
    if [ "$target_epoch" -le "$now_epoch" ]; then
        local human
        human=$(date -d "@$target_epoch" "+$(weekday_de "$(date -d "@$target_epoch" '+%A')"), %d.%m.%Y %H:%M Uhr")
        output_error "Date is in the past: $human" "$human"
    fi
    
    generate_output "$target_epoch" "$raw_input" "$normalized"
}

main "$@"
