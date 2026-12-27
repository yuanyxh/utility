#!/usr/bin/env python3
"""Synthetic local mock: OpenAI/Anthropic upstream, pages and RSS feed."""
import json
import re
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

WORK = "/tmp/e2e-route/work"
LOG_PATH = WORK + "/mock-log.jsonl"
LOCK = threading.Lock()


def log(entry):
    with LOCK:
        with open(LOG_PATH, "a", encoding="utf-8") as fh:
            fh.write(json.dumps(entry, ensure_ascii=False) + "\n")


def prompt_text(payload):
    parts = []
    system = payload.get("system")
    if isinstance(system, str):
        parts.append(system)
    elif isinstance(system, list):
        for block in system:
            if isinstance(block, dict) and block.get("type") == "text":
                parts.append(str(block.get("text", "")))
    for msg in payload.get("messages") or []:
        if not isinstance(msg, dict):
            continue
        content = msg.get("content")
        if isinstance(content, str):
            parts.append(content)
        elif isinstance(content, list):
            for block in content:
                if isinstance(block, dict):
                    if block.get("type") == "text":
                        parts.append(str(block.get("text", "")))
                    elif block.get("type") == "tool_result":
                        parts.append(str(block.get("content", "")))
                    elif block.get("type") == "tool_use":
                        parts.append(json.dumps(block.get("input", {})))
                elif isinstance(block, str):
                    parts.append(block)
    return "\n".join(parts)


def reply_text(prompt):
    if "You are a technical editor." in prompt:
        idx = re.findall(r"^\[(\d+)\] Title:", prompt, re.M) or re.findall(r"^\[(\d+)\]", prompt, re.M)
        if not idx:
            idx = ["0"]
        return json.dumps(
            {
                "items": [
                    {
                        "index": int(i),
                        "title_translation": "Synthetic translated title",
                        "summary": "Synthetic summary of the article.",
                        "keep_reason": "Synthetic keep reason",
                    }
                    for i in idx
                ]
            }
        )
    if "You are a technical headline translator." in prompt:
        idx = re.findall(r"^\[(\d+)\]", prompt, re.M) or ["0"]
        return json.dumps(
            {"items": [{"index": int(i), "title_translation": "Synthetic translated title"} for i in idx]}
        )
    if "Score anchors" in prompt or "general content quality discriminator" in prompt or "通用内容质量判别器" in prompt or "质量判别器" in prompt:
        if "正文：\n" in prompt:
            body = prompt.split("正文：\n", 1)[-1]
        elif "正文:\n" in prompt:
            body = prompt.split("正文:\n", 1)[-1]
        else:
            body = prompt.split("Body:\n", 1)[-1] if "Body:\n" in prompt else prompt
        quote = " ".join(body.split())[:60].strip()
        if len(quote) < 8:
            quote = "synthetic content quote"
        return json.dumps(
            {
                "kind": "article",
                "category": "text",
                "form": "article",
                "gates": {"analysis": True, "mechanism": True, "evidence": True, "value": True},
                "evidence": [
                    {"gate": name, "quote": quote}
                    for name in ("analysis", "mechanism", "evidence", "value")
                ],
                "type_checks": {},
                "type_hits": [],
                "dimensions": {
                    "depth": 80,
                    "originality": 80,
                    "evidence": 80,
                    "density": 80,
                    "actionability": 80,
                },
                "reasons": ["Synthetic quality reason."],
                "deduction": "",
            }
        )
    if "preprocessing a batch of memory facts" in prompt or "produced by batched aggregation" in prompt:
        return json.dumps(
            {
                "groups": [
                    {
                        "topic": "Synthetic cache expiry retry",
                        "facts": "Synthetic cache expires; retry in batches of 10 with exponential backoff.",
                        "tags": ["tech"],
                        "retain": True,
                    }
                ]
            }
        )
    if "Extract 3-" in prompt or "Noun-form keywords" in prompt:
        return json.dumps({"keywords": ["synthetic", "cache", "retry"]})
    if "Decide whether the memory topic below" in prompt:
        return json.dumps({"action": "new", "target": "", "reason": "synthetic new topic"})
    if "Turn the memory facts below into a high-quality knowledge note" in prompt:
        return json.dumps(
            {
                "dir": "tech",
                "title": "Synthetic cache retry note",
                "content": (
                    "## Overview\n\n"
                    "Synthetic cache expiry was measured on a controlled test cluster. When the synthetic cache expires, "
                    "the client retries in batches of ten with exponential backoff and jitter, capping each wait at thirty seconds.\n\n"
                    "## Implementation details\n\n"
                    "Each batch remembers the last cursor, retries only idempotent operations, and records a structured "
                    "metric for every attempt. Operators can inspect the retry histogram to select a safe batch size.\n\n"
                    "## Conclusion\n\n"
                    "Batch retry with exponential backoff is the recommended default for the synthetic cache path, with a "
                    "documented fallback to single retries when the operation is not idempotent."
                ),
            }
        )
    if "Add the memory facts below to an existing knowledge note" in prompt:
        return json.dumps(
            {
                "action": "merge",
                "title": "Synthetic addition",
                "content": (
                    "Synthetic added detail: the retry batch size is ten, the backoff cap is thirty seconds, and every "
                    "attempt emits a structured metric so operators can review duplicate rates and adjust the configuration."
                ),
                "supersedes": False,
            }
        )
    if "You judge the quality of knowledge-base memories" in prompt:
        return json.dumps({"judge": "keep", "reason": "synthetic keep"})
    if '"candidates"' in prompt and '"norms"' in prompt:
        return json.dumps({"candidates": [], "norms": []})
    if "You expand an index page." in prompt:
        return json.dumps({"links": []})
    return "synthetic-ok"


FEED = """<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0"><channel>
<title>Synthetic Feed</title><link>http://127.0.0.1:19311/</link><description>Synthetic feed for e2e</description>
<item><title>Synthetic cache retry article</title><link>http://127.0.0.1:19310/article/1</link>
<guid>http://127.0.0.1:19310/article/1</guid><pubDate>{date}</pubDate>
<description>Synthetic cache invalidation retries in batches.</description></item>
<item><title>Synthetic operation checklist</title><link>http://127.0.0.1:19310/article/2</link>
<guid>http://127.0.0.1:19310/article/2</guid><pubDate>{date}</pubDate>
<description>Synthetic deployment checklist with health checks.</description></item>
</channel></rss>
"""


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def _send(self, status, body, ctype="application/json", extra=None):
        data = body.encode("utf-8") if isinstance(body, str) else body
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        for key, value in (extra or {}).items():
            self.send_header(key, value)
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        path = self.path.split("?")[0]
        log({"port": self.server.server_port, "method": "GET", "path": path, "accept_encoding": self.headers.get("Accept-Encoding", "")})
        if path == "/health":
            self._send(200, json.dumps({"ok": True}))
            return
        if path == "/feed.xml":
            now = time.strftime("%a, %d %b %Y %H:%M:%S +0000", time.gmtime())
            self._send(200, FEED.replace("{date}", now), "application/rss+xml; charset=utf-8")
            return
        if path == "/page-js":
            html = (
                "<!doctype html><html><head><title>JS Page</title></head><body>"
                "<div id='app'>loading</div>"
                "<script>setTimeout(function(){document.getElementById('app').textContent='RENDER-E2E-MARKER';}, 200);</script>"
                "</body></html>"
            )
            self._send(200, html, "text/html; charset=utf-8")
            return
        if path.startswith("/article/"):
            title = "Synthetic cache retry article" if path.endswith("1") else "Synthetic operation checklist"
            if path.endswith("1"):
                paras = [
                    "Synthetic cache expiry was measured on a controlled test cluster. When the synthetic cache expires, the client retries in batches of ten with exponential backoff and jitter, capping each wait at thirty seconds.",
                    "The investigation compared fixed retry intervals against exponential backoff. Fixed intervals produced duplicate bursts and overloaded the synthetic origin, while backoff reduced duplicate requests by seventy percent in the synthetic workload.",
                    "Implementation details: each batch remembers the last cursor, retries only idempotent operations, and records a structured metric for every attempt. Operators can inspect the retry histogram to select a safe batch size.",
                    "Conclusion: batch retry with exponential backoff is the recommended default for the synthetic cache path, with a documented fallback to single retries when the operation is not idempotent.",
                ]
            else:
                paras = [
                    "Synthetic deployment checklist: verify the health endpoint returns a successful status, confirm the wheel version matches the release manifest, and rotate the dummy token before enabling traffic.",
                    "Each deployment step records a trace identifier and a timestamp. If any step fails, stop the rollout, preserve logs, and roll back to the previous synthetic release artifact.",
                    "The checklist also covers cache warm-up, queue draining, and a read-only smoke test that exercises the recall endpoint with synthetic keys. This validates routing without touching production data.",
                    "After completion, archive the deployment record and verify that the scheduler has registered its periodic jobs. Keep the verification evidence with the release notes for audit.",
                ]
            body = "".join(f"<p>{p}</p>" for p in paras)
            html = (
                f"<!doctype html><html><head><title>{title}</title></head><body>"
                f"<article><h1>{title}</h1>{body}</article></body></html>"
            )
            self._send(200, html, "text/html; charset=utf-8")
            return
        self._send(404, json.dumps({"error": "not found"}), "application/json")

    def do_POST(self):
        length = int(self.headers.get("content-length", "0"))
        raw = self.rfile.read(length) if length else b"{}"
        try:
            payload = json.loads(raw or b"{}")
        except Exception:
            payload = {}
        path = self.path.split("?")[0]
        anthropic = path.endswith("/messages")
        prompt = prompt_text(payload)
        log(
            {
                "port": self.server.server_port,
                "method": "POST",
                "path": path,
                "anthropic": anthropic,
                "stream": bool(payload.get("stream")),
                "accept_encoding": self.headers.get("Accept-Encoding", ""),
                "user_agent": self.headers.get("User-Agent", ""),
                "x_gateway_profile": self.headers.get("X-Gateway-Profile", ""),
                "authorization": self.headers.get("Authorization", ""),
                "x_api_key": self.headers.get("x-api-key", ""),
                "internal_token": self.headers.get("X-Gateway-Internal-Token", ""),
                "internal_route": self.headers.get("X-Gateway-Internal-Route", ""),
                "tenant_header": self.headers.get("x-tenant-id", ""),
                "model": payload.get("model", ""),
                "max_tokens": payload.get("max_tokens"),
                "thinking": payload.get("thinking"),
                "reasoning_effort": payload.get("reasoning_effort"),
                "prompt": prompt[:8000],
            }
        )
        text = reply_text(prompt)
        if path.startswith("/model/"):
            # Explicit test route: content comes from queryless marker in header
            text = self.headers.get("X-Mock-Reply", text)
        if payload.get("stream"):
            if anthropic:
                events = [
                    ("message_start", {"type": "message_start", "message": {"id": "msg_mock", "type": "message", "role": "assistant", "model": payload.get("model", "classifier-synthetic"), "content": [], "stop_reason": None, "usage": {"input_tokens": 10, "output_tokens": 0, "cache_read_input_tokens": 2, "cache_creation_input_tokens": 1}}}),
                    ("content_block_start", {"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}}),
                    ("content_block_delta", {"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": text[:10]}}),
                    ("content_block_delta", {"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": text[10:]}}),
                    ("content_block_stop", {"type": "content_block_stop", "index": 0}),
                    ("message_delta", {"type": "message_delta", "delta": {"stop_reason": "end_turn"}, "usage": {"output_tokens": 5}}),
                    ("message_stop", {"type": "message_stop"}),
                ]
                body = "".join(f"event: {name}\ndata: {json.dumps(data)}\n\n" for name, data in events)
                self._send(200, body, "text/event-stream; charset=utf-8")
            else:
                chunks = [
                    {"id": "chatcmpl-mock", "object": "chat.completion.chunk", "created": 1, "model": payload.get("model", "synthetic-model"), "choices": [{"index": 0, "delta": {"role": "assistant", "content": text[:10]}, "finish_reason": None}]},
                    {"id": "chatcmpl-mock", "object": "chat.completion.chunk", "created": 1, "model": payload.get("model", "synthetic-model"), "choices": [{"index": 0, "delta": {"content": text[10:]}, "finish_reason": None}]},
                    {"id": "chatcmpl-mock", "object": "chat.completion.chunk", "created": 1, "model": payload.get("model", "synthetic-model"), "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]},
                    {"id": "chatcmpl-mock", "object": "chat.completion.chunk", "created": 1, "model": payload.get("model", "synthetic-model"), "choices": [], "usage": {"prompt_tokens": 12, "completion_tokens": 8, "total_tokens": 20, "prompt_tokens_details": {"cached_tokens": 2}}},
                ]
                body = "".join(f"data: {json.dumps(c)}\n\n" for c in chunks) + "data: [DONE]\n\n"
                self._send(200, body, "text/event-stream; charset=utf-8")
            return
        if anthropic:
            out = {
                "id": "msg_mock",
                "type": "message",
                "role": "assistant",
                "model": payload.get("model", "classifier-synthetic"),
                "content": [{"type": "text", "text": text}],
                "stop_reason": "end_turn",
                "usage": {"input_tokens": 10, "output_tokens": 5, "cache_read_input_tokens": 2, "cache_creation_input_tokens": 1},
            }
        else:
            out = {
                "id": "chatcmpl-mock",
                "object": "chat.completion",
                "created": 1,
                "model": payload.get("model", "synthetic-model"),
                "choices": [{"index": 0, "message": {"role": "assistant", "content": text}, "finish_reason": "stop"}],
                "usage": {"prompt_tokens": 12, "completion_tokens": 8, "total_tokens": 20, "prompt_tokens_details": {"cached_tokens": 2}},
            }
        self._send(200, json.dumps(out), "application/json")


def main():
    api = ThreadingHTTPServer(("127.0.0.1", 19310), Handler)
    feed = ThreadingHTTPServer(("127.0.0.1", 19311), Handler)
    threading.Thread(target=api.serve_forever, daemon=True).start()
    threading.Thread(target=feed.serve_forever, daemon=True).start()
    print("mock ready", flush=True)
    while True:
        time.sleep(3600)


if __name__ == "__main__":
    sys.exit(main())
