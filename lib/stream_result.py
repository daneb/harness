#!/usr/bin/env python3
"""Parse a `claude -p --output-format stream-json` transcript.

Appends one phase event (model, cost, tokens, duration) to events.jsonl and
prints the agent's final result text to stdout, so callers can save it as the
phase artifact (PLAN.md, review.md, ...).

Usage: stream_result.py <transcript.jsonl> <events.jsonl> <phase>
"""
import json
import os
import sys
import time

transcript, events, phase = sys.argv[1], sys.argv[2], sys.argv[3]
agent_rc = os.environ.get("PLUMB_AGENT_RC", "")

model = None
result = None
last_text = ""
with open(transcript) as f:
    for line in f:
        line = line.strip()
        if not line:
            continue
        try:
            d = json.loads(line)
        except ValueError:
            continue
        if d.get("type") == "system" and d.get("subtype") == "init":
            model = d.get("model")
        elif d.get("type") == "assistant":
            for block in d.get("message", {}).get("content", []):
                if block.get("type") == "text" and block.get("text", "").strip():
                    last_text = block["text"].strip()
        elif d.get("type") == "result":
            result = d


def bail(reason):
    """Fail with the agent's own words, then where to look. The caller's output
    redirect has already truncated the phase artifact to zero bytes, so this
    message is the only account the human gets of why it stayed empty."""
    sys.exit("stream_result: %s phase failed — %s\n  transcript: %s"
             % (phase, reason, transcript))


if result is None:
    why = last_text or "no result event in transcript"
    if agent_rc not in ("", "0"):
        why += " (agent exited %s)" % agent_rc
    bail(why)

event = {
    "ts": time.strftime("%Y-%m-%dT%H:%M:%S"),
    "phase": phase,
    "model": model,
    "cost_usd": result.get("total_cost_usd"),
    "duration_ms": result.get("duration_ms"),
    "num_turns": result.get("num_turns"),
    "usage": result.get("usage"),
    "is_error": result.get("is_error", False),
}
with open(events, "a") as f:
    f.write(json.dumps(event) + "\n")

secs = (result.get("duration_ms") or 0) // 1000
sys.stderr.write("==> %s used $%.4f (%ds)\n" % (phase, result.get("total_cost_usd") or 0, secs))

text = (result.get("result") or "").strip()

if result.get("is_error"):
    why = text or last_text or "agent returned an error result"
    status = result.get("api_error_status")
    bail("%s%s" % (why, " (API %s)" % status if status else ""))

# A phase artifact that is present but empty is the worst outcome: every
# downstream step treats it as real. An empty result is a failed run.
if not text:
    bail("agent produced no output")

print(text)
