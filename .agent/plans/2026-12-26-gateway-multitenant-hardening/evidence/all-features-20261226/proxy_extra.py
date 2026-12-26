#!/usr/bin/env python3
import json, time, urllib.request

PROXY = "http://127.0.0.1:19302"
LOG = "/tmp/e2e-all/work/mock-log.jsonl"


def entries():
    return [json.loads(x) for x in open(LOG, encoding="utf-8") if x.strip()]


def post(path, body, headers=None):
    req = urllib.request.Request(
        PROXY + path,
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json", "anthropic-version": "2023-06-01", **(headers or {})},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=60) as resp:
        return resp.status, resp.read().decode()


long_out = "R" * 3000
dup = "RAW-DUP-MARKER"
msgs = [
    {"role": "assistant", "content": [{"type": "tool_use", "id": "t1", "name": "Bash", "input": {"command": "ls"}}]},
    {"role": "user", "content": [
        {"type": "tool_result", "tool_use_id": "t1", "content": long_out},
        {"type": "tool_result", "tool_use_id": "t2", "content": dup},
        {"type": "tool_result", "tool_use_id": "t3", "content": dup},
    ]},
]
body = {"model": "claude-synthetic", "max_tokens": 64, "messages": msgs, "stream": False}

before = len(entries())
st, out = post("/raw/v1/messages", body)
raw_prompt = entries()[before:][-1]["prompt"]
print("RAW", {"st": st, "truncated": "bytes truncated" in raw_prompt, "long_present": long_out in raw_prompt,
              "dup_count": raw_prompt.count(dup), "note_in_response": "|" in out})

before = len(entries())
st, out = post("/open/v1/messages", body)
open_prompt = entries()[before:][-1]["prompt"]
print("OPEN", {"st": st, "truncated": "bytes truncated" in open_prompt, "long_present": long_out in open_prompt,
               "dup_count": open_prompt.count(dup), "dedup_note": "identical to the previous tool call result" in open_prompt})

before = len(entries())
echo_body = {
    "model": "claude-synthetic",
    "max_tokens": 64,
    "messages": [
        {"role": "assistant", "content": "Earlier prose.\n\nclaude-synthetic | 10 context | no rewrite"},
        {"role": "user", "content": "next"},
    ],
    "stream": False,
}
st, out = post("/v1/messages", echo_body)
strip_prompt = entries()[before:][-1]["prompt"]
print("STRIP", {"st": st, "echo_removed": "claude-synthetic | 10 context | no rewrite" not in strip_prompt,
                "prose_kept": "Earlier prose." in strip_prompt})
