# ⏰ reminder-helper

**Bulletproof date/time calculator for AI assistants that can't do date math.**

LLMs fundamentally cannot do date arithmetic. Ask ChatGPT, Claude, or Gemini "what day is next Thursday?" and you'll get wrong answers surprisingly often — wrong weekday-to-date mappings, off-by-one errors, timezone confusion. This is a [well-documented problem](https://stackoverflow.com/questions/78347436/llm-computes-wrong-dates) that affects all models.

**reminder-helper** solves this by giving your AI assistant a deterministic tool. Instead of letting the LLM guess dates, it calls this script, which uses GNU `date` for all calculations — zero hallucination, every time.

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

## Features

- 🇩🇪 **German & English input** — "Donnerstag 21:30", "next Thursday 21:30", "morgen 08:00"
- 🕐 **Natural language** — "in 30 Minuten", "übermorgen 14:00", "nächsten Montag 09:00"
- ✅ **Future validation** — rejects dates in the past
- 🔄 **Auto-advance** — "Thursday 10:00" on a Thursday evening → next Thursday
- 🔒 **Input sanitization** — blocks shell injection attempts
- 📋 **JSON output** — machine-readable, includes epoch, atMs, human-readable strings
- 🌍 **Timezone-aware** — configurable via `TZ` env var (default: Europe/Berlin)
- 🐛 **Debug mode** — `DEBUG=1` for stderr logging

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

# Different timezone
TZ="America/New_York" ./reminder-helper.sh "tomorrow 09:00"

# Debug mode
DEBUG=1 ./reminder-helper.sh "Freitag 18:00"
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
| `2026-02-14 19:00` | Feb 14, 2026 at 19:00 |

## Error Handling

```bash
# Past date
$ ./reminder-helper.sh "heute 06:00"
{"error": "Date is in the past: Donnerstag, 29.01.2026 06:00 Uhr", "valid": false}

# Invalid input
$ ./reminder-helper.sh "asdf"
{"error": "Could not parse date: asdf", "valid": false}

# Shell injection attempt
$ ./reminder-helper.sh "tomorrow; rm -rf /"
{"error": "Invalid characters in input", "valid": false}

# Empty input
$ ./reminder-helper.sh ""
{"error": "No input provided. Usage: reminder-helper.sh \"morgen 08:00\"", "valid": false}
```

## Requirements

- **GNU date** (standard on Linux, Raspberry Pi, WSL)
- **bash** 4.0+
- **python3** (for JSON escaping; falls back to sed)
- NOT compatible with macOS/BSD `date` (use `brew install coreutils` and alias `gdate`)

## Installation

```bash
curl -o reminder-helper.sh https://raw.githubusercontent.com/rockywuest/reminder-helper/main/reminder-helper.sh
chmod +x reminder-helper.sh
```

## Why This Exists

Every AI assistant that handles reminders will eventually get a date wrong. It's not a bug in any specific model — it's a fundamental limitation of how LLMs process information. They predict the next likely token, but "next Thursday is January 29th" requires calendar lookup, not prediction.

The fix is simple: **don't let the AI do date math.** Give it a tool that does it deterministically. This script is that tool.

## Contributing

Found an edge case? A language we should support? Open an issue or PR.

## License

MIT

---

☕ If this saved you from a missed appointment: [Support on Ko-fi](https://ko-fi.com/rockywuest)
