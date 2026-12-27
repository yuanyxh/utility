#!/usr/bin/env python3
"""Isolated VM L3 verification for model-name routing through the local proxy."""
from decimal import Decimal
import json
import os
import re
import subprocess
import time
import urllib.error
import urllib.request

EDGE = "http://127.0.0.1:19301"
PROXY = "http://127.0.0.1:19302"
MOCK_LOG = "/tmp/e2e-route/work/mock-log.jsonl"
DEBUG_LOG = "/tmp/e2e-route/home/.cache/utility/debug.log"
RESULTS = []


def http(method, url, headers=None, body=None, raw=False, timeout=60):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(
        url, data=data,
        headers={**(headers or {}), **({"Content-Type": "application/json"} if body is not None else {})},
        method=method,
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            payload = resp.read().decode()
            return resp.status, dict(resp.headers), payload if raw else payload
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


def mcp_rpc(method, params=None):
    body = {"jsonrpc": "2.0", "id": 1, "method": method}
    if params is not None:
        body["params"] = params
    status, headers, raw = http(
        "POST", EDGE + "/mcp", {"Accept": "application/json, text/event-stream"},
        body,
    )
    if status != 200:
        raise AssertionError(f"mcp http {status}: {raw[:200]}")
    if headers.get("content-type", "").startswith("text/event-stream"):
        for line in raw.splitlines():
            if line.startswith("data:"):
                return json.loads(line[5:].strip())
        raise AssertionError("no sse data")
    return json.loads(raw)


def mcp_call(name, args):
    out = mcp_rpc("tools/call", {"name": name, "arguments": args})
    result = out.get("result", {})
    texts = [c.get("text", "") for c in result.get("content", []) if c.get("type") == "text"]
    text = texts[0] if texts else ""
    try:
        parsed = json.loads(text)
    except Exception:
        parsed = text
    return parsed


def internal_token():
    out = subprocess.check_output(["ps", "-axo", "pid,command"], text=True)
    for line in out.splitlines():
        if "agent_gateway.services.proxy.token_proxy" in line:
            pid = line.strip().split()[0]
            env = subprocess.check_output(["ps", "eww", "-p", pid], text=True)
            match = re.search(r"GATEWAY_INTERNAL_TOKEN=([^\s]+)", env)
            if match:
                return match.group(1)
    return ""


def check(name, fn):
    try:
        detail = fn()
        RESULTS.append((name, True, str(detail)[:500]))
        print(f"PASS {name}: {str(detail)[:300]}", flush=True)
    except Exception as exc:
        RESULTS.append((name, False, f"{type(exc).__name__}: {exc}"))
        print(f"FAIL {name}: {type(exc).__name__}: {exc}", flush=True)


def main():
    mcp_rpc("initialize", {"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "route-e2e", "version": "1"}})
    token = internal_token()
    baseline = mcp_call("usage_cost", {"days": 0})
    base_model = next((m for m in (baseline.get("models", []) if isinstance(baseline, dict) else []) if m.get("model") == "anthro-flash"), None)
    base = {k: (base_model or {}).get(k, 0) for k in ("requests", "input_tokens", "output_tokens", "cache_read_tokens", "cache_write_tokens")}
    base_cost = Decimal(str((base_model or {}).get("cost") or "0"))

    def t_health():
        st1, _, t1 = http("GET", EDGE + "/health")
        st2, _, t2 = http("GET", PROXY + "/health")
        assert st1 == 200 and jload(t1).get("ready") is True, (st1, t1[:200])
        assert st2 == 200 and jload(t2).get("status") == "ok", (st2, t2[:200])
        return "edge/proxy ready"
    check("health.edge_proxy", t_health)

    def t_startup_order():
        text = open(DEBUG_LOG, encoding="utf-8", errors="replace").read()
        ti = text.find("[TokenProxy]")
        mi = text.find("[MCP]")
        assert ti >= 0 and mi >= 0 and ti < mi, (ti, mi)
        return f"proxy_log_index={ti} mcp_log_index={mi}"
    check("startup.proxy_before_mcp", t_startup_order)

    def t_internal_token_env():
        assert token, "GATEWAY_INTERNAL_TOKEN missing from proxy env"
        return f"token_len={len(token)}"
    check("runtime.internal_token_shared", t_internal_token_env)

    def t_mcp_memory():
        added = mcp_call("remember", {
            "content": "Synthetic cache expiry retries in batches of ten with exponential backoff for routing verification.",
            "context": "Synthetic isolated model-routing verification.",
        })
        assert isinstance(added, dict) and (added.get("memory_id") or added.get("id")), added
        recalled = mcp_call("recall", {"keywords": ["synthetic", "cache", "expiry"], "limit": 5})
        assert isinstance(recalled, (dict, list)) and "synthetic" in json.dumps(recalled).lower(), recalled
        return {"remember": added.get("memory_id") or added.get("id"), "recall": "ok"}
    check("mcp.memory_with_proxy_llm_config", t_mcp_memory)

    def t_llm_chat():
        before = len(mock_entries())
        st, _, text = http("POST", EDGE + "/api/llm/chat", body={"prompt": "ROUTE-CHECK-LLM", "label": "e2e"})
        entries = mock_entries()[before:]
        assert st == 200 and "synthetic-ok" in text, (st, text[:300])
        assert entries, "no upstream call"
        e = entries[-1]
        assert e["path"] == "/v1/chat/completions", e
        assert e["model"] == "mimo-v2.6-flash", e
        assert e["authorization"] == "Bearer mock-openai-key", e
        assert e["internal_token"] == "" and e["internal_route"] == "" and e["tenant_header"] == "", e
        return {"path": e["path"], "model": e["model"], "auth": e["authorization"], "internal_headers": "stripped"}
    check("llm.chat_routes_by_model_name", t_llm_chat)

    def t_rest_summarize():
        before = len(mock_entries())
        st, _, text = http("POST", EDGE + "/api/summarize", body={
            "text": "Synthetic paragraph describing cache expiry and bounded retry batches for end-to-end validation.",
            "instruction": "Summarize", "max_tokens": 128,
        })
        entries = mock_entries()[before:]
        assert st == 200 and "synthetic-ok" in text, (st, text[:300])
        assert entries and entries[-1]["model"] == "mimo-v2.6-flash", entries[-1] if entries else None
        return {"status": st, "model": entries[-1]["model"]}
    check("llm.summarize_via_proxy", t_rest_summarize)

    def t_rest_quality():
        text_body = (
            "Synthetic cache expiry was measured on a controlled test cluster. When the synthetic cache expires, the client retries in batches of ten with exponential backoff and jitter, capping each wait at thirty seconds.\n\n"
            "The investigation compared fixed retry intervals against exponential backoff. Fixed intervals produced duplicate bursts and overloaded the synthetic origin, while backoff reduced duplicate requests by seventy percent in the synthetic workload.\n\n"
            "Implementation details: each batch remembers the last cursor, retries only idempotent operations, and records a structured metric for every attempt. Operators can inspect the retry histogram to select a safe batch size.\n\n"
            "Conclusion: batch retry with exponential backoff is the recommended default for the synthetic cache path, with a documented fallback to single retries when the operation is not idempotent.\n\n"
            f"Verification nonce: {time.time_ns()}."
        )
        before = len(mock_entries())
        st, _, text = http("POST", EDGE + "/api/quality/score", body={
            "text": text_body, "title": "Synthetic article", "source": "synthetic",
        })
        out = jload(text)
        entries = mock_entries()[before:]
        assert st == 200 and out.get("engine") == "llm" and (out.get("score") or 0) >= 60, (st, out)
        assert entries and entries[-1]["model"] == "mimo-v2.6-flash", entries
        return {"status": st, "engine": out.get("engine"), "score": out.get("score"), "model": entries[-1]["model"]}
    check("llm.quality_via_proxy", t_rest_quality)

    def t_raw_translation_shape():
        before = len(mock_entries())
        st, _, text = http("POST", PROXY + "/raw/v1/chat/completions", headers={
            "X-Gateway-Internal-Token": token,
            "X-Gateway-Internal-Route": "strict",
        }, body={
            "model": "mimo-v2.6-flash",
            "messages": [{"role": "user", "content": "SYNTHETIC translate request"}],
            "thinking": {"type": "enabled"},
            "reasoning_effort": "low",
        })
        out = jload(text)
        entries = mock_entries()[before:]
        assert st == 200 and "synthetic-ok" in json.dumps(out), (st, text[:300])
        e = entries[-1]
        assert e["model"] == "mimo-v2.6-flash" and e["authorization"] == "Bearer mock-openai-key", e
        assert e["internal_token"] == "" and e["internal_route"] == "", e
        assert e["thinking"] == {"type": "enabled"} and e["reasoning_effort"] == "low", e
        return {"thought": e["thinking"], "effort": e["reasoning_effort"], "auth": e["authorization"]}
    check("proxy.raw_internal_translation_shape", t_raw_translation_shape)

    def t_auth_internal_token_bypass():
        st_bad, _, _ = http("POST", PROXY + "/raw/v1/chat/completions", headers={"Authorization": "Bearer bogus"}, body={
            "model": "mimo-v2.6-flash", "messages": [{"role": "user", "content": "bad auth"}],
        })
        st_ok, _, text = http("POST", PROXY + "/raw/v1/chat/completions", headers={
            "Authorization": "Bearer bogus",
            "X-Gateway-Internal-Token": token,
            "X-Gateway-Internal-Route": "strict",
        }, body={"model": "mimo-v2.6-flash", "messages": [{"role": "user", "content": "internal auth"}]})
        assert st_bad == 401 and st_ok == 200 and "synthetic-ok" in text, (st_bad, st_ok, text[:200])
        return {"without_internal_token": st_bad, "with_internal_token": st_ok}
    check("proxy.internal_token_loopback_auth", t_auth_internal_token_bypass)

    def t_strict_reject():
        before = len(mock_entries())
        st, _, text = http("POST", PROXY + "/raw/v1/chat/completions", headers={
            "X-Gateway-Internal-Token": token,
            "X-Gateway-Internal-Route": "strict",
        }, body={"model": "unknown-model-e2e", "messages": [{"role": "user", "content": "reject"}]})
        out = jload(text)
        after = len(mock_entries())
        assert st == 400 and out.get("error", {}).get("code") == "model_not_routed", (st, text[:300])
        assert before == after, (before, after)
        return {"status": st, "code": out["error"]["code"], "upstream_calls_delta": after - before}
    check("proxy.strict_unmatched_rejected", t_strict_reject)

    def t_alias_route():
        before = len(mock_entries())
        st, _, text = http("POST", PROXY + "/raw/v1/chat/completions", body={
            "model": "mimo-alias", "messages": [{"role": "user", "content": "alias route"}],
        })
        entries = mock_entries()[before:]
        assert st == 200 and "synthetic-ok" in text and entries and entries[-1]["model"] == "mimo-v2.6-flash", (st, entries[-1] if entries else None)
        return {"requested": "mimo-alias", "upstream": entries[-1]["model"]}
    check("proxy.alias_routes_to_real_model", t_alias_route)

    def t_external_fallback_preserved():
        before = len(mock_entries())
        st, _, text = http("POST", PROXY + "/raw/v1/chat/completions", body={
            "model": "unknown-external", "messages": [{"role": "user", "content": "fallback"}],
        })
        entries = mock_entries()[before:]
        assert st == 200 and entries and entries[-1]["model"] == "mimo-v2.6-flash", (st, entries[-1] if entries else None)
        return {"requested": "unknown-external", "upstream": entries[-1]["model"]}
    check("proxy.non_strict_external_fallback", t_external_fallback_preserved)

    def t_conversion_nonstream():
        before = len(mock_entries())
        st, _, text = http("POST", PROXY + "/raw/v1/chat/completions", headers={
            "X-Gateway-Internal-Token": token,
            "X-Gateway-Internal-Route": "strict",
        }, body={
            "model": "anthro-flash",
            "messages": [{"role": "user", "content": "convert nonstream"}],
            "thinking": {"type": "enabled"},
            "reasoning_effort": "low",
        })
        out = jload(text)
        entries = mock_entries()[before:]
        assert st == 200 and "synthetic-ok" in json.dumps(out), (st, text[:300])
        e = entries[-1]
        assert e["anthropic"] is True and e["path"].endswith("/messages"), e
        assert e["x_api_key"] == "mock-anthro-key" and e["authorization"] == "", e
        assert e["max_tokens"] == 4096 and e["thinking"] == {"type": "enabled", "budget_tokens": 1024}, e
        assert e["reasoning_effort"] is None, e
        usage = out.get("usage", {})
        assert usage.get("prompt_tokens") == 13 and usage.get("completion_tokens") == 5, usage
        assert usage.get("prompt_tokens_details", {}).get("cached_tokens") == 2, usage
        return {"upstream": e["path"], "max_tokens": e["max_tokens"], "thinking": e["thinking"], "usage": usage}
    check("proxy.openai_to_anthropic_conversion", t_conversion_nonstream)

    def t_conversion_stream():
        before = len(mock_entries())
        st, headers, text = http("POST", PROXY + "/raw/v1/chat/completions", headers={
            "X-Gateway-Internal-Token": token,
            "X-Gateway-Internal-Route": "strict",
        }, body={
            "model": "anthro-flash", "stream": True,
            "messages": [{"role": "user", "content": "convert stream"}],
        }, raw=True)
        entries = mock_entries()[before:]
        assert st == 200 and "text/event-stream" in headers.get("Content-Type", ""), (st, headers)
        parts = []
        for line in text.splitlines():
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
        joined = "".join(parts)
        assert joined == "synthetic-ok", (joined, text[:400])
        assert entries and entries[-1]["anthropic"] is True, entries[-1] if entries else None
        return {"status": st, "stream": joined, "upstream": entries[-1]["path"]}
    check("proxy.openai_to_anthropic_stream", t_conversion_stream)

    def t_usage_cost():
        out = {}
        model = None
        for _ in range(40):
            out = mcp_call("usage_cost", {"days": 0})
            if isinstance(out, dict):
                model = next((m for m in out.get("models", []) if m.get("model") == "anthro-flash"), None)
                if model and model.get("requests", 0) - base["requests"] >= 2:
                    break
            time.sleep(0.25)
        assert isinstance(out, dict), out
        assert model, out
        assert model["requests"] - base["requests"] == 2, model
        assert model["input_tokens"] - base["input_tokens"] == 20 and model["output_tokens"] - base["output_tokens"] == 10, model
        assert model["cache_read_tokens"] - base["cache_read_tokens"] == 4 and model["cache_write_tokens"] - base["cache_write_tokens"] == 2, model
        assert model["priced"] is True and Decimal(str(model["cost"])) - base_cost == Decimal("60.00"), model
        assert out.get("currencySymbol") == "¥", out
        return {"model": model, "delta": {"requests": 2, "cost": "60.00"}, "currency": out.get("currencySymbol")}
    check("usage.cost_preserves_raw_cache_fields", t_usage_cost)

    failed = [name for name, ok, _ in RESULTS if not ok]
    print(f"SUMMARY {len(RESULTS) - len(failed)}/{len(RESULTS)} passed")
    if failed:
        print("FAILED:", ", ".join(failed))
        return 1
    print("ROUTE_E2E_OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
