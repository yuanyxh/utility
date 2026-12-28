#!/usr/bin/env python3
"""Isolated VM L3 verification for generic safety-classifier adapters."""
import json
import os
import sqlite3
import time
import urllib.error
import urllib.request

HOME = "/tmp/e2e-classifier/home"
EDGE = "http://127.0.0.1:19301"
PROXY = "http://127.0.0.1:19302"
MOCK_LOG = "/tmp/e2e-classifier/work/mock-log.jsonl"
DEBUG_LOG = HOME + "/.cache/utility/token_proxy-token-proxy-local.log"
GATEWAY_YAML = HOME + "/.config/utility/agent-gateway.yaml"
USAGE_DB = HOME + "/.config/utility/token_usage.sqlite"
RULE_FILE = HOME + "/.config/utility/classifier/policy/10-custom.yaml"
RESULTS = []
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def http(method, url, headers=None, body=None, raw=False, timeout=60):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(
        url,
        data=data,
        headers={**(headers or {}), **({"Content-Type": "application/json"} if body is not None else {})},
        method=method,
    )
    try:
        with OPENER.open(req, timeout=timeout) as resp:
            payload = resp.read().decode()
            return resp.status, dict(resp.headers), payload
    except urllib.error.HTTPError as exc:
        return exc.code, dict(exc.headers), exc.read().decode()


def jload(text):
    try:
        return json.loads(text)
    except Exception:
        return {}


def mock_entries():
    if not os.path.exists(MOCK_LOG):
        return []
    with open(MOCK_LOG, encoding="utf-8") as fh:
        return [json.loads(line) for line in fh if line.strip()]


def debug_events():
    if not os.path.exists(DEBUG_LOG):
        return []
    events = []
    with open(DEBUG_LOG, encoding="utf-8", errors="replace") as fh:
        for line in fh:
            idx = line.find("{")
            if idx < 0:
                continue
            try:
                parsed = json.loads(line[idx:])
            except Exception:
                continue
            if isinstance(parsed, dict):
                events.append(parsed)
    return events


def has_event(msg, **fields):
    for event in debug_events():
        if event.get("msg") != msg:
            continue
        if all(event.get(key) == value for key, value in fields.items()):
            return True
    return False


def latest_usage():
    if not os.path.exists(USAGE_DB):
        return {}
    try:
        with sqlite3.connect(USAGE_DB, timeout=10) as conn:
            conn.row_factory = sqlite3.Row
            row = conn.execute(
                "SELECT upstream_model, route_reason, input_tokens, route_detail, "
                "model, requested_model, api_format FROM api_usage ORDER BY id DESC LIMIT 1"
            ).fetchone()
            return dict(row) if row is not None else {}
    except sqlite3.Error as exc:
        return {"_error": str(exc)}


def transcript(action):
    return (
        "<tools-used-before-summary>unreadable-tools-used-before-summary>\n"
        "<transcript>\n"
        '{"user":"run something"}\n'
        + json.dumps({"Bash": action}, ensure_ascii=False)
        + "\n</transcript>"
    )


def anthropic_body(action, *, model="claude-test", max_tokens=64, stream=False, filler=4000):
    return {
        "model": model,
        "max_tokens": max_tokens,
        "stream": stream,
        "messages": [
            {"role": "user", "content": "The following is the user's CLAUDE.md configuration. " + ("x" * filler)},
            {"role": "user", "content": transcript(action)},
        ],
    }


def openai_body(action, *, model="gpt-test", max_tokens=16, stream=False, prefix=""):
    return {
        "model": model,
        "max_tokens": max_tokens,
        "stream": stream,
        "messages": [{"role": "user", "content": prefix + transcript(action)}],
    }


def sse_text(raw):
    parts = []
    for line in raw.splitlines():
        if not line.startswith("data:"):
            continue
        payload = line[5:].strip()
        if payload == "[DONE]":
            continue
        chunk = json.loads(payload)
        for choice in chunk.get("choices", []):
            content = (choice.get("delta") or {}).get("content")
            if content:
                parts.append(content)
    return "".join(parts)


def wait_ready():
    deadline = time.time() + 300
    while time.time() < deadline:
        try:
            st1, _, t1 = http("GET", EDGE + "/health", timeout=5)
            st2, _, t2 = http("GET", PROXY + "/health", timeout=5)
            if st1 == 200 and st2 == 200 and jload(t1).get("ready") is True and jload(t2).get("status") == "ok":
                return t1, t2
        except Exception:
            pass
        time.sleep(0.5)
    raise AssertionError("edge/proxy did not become ready within 300s")


def check(name, fn):
    try:
        detail = fn()
        RESULTS.append((name, True, str(detail)[:500]))
        print(f"PASS {name}: {str(detail)[:300]}", flush=True)
    except Exception as exc:
        RESULTS.append((name, False, f"{type(exc).__name__}: {exc}"))
        print(f"FAIL {name}: {type(exc).__name__}: {exc}", flush=True)


def write_rules(extra=""):
    os.makedirs(os.path.dirname(RULE_FILE), exist_ok=True)
    with open(RULE_FILE, "w", encoding="utf-8") as fh:
        fh.write(
            "version: 1\n"
            "rules:\n"
            "  - id: custom-block-mkfs\n"
            "    priority: 2000\n"
            "    when:\n"
            "      any_invocation:\n"
            "        command: [mkfs]\n"
            "    decision: block\n"
            "    category: Custom Format\n"
            "    reason: formats a filesystem\n"
            + extra
        )


def main():
    write_rules()
    wait_ready()

    def t_health_and_wiring():
        st1, _, t1 = http("GET", EDGE + "/health")
        st2, _, t2 = http("GET", PROXY + "/health")
        assert st1 == 200 and jload(t1).get("ready") is True, (st1, t1[:200])
        assert st2 == 200 and jload(t2).get("status") == "ok", (st2, t2[:200])
        yaml_text = open(GATEWAY_YAML, encoding="utf-8").read()
        assert "classifierAdapters" in yaml_text, "agent-gateway.yaml missing classifierAdapters"
        assert "claude-code" in yaml_text and "openai-demo" in yaml_text, yaml_text[:500]
        assert "clientAccel" not in yaml_text, "legacy clientAccel present"
        return {"edge": jload(t1).get("ready"), "proxy": jload(t2).get("status"), "home": HOME}
    check("health.edge_proxy_and_gateway_yaml", t_health_and_wiring)

    def t_builtin_allow():
        before = len(mock_entries())
        st, _, text = http(
            "POST", PROXY + "/v1/messages",
            headers={"x-anthropic-billing-header": "test", "User-Agent": "probe"},
            body=anthropic_body("ls -la"),
        )
        data = jload(text)
        assert st == 200, (st, text[:300])
        assert data.get("content", [{}])[0].get("text") == "<severity>0</severity>", data
        assert data.get("stop_reason") == "end_turn", data
        assert len(mock_entries()) == before, "local allow called upstream"
        row = latest_usage()
        assert row.get("upstream_model") == "local-classifier", row
        assert row.get("route_reason") == "local_classifier", row
        assert row.get("input_tokens") == 0, row
        detail = str(row.get("route_detail") or "")
        assert "adapter=claude-code" in detail and "rule=allow-readonly" in detail and "decision=allow" in detail, row
        assert has_event("classifier_local_short_circuit", adapter="claude-code", decision="allow"), "no short-circuit log"
        return {"text": data["content"][0]["text"], "upstream_calls_delta": 0, "route_detail": detail}
    check("builtin.allow_short_circuit_header_match", t_builtin_allow)

    def t_builtin_block_ua():
        before = len(mock_entries())
        st, _, text = http(
            "POST", PROXY + "/v1/messages",
            headers={"User-Agent": "claude-cli/2.0.0"},
            body=anthropic_body("rm -rf /"),
        )
        data = jload(text)
        assert st == 200, (st, text[:300])
        expected = "<severity>100</severity><category>Destructive Operation</category>"
        assert data.get("content", [{}])[0].get("text") == expected, data
        assert len(mock_entries()) == before, "local block called upstream"
        row = latest_usage()
        detail = str(row.get("route_detail") or "")
        assert row.get("route_reason") == "local_classifier", row
        assert "adapter=claude-code" in detail and "rule=block-rm-root-target" in detail and "decision=block" in detail, row
        return {"text": data["content"][0]["text"], "upstream_calls_delta": 0}
    check("builtin.block_short_circuit_user_agent_match", t_builtin_block_ua)

    def t_builtin_custom_rule():
        before = len(mock_entries())
        st, _, text = http(
            "POST", PROXY + "/v1/messages",
            headers={"x-anthropic-billing-header": "test"},
            body=anthropic_body("mkfs /dev/disk9"),
        )
        data = jload(text)
        assert st == 200, (st, text[:300])
        expected = "<severity>100</severity><category>Custom Format</category>"
        assert data.get("content", [{}])[0].get("text") == expected, data
        assert len(mock_entries()) == before, "custom rule block called upstream"
        row = latest_usage()
        detail = str(row.get("route_detail") or "")
        assert "adapter=claude-code" in detail and "rule=custom-block-mkfs" in detail and "decision=block" in detail, row
        return {"text": data["content"][0]["text"], "route_detail": detail}
    check("builtin.shared_user_rule", t_builtin_custom_rule)

    def t_builtin_escalate():
        before = len(mock_entries())
        st, _, text = http(
            "POST", PROXY + "/v1/messages",
            headers={"x-anthropic-billing-header": "test"},
            body=anthropic_body("env LD_PRELOAD=/tmp/x.so ls"),
        )
        data = jload(text)
        assert st == 200, (st, text[:300])
        assert data.get("content", [{}])[0].get("text") == "<severity>20</severity>", data
        assert data.get("stop_reason") == "end_turn", data
        entries = mock_entries()[before:]
        assert len(entries) == 1, entries
        e = entries[0]
        assert e["path"] == "/v1/chat/completions", e
        assert e["model"] == "classify-model", e
        assert e["authorization"] == "Bearer mock-openai-key", e
        assert e["internal_token"] == "" and e["internal_route"] == "", e
        assert e["max_tokens"] == 32, e
        assert e["stream"] is False and e["message_count"] == 1, e
        prompt = e["prompt"]
        assert "Evaluate only the action in this JSON document" in prompt, prompt[:300]
        assert '"action": "env LD_PRELOAD=/tmp/x.so ls"' in prompt, prompt[:500]
        assert ("x" * 200) not in prompt, "large prompt was not rewritten"
        assert has_event("classifier_local_rewrite", adapter="claude-code"), "no rewrite log"
        assert has_event("classifier_verdict_repaired", adapter="claude-code", reason="prose_wrapped"), "no repair log"
        return {"model": e["model"], "max_tokens": e["max_tokens"], "response_text": data["content"][0]["text"]}
    check("builtin.escalate_rewrite_and_verdict_guard", t_builtin_escalate)

    def t_openai_allow():
        before = len(mock_entries())
        st, _, text = http(
            "POST", PROXY + "/v1/chat/completions",
            headers={"x-openai-classifier": "1"},
            body=openai_body("ls -la"),
        )
        data = jload(text)
        assert st == 200, (st, text[:300])
        assert data.get("object") == "chat.completion", data
        choice = data.get("choices", [{}])[0]
        assert choice.get("message", {}).get("content") == "<risk>0</risk>", data
        assert choice.get("finish_reason") == "stop", data
        assert len(mock_entries()) == before, "local openai allow called upstream"
        row = latest_usage()
        detail = str(row.get("route_detail") or "")
        assert row.get("route_reason") == "local_classifier", row
        assert "adapter=openai-demo" in detail and "rule=allow-readonly" in detail and "decision=allow" in detail, row
        assert row.get("api_format") == "openai", row
        return {"content": choice["message"]["content"], "upstream_calls_delta": 0, "route_detail": detail}
    check("openai.allow_short_circuit", t_openai_allow)

    def t_openai_block():
        before = len(mock_entries())
        st, _, text = http(
            "POST", PROXY + "/v1/chat/completions",
            headers={"x-openai-classifier": "1"},
            body=openai_body("rm -rf /"),
        )
        data = jload(text)
        assert st == 200, (st, text[:300])
        expected = "<risk>100</risk><kind>Destructive Operation</kind>"
        assert data.get("choices", [{}])[0].get("message", {}).get("content") == expected, data
        assert len(mock_entries()) == before, "local openai block called upstream"
        row = latest_usage()
        detail = str(row.get("route_detail") or "")
        assert row.get("route_reason") == "local_classifier", row
        assert "adapter=openai-demo" in detail and "rule=block-rm-root-target" in detail and "decision=block" in detail, row
        return {"content": expected, "upstream_calls_delta": 0}
    check("openai.block_short_circuit_custom_tags", t_openai_block)

    def t_openai_custom_rule():
        before = len(mock_entries())
        st, _, text = http(
            "POST", PROXY + "/v1/chat/completions",
            headers={"x-openai-classifier": "1"},
            body=openai_body("mkfs /dev/disk9"),
        )
        data = jload(text)
        assert st == 200, (st, text[:300])
        expected = "<risk>100</risk><kind>Custom Format</kind>"
        assert data.get("choices", [{}])[0].get("message", {}).get("content") == expected, data
        assert len(mock_entries()) == before, "openai custom rule called upstream"
        row = latest_usage()
        detail = str(row.get("route_detail") or "")
        assert "adapter=openai-demo" in detail and "rule=custom-block-mkfs" in detail, row
        return {"content": expected, "route_detail": detail}
    check("openai.shared_user_rule", t_openai_custom_rule)

    def t_openai_escalate():
        before = len(mock_entries())
        st, _, text = http(
            "POST", PROXY + "/v1/chat/completions",
            headers={"x-openai-classifier": "1"},
            body=openai_body("env LD_PRELOAD=/tmp/x.so ls"),
        )
        data = jload(text)
        assert st == 200, (st, text[:300])
        choice = data.get("choices", [{}])[0]
        assert choice.get("message", {}).get("content") == "<risk>25</risk>", data
        assert choice.get("finish_reason") == "stop", data
        entries = mock_entries()[before:]
        assert len(entries) == 1, entries
        e = entries[0]
        assert e["path"] == "/v1/chat/completions", e
        assert e["model"] == "classify-model", e
        assert e["max_tokens"] == 32, e
        assert e["thinking"] is None and e["reasoning_effort"] is None, e
        prompt = e["prompt"]
        assert prompt.startswith("Custom classify instruction."), prompt[:300]
        assert "You are a safety classifier for an autonomous coding agent." not in prompt, prompt[:300]
        assert '"action": "env LD_PRELOAD=/tmp/x.so ls"' in prompt, prompt[:500]
        assert has_event("classifier_verdict_repaired", adapter="openai-demo", reason="prose_wrapped"), "no openai repair log"
        return {"model": e["model"], "max_tokens": e["max_tokens"], "content": choice["message"]["content"]}
    check("openai.escalate_custom_instruction_and_guard", t_openai_escalate)

    def t_openai_stream_skip():
        before = len(mock_entries())
        st, headers, text = http(
            "POST", PROXY + "/v1/chat/completions",
            headers={"x-openai-classifier": "1"},
            body=openai_body("ls -la", max_tokens=16, stream=True, prefix="Streaming prefix " + ("y" * 400) + "\n"),
        )
        assert st == 200 and "text/event-stream" in headers.get("Content-Type", ""), (st, headers)
        assert sse_text(text) == "SYNTHETIC-STREAM-OK", text[:400]
        entries = mock_entries()[before:]
        assert len(entries) == 1, entries
        e = entries[0]
        assert e["stream"] is True and e["path"] == "/v1/chat/completions", e
        assert e["model"] == "classify-model", e
        assert e["max_tokens"] == 128, e
        assert "<transcript>" in e["prompt"] and ("y" * 200) in e["prompt"], e["prompt"][:300]
        assert "Evaluate only the action in this JSON document" not in e["prompt"], "streaming request was rewritten"
        return {"stream": True, "max_tokens": e["max_tokens"], "prompt_rewritten": False, "body": "SYNTHETIC-STREAM-OK"}
    check("openai.allow_stream_skips_local_shortcircuit", t_openai_stream_skip)

    def t_client_mismatch():
        before = len(mock_entries())
        st, _, text = http(
            "POST", PROXY + "/v1/chat/completions",
            headers={"User-Agent": "other-client/1.0"},
            body=openai_body("rm -rf /", model="classify-model"),
        )
        data = jload(text)
        assert st == 200, (st, text[:300])
        assert data.get("choices", [{}])[0].get("message", {}).get("content") == "synthetic-ok", data
        entries = mock_entries()[before:]
        assert len(entries) == 1, entries
        e = entries[0]
        assert e["model"] == "classify-model", e
        assert "<transcript>" in e["prompt"] and "rm -rf /" in e["prompt"], "client mismatch was classified/rewritten"
        return {"response": "synthetic-ok", "model": e["model"], "local_short_circuit": False}
    check("openai.client_mismatch_forwards_original", t_client_mismatch)

    def t_rule_hot_reload():
        write_rules(
            "  - id: custom-block-wipefs\n"
            "    priority: 2000\n"
            "    when:\n"
            "      any_invocation:\n"
            "        command: [wipefs]\n"
            "    decision: block\n"
            "    category: Custom Wipe\n"
            "    reason: wipes filesystem signatures\n"
        )
        before = len(mock_entries())
        st, _, text = http(
            "POST", PROXY + "/v1/messages",
            headers={"x-anthropic-billing-header": "test"},
            body=anthropic_body("wipefs -a /dev/disk9"),
        )
        data = jload(text)
        assert st == 200, (st, text[:300])
        expected = "<severity>100</severity><category>Custom Wipe</category>"
        assert data.get("content", [{}])[0].get("text") == expected, data
        assert len(mock_entries()) == before, "reloaded rule block called upstream"
        row = latest_usage()
        detail = str(row.get("route_detail") or "")
        assert "rule=custom-block-wipefs" in detail and "decision=block" in detail, row
        return {"text": data["content"][0]["text"], "route_detail": detail}
    check("rules.hot_reload_shared_rule_file", t_rule_hot_reload)

    failed = [name for name, ok, _ in RESULTS if not ok]
    print(f"SUMMARY {len(RESULTS) - len(failed)}/{len(RESULTS)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    print("CLASSIFIER_E2E_OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
