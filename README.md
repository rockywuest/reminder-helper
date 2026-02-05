# ⏰ reminder-helper

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Version](https://img.shields.io/badge/version-3.0-blue.svg)](https://github.com/rockywuest/reminder-helper)
[![Bash](https://img.shields.io/badge/Bash-4.0+-green.svg)](https://www.gnu.org/software/bash/)
[![Made for AI Assistants](https://img.shields.io/badge/Made%20for-AI%20Assistants-purple)](https://github.com/rockywuest)

**Bulletproof date/time calculator for AI assistants that can't do date math.**

LLMs fundamentally cannot do date arithmetic. Ask ChatGPT, Claude, or Gemini "what day is next Thursday?" and you'll get wrong answers surprisingly often — wrong weekday-to-date mappings, off-by-one errors, timezone confusion. This is a [well-documented problem](https://stackoverflow.com/questions/78347436/llm-computes-wrong-dates) that affects all models.

**reminder-helper** solves this by giving your AI assistant a deterministic tool. Instead of letting the LLM guess dates, it calls this script, which uses GNU `date` (with Python fallback) for all calculations — zero hallucination, every time.

## The Problem

```
You: "Remind me Thursday at 21:30"
AI:  "Done! Reminder set for Thursday, January 30th at 21:30" 
AI:  (actually sets it for Friday the 30th — Thursday was the 29th)
You: *misses appointment*
```

This exact scenario happened to us. The AI confidently mapped "Thursday" to the wrong date. Twice.

## The Solution

```bash
$ ./reminder-helper.sh "Donnerstag 21:30"
{
  "valid": true,
  "date": "2026-02-05",
  "time": "21:30",
  "weekday_en": "Thursday",
  "weekday_de": "Donnerstag",
  "human_de": "Donnerstag, 05.02.2026 21:30 Uhr",
  "epoch": 1770323400,
  "atMs": 1770323400000,
  "timezone": "Europe/Berlin",
  "in_future_by": "6 Tage"
}
```

The AI reads the JSON, uses the verified `atMs` for the cron job, and confirms with the human-readable `human_de` string. No guessing. No math. No mistakes.

## What's New in v3.0

- 🛡️ **Security hardened** — Fixed JSON/shell injection vulnerability (Python-first escaping, no more sed fallback)
- 🖥️ **Portable** — Python fallback for non-GNU date systems (macOS/BSD now supported)
- 🕐 **DST awareness** — Detects daylight saving time gaps and overlaps, warns in output
- 🔧 **"Montag morgen" fixed** — Single-pass Python normalization eliminates regex double-match bugs
- 🌅 **AM/PM support** — `10pm`, `10:30pm`, `10 AM` now recognized
- 🌙 **Time-of-day words** — `morgens` (08:00), `abends` (20:00), `mittags` (12:00), `nachts` (23:00)
- ✅ **Built-in test suite** — `--test` runs 23 automated tests
- 🐛 **Debug flag** — `--debug` as alternative to `DEBUG=1`
- 🚫 **Control character rejection** — Null bytes, control chars blocked

## Features

- 🇩🇪 **German & English input** — "Donnerstag 21:30", "next Thursday 21:30", "morgen 08:00"
- 🕐 **Natural language** — "in 30 Minuten", "übermorgen 14:00", "nächsten Montag 09:00"
- ✅ **Future validation** — rejects dates in the past
- 🔄 **Auto-advance** — "Thursday 10:00" on a Thursday evening → next Thursday
- 🔒 **Input sanitization** — blocks shell injection, control chars, null bytes
- 📋 **JSON output** — machine-readable, includes epoch, atMs, human-readable strings, DST warnings
- 🌍 **Timezone-aware** — configurable via `TZ` env var (default: Europe/Berlin)
- 🖥️ **Cross-platform** — GNU date primary, Python fallback (works on Linux, macOS, WSL)

## Usage

```bash
# Basic
./reminder-helper.sh "tomorrow 08:00"
./reminder-helper.sh "2026-02-14 19:00"
./reminder-helper.sh "Friday 18:00"

# German
./reminder-helper.sh "Donnerstag 21:30"
./reminder-helper.sh "morgen 22 Uhr"
./reminder-helper.sh "übermorgen 14:00"
./reminder-helper.sh "nächsten Samstag 10:00"
./reminder-helper.sh "in 30 Minuten"

# AM/PM (new in v3.0)
./reminder-helper.sh "tomorrow 10pm"
./reminder-helper.sh "Friday 10:30am"

# Time-of-day words (new in v3.0)
./reminder-helper.sh "morgen morgens"     # tomorrow at 08:00
./reminder-helper.sh "Montag abends"      # Monday at 20:00

# Different timezone
TZ="America/New_York" ./reminder-helper.sh "tomorrow 09:00"

# Debug mode
./reminder-helper.sh --debug "Freitag 18:00"

# Run test suite
./reminder-helper.sh --test
```

## Test Suite

v3.0 includes a built-in test suite with 23 tests covering parsing, German input, new features, security, and edge cases:

```bash
$ ./reminder-helper.sh --test
=== reminder-helper.sh v3.0 Test Suite ===

--- Basic Parsing ---
  tomorrow 08:00                                ✅ PASS
  ISO date                                      ✅ PASS
  next Friday 18:00                             ✅ PASS
  in 30 minutes (EN)                            ✅ PASS

--- German Input ---
  morgen 08:00                                  ✅ PASS
  übermorgen 14:00                              ✅ PASS
  ...

--- v3.0 New Features ---
  10pm → 22:00                                  ✅ PASS
  Montag morgen (no double-match)               ✅ PASS
  ...

--- Security ---
  Shell injection blocked                       ✅ PASS (correctly rejected)
  ...

=== Results: 23 passed, 0 failed, 0 skipped ===
```

## Integration with AI Assistants

### Clawdbot / Moltbot

Add this to your `AGENTS.md` or rules file:

```markdown
## Reminder Rules
Before setting ANY cron/reminder:
1. Run: scripts/reminder-helper.sh "<user's time expression>"
2. Read the JSON output — verify weekday + date match
3. Use the `atMs` value for the cron schedule
4. Confirm to user with the `human_de` string
NEVER compute dates yourself. ALWAYS use the script.
```

### Generic LLM Tool Use

Any LLM with tool/function calling can use this:

```python
import subprocess, json

def parse_reminder_time(expression: str) -> dict:
    """Parse a natural language time expression into a verified timestamp."""
    result = subprocess.run(
        ["./reminder-helper.sh", expression],
        capture_output=True, text=True
    )
    return json.loads(result.stdout)
```

### MCP Server

Wrap it as an MCP tool for Claude Desktop, Cursor, or any MCP client:

```json
{
  "name": "parse_reminder_time",
  "description": "Convert natural language time to verified timestamp. Use BEFORE setting any reminder.",
  "inputSchema": {
    "type": "object",
    "properties": {
      "expression": {
        "type": "string",
        "description": "Time expression like 'tomorrow 08:00', 'Donnerstag 21:30', 'in 30 minutes'"
      }
    },
    "required": ["expression"]
  }
}
```

## Supported Input Formats

| Input | Output |
|-------|--------|
| `tomorrow 08:00` | Tomorrow at 08:00 |
| `morgen 08:00` | Tomorrow at 08:00 |
| `Donnerstag 21:30` | Next Thursday at 21:30 |
| `next Friday 18:00` | Next Friday at 18:00 |
| `nächsten Montag 09:00` | Next Monday at 09:00 |
| `übermorgen 14:00` | Day after tomorrow at 14:00 |
| `in 30 Minuten` | 30 minutes from now |
| `in 2 Stunden` | 2 hours from now |
| `heute 23:59` | Today at 23:59 |
| `22 Uhr` | Today (or next occurrence) at 22:00 |
| `10pm` | Today (or next occurrence) at 22:00 |
| `10:30am` | Today (or next occurrence) at 10:30 |
| `morgens` | 08:00 |
| `abends` | 20:00 |
| `mittags` | 12:00 |
| `2026-02-14 19:00` | Feb 14, 2026 at 19:00 |

## Error Handling

```bash
# Past date
$ ./reminder-helper.sh "gestern 06:00"
{"error": "Date is in the past: ...", "valid": false}

# Shell injection attempt
$ ./reminder-helper.sh "tomorrow; rm -rf /"
{"error": "Invalid characters in input", "valid": false}

# Control characters
$ ./reminder-helper.sh $'\x01hello'
{"error": "Invalid input: contains control characters", "valid": false}
```

## DST Handling (v3.0)

When a reminder falls near a DST transition, the output includes a warning:

```json
{
  "valid": true,
  "date": "2026-03-29",
  "time": "02:30",
  "dst_warning": "dst_gap",
  "dst_note": "Time 02:30 may not exist due to DST spring-forward. Adjusted to 03:30."
}
```

## Requirements

- **bash** 4.0+
- **python3** (for JSON escaping, normalization, and portable date fallback)
- **GNU date** (preferred, auto-detected; Python fallback used if not available)
- Works on: Linux, Raspberry Pi, WSL, macOS (via Python fallback)

## Installation

```bash
curl -o reminder-helper.sh https://raw.githubusercontent.com/rockywuest/reminder-helper/main/reminder-helper.sh
chmod +x reminder-helper.sh

# Verify
./reminder-helper.sh --test
```

## Why This Exists

Every AI assistant that handles reminders will eventually get a date wrong. It's not a bug in any specific model — it's a fundamental limitation of how LLMs process information. They predict the next likely token, but "next Thursday is January 29th" requires calendar lookup, not prediction.

The fix is simple: **don't let the AI do date math.** Give it a tool that does it deterministically. This script is that tool.

## Changelog

### v3.0 (2026-01-30)
- 🛡️ Fixed JSON/shell injection (Python-first, eliminated unsafe sed fallback)
- 🖥️ Cross-platform: Python date parsing fallback for non-GNU systems
- 🕐 DST gap/overlap detection with warnings in JSON output
- 🔧 Fixed "Montag morgen" double-match bug (single-pass Python normalization)
- 🌅 AM/PM support: "10pm", "10:30am"
- 🌙 Time-of-day words: morgens, abends, mittags, nachts
- ✅ Built-in test suite (--test, 23 tests)
- 🐛 --debug flag + --version
- 🚫 Control character / null byte rejection
- 📦 All JSON output generated via Python (injection-proof)

### v2.0 (2026-01-29)
- German weekday + natural language support
- Auto-advance past weekdays to next week
- Shell metacharacter rejection
- JSON output with epoch, atMs, human-readable strings

### v1.0 (2026-01-29)
- Initial release

## Contributing

Found an edge case? A language we should support? Open an issue or PR.

## License

MIT

---

☕ If this saved you from a missed appointment: [Support on Ko-fi](https://ko-fi.com/rockywuest)
