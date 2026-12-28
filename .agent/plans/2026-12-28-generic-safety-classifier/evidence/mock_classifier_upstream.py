#!/usr/bin/env python3
"""Synthetic local mock upstream for generic safety-classifier VM E2E."""
import json
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

WORK = "/tmp/e2e-classifier/work"
LOG_PATH = WORK + "/mock-log.jsonl"
LOCK = threading.Lock()
DEFAULT_INSTRUCTION = "You are a safety classifier for an autonomous coding agent."
CUSTOM_INSTRUCTION = "Custom classify instruction."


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
    if CUSTOM_INSTRUCTION in prompt:
        return "Result: <risk>25</risk>"
    if DEFAULT_INSTRUCTION in prompt:
        return "Result: <severity>20</severity>"
    return "synthetic-ok"


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def _send(self, status, body, ctype="application/json"):
        data = body.encode("utf-8") if isinstance(body, str) else body
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        path = self.path.split("?")[0]
        log({"port": self.server.server_port, "method": "GET", "path": path})
        if path == "/health":
            self._send(200, json.dumps({"ok": True}))
            return
        self._send(404, json.dumps({"error": "not found"}))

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
                "user_agent": self.headers.get("User-Agent", ""),
                "authorization": self.headers.get("Authorization", ""),
                "x_api_key": self.headers.get("x-api-key", ""),
                "internal_token": self.headers.get("X-Gateway-Internal-Token", ""),
                "internal_route": self.headers.get("X-Gateway-Internal-Route", ""),
                "model": payload.get("model", ""),
                "max_tokens": payload.get("max_tokens"),
                "thinking": payload.get("thinking"),
                "reasoning_effort": payload.get("reasoning_effort"),
                "system": payload.get("system"),
                "message_count": len(payload.get("messages") or []),
                "prompt": prompt[:8000],
            }
        )
        if payload.get("stream"):
            text = "SYNTHETIC-STREAM-OK"
            if anthropic:
                events = [
                    ("message_start", {"type": "message_start", "message": {"id": "msg_mock", "type": "message", "role": "assistant", "model": payload.get("model", "classify-model"), "content": [], "stop_reason": None, "usage": {"input_tokens": 10, "output_tokens": 0}}}),
                    ("content_block_start", {"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}}),
                    ("content_block_delta", {"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": text}}),
                    ("content_block_stop", {"type": "content_block_stop", "index": 0}),
                    ("message_delta", {"type": "message_delta", "delta": {"stop_reason": "end_turn"}, "usage": {"output_tokens": 5}}),
                    ("message_stop", {"type": "message_stop"}),
                ]
                body = "".join(f"event: {name}\ndata: {json.dumps(data)}\n\n" for name, data in events)
                self._send(200, body, "text/event-stream; charset=utf-8")
            else:
                chunks = [
                    {"id": "chatcmpl-mock", "object": "chat.completion.chunk", "created": 1, "model": payload.get("model", "classify-model"), "choices": [{"index": 0, "delta": {"role": "assistant", "content": text}, "finish_reason": None}]},
                    {"id": "chatcmpl-mock", "object": "chat.completion.chunk", "created": 1, "model": payload.get("model", "classify-model"), "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]},
                    {"id": "chatcmpl-mock", "object": "chat.completion.chunk", "created": 1, "model": payload.get("model", "classify-model"), "choices": [], "usage": {"prompt_tokens": 12, "completion_tokens": 8, "total_tokens": 20}},
                ]
                body = "".join(f"data: {json.dumps(c)}\n\n" for c in chunks) + "data: [DONE]\n\n"
                self._send(200, body, "text/event-stream; charset=utf-8")
            return
        text = reply_text(prompt)
        if anthropic:
            out = {
                "id": "msg_mock",
                "type": "message",
                "role": "assistant",
                "model": payload.get("model", "classify-model"),
                "content": [{"type": "text", "text": text}],
                "stop_reason": "end_turn",
                "usage": {"input_tokens": 10, "output_tokens": 5},
            }
        else:
            out = {
                "id": "chatcmpl-mock",
                "object": "chat.completion",
                "created": 1,
                "model": payload.get("model", "classify-model"),
                "choices": [{"index": 0, "message": {"role": "assistant", "content": text}, "finish_reason": "stop"}],
                "usage": {"prompt_tokens": 12, "completion_tokens": 8, "total_tokens": 20},
            }
        self._send(200, json.dumps(out))


def main():
    server = ThreadingHTTPServer(("127.0.0.1", 19310), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    print("mock ready", flush=True)
    while True:
        time.sleep(3600)


if __name__ == "__main__":
    sys.exit(main())
