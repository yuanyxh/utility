#!/usr/bin/env python3
"""Non-UI end-to-end verification against the deployed Utility.app in an isolated VM HOME."""
import json
import os
import sqlite3
import sys
import time
import traceback
import urllib.error
import urllib.request

EDGE = "http://127.0.0.1:19301"
PROXY = "http://127.0.0.1:19302"
MOCK_LOG = "/tmp/e2e-all/work/mock-log.jsonl"
MOCK = "http://127.0.0.1:19310"
PROJECT = "/tmp/e2e-all/project"
ACCEPT = "application/json, text/event-stream"

for key in ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "http_proxy", "https_proxy", "all_proxy"):
    os.environ.pop(key, None)
os.environ["no_proxy"] = "*"
os.environ["NO_PROXY"] = "*"

RESULTS = []


def record(name, ok, detail=""):
    RESULTS.append({"name": name, "ok": bool(ok), "detail": str(detail)[:600]})
    print(("PASS " if ok else "FAIL ") + name + (f" :: {str(detail)[:300]}" if detail else ""), flush=True)


def check(name, fn, expected_fail=False):
    try:
        detail = fn()
        ok = bool(detail is not False)
        if expected_fail:
            ok = not ok
        record(name, ok, "" if detail is True else detail)
        return detail
    except Exception as exc:
        record(name, False, f"{type(exc).__name__}: {exc}")
        return None


def http(method, url, headers=None, body=None, timeout=60, raw_body=None):
    data = raw_body if raw_body is not None else (None if body is None else json.dumps(body).encode())
    hdrs = dict(headers or {})
    if body is not None and "Content-Type" not in hdrs:
        hdrs["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, headers=hdrs, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return resp.status, dict(resp.headers), resp.read().decode()
    except urllib.error.HTTPError as exc:
        return exc.code, dict(exc.headers), exc.read().decode()


def jload(text):
    try:
        return json.loads(text)
    except Exception:
        return text


def rpc(req_id, method, params=None, headers=None, timeout=60):
    body = {"jsonrpc": "2.0", "id": req_id, "method": method}
    if params is not None:
        body["params"] = params
    req = urllib.request.Request(
        EDGE + "/mcp",
        data=json.dumps(body).encode(),
        headers={
            "Content-Type": "application/json",
            "Accept": ACCEPT,
            "Connection": "close",
            **(headers or {}),
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        raw = resp.read().decode()
        ctype = resp.headers.get("content-type", "")
        status = resp.status
    if not raw.strip():
        raise RuntimeError(f"empty response status={status}")
    if ctype.startswith("text/event-stream"):
        for line in raw.splitlines():
            if line.startswith("data:"):
                return json.loads(line[5:].strip())
        raise RuntimeError("no sse data " + raw[:200])
    return json.loads(raw)


_next_id = [10]


def call(name, args, timeout=90):
    _next_id[0] += 1
    out = rpc(_next_id[0], "tools/call", {"name": name, "arguments": args}, timeout=timeout)
    if "error" in out:
        return {"__rpc_error__": out["error"]}
    result = out.get("result", {})
    texts = [c.get("text", "") for c in result.get("content", []) if c.get("type") == "text"]
    text = texts[0] if texts else ""
    try:
        parsed = json.loads(text)
    except Exception:
        parsed = text
    if result.get("isError"):
        return {"__isError__": True, "text": text, "parsed": parsed}
    return parsed


def deep_find(obj, key):
    if isinstance(obj, dict):
        if key in obj and obj[key] not in (None, ""):
            return obj[key]
        for value in obj.values():
            found = deep_find(value, key)
            if found is not None:
                return found
    elif isinstance(obj, list):
        for item in obj:
            found = deep_find(item, key)
            if found is not None:
                return found
    return None


def mock_entries():
    if not os.path.exists(MOCK_LOG):
        return []
    with open(MOCK_LOG, encoding="utf-8") as fh:
        return [json.loads(line) for line in fh if line.strip()]


def main():
    # ---------- MCP protocol ----------
    init = rpc(1, "initialize", {"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "verify-all", "version": "1"}})
    record("mcp.initialize", deep_find(init, "serverInfo") is not None, json.dumps(init)[:200])
    tools = rpc(2, "tools/list", {})
    names = [t.get("name") for t in (deep_find(tools, "tools") or [])]
    expected = {
        "remember", "remember_batch", "recall", "memory_get", "memory_expand", "memory_graph",
        "forget", "set_memory_processed", "anchor_get", "anchor_list", "catch_up",
        "project_lookup", "project_impact", "read_url", "tool_resource", "websearch_engine",
        "service_list", "service_send", "service_inbox", "service_start", "service_heartbeat",
        "service_probe", "service_register", "service_deregister",
    }
    missing = sorted(expected - set(names))
    record("mcp.tools.list", not missing and len(names) >= len(expected), f"count={len(names)} missing={missing} names={names[:30]}")
    record("mcp.tools.skill_registered", "synthetic_skill" in names, f"skill_tool={'synthetic_skill' in names}")

    # ---------- memory tools ----------
    state = {}
    def t_remember():
        out = call("remember", {
            "content": "Synthetic cache expiry retries in batches of 10 with exponential backoff.",
            "context": "Synthetic isolated verification context.",
            "project_path": PROJECT,
        })
        mid = deep_find(out, "id") or deep_find(out, "memory_id")
        state["memory_id"] = mid
        return bool(mid) and out
    check("mcp.remember", t_remember)

    def t_remember_batch():
        out = call("remember_batch", {
            "memories": [
                {"content": "Synthetic batch fact one: queue drains before deployment."},
                {"content": "Synthetic batch fact two: verify health endpoint before rollout."},
            ],
            "project_path": PROJECT,
        })
        results = out.get("results") if isinstance(out, dict) else None
        ids = [r.get("memory_id") for r in (results or []) if isinstance(r, dict) and r.get("memory_id")]
        state["batch_ids"] = ids
        return bool(ids) and out.get("succeeded") == 2 and out
    check("mcp.remember_batch", t_remember_batch)

    def t_recall():
        out = call("recall", {"keywords": ["cache", "retry"], "query": "synthetic cache retry", "limit": 5})
        text = json.dumps(out, ensure_ascii=False)
        return ("Synthetic cache expiry" in text) and out
    check("mcp.recall_memory", t_recall)

    def t_semantic_recall():
        out = call("recall", {"keywords": ["backoff"], "query": "cache retries batches", "limit": 5, "layers": ["semantic"]})
        return isinstance(out, (dict, list)) and "error_code" not in json.dumps(out)
    check("mcp.recall_semantic_layer", t_semantic_recall)

    def t_notes_recall():
        out = call("recall", {"keywords": ["invalidation"], "query": "synthetic cache invalidation note", "limit": 5})
        text = json.dumps(out, ensure_ascii=False)
        return ("Synthetic cache invalidation" in text or "kb-cache" in text) and out
    check("mcp.recall_notes_fallback", t_notes_recall)

    def t_get():
        out = call("memory_get", {"node_id": state.get("memory_id")})
        return "Synthetic cache expiry" in json.dumps(out, ensure_ascii=False) and out
    check("mcp.memory_get", t_get)

    def t_expand():
        out = call("memory_expand", {"node_id": state.get("memory_id"), "hops": 1, "limit": 5, "budget": 500})
        return isinstance(out, (dict, list)) and out
    check("mcp.memory_expand", t_expand)

    def t_graph():
        out = call("memory_graph", {"node_id": state.get("memory_id"), "edge": "relates", "direction": "both", "limit": 10})
        return isinstance(out, (dict, list)) and out
    check("mcp.memory_graph", t_graph)

    def t_anchor_get():
        out = call("anchor_get", {"anchor": "self"})
        return deep_find(out, "entity_id") is not None and out
    check("mcp.anchor_get", t_anchor_get)

    def t_anchor_list():
        out = call("anchor_list", {"include_implicit": True, "limit": 20})
        return "self" in json.dumps(out, ensure_ascii=False).lower() and out
    check("mcp.anchor_list", t_anchor_list)

    def t_catch_up():
        out = call("catch_up", {"limit": 20, "since_days": 1})
        return isinstance(out, (dict, list)) and out
    check("mcp.catch_up", t_catch_up)

    def t_processed():
        mid = state.get("memory_id")
        out = call("set_memory_processed", {"memory_ids": [mid], "bit": 0, "value": 1})
        return isinstance(out, dict) and out
    check("mcp.set_memory_processed", t_processed)

    def t_forget():
        ids = state.get("batch_ids") or []
        target = ids[0] if ids else state.get("memory_id")
        out = call("forget", {"memory_id": target, "layer": "hot"})
        state["forgotten"] = target
        return isinstance(out, dict) and out
    check("mcp.forget", t_forget)

    # ---------- project tools ----------
    def t_lookup_path():
        out = call("project_lookup", {"path": PROJECT, "query": "alpha"})
        return out.get("status") == "ok" and any(r.get("name") == "alpha" for r in out.get("results", [])) and out
    check("mcp.project_lookup_path", t_lookup_path)

    def t_lookup_id():
        out = call("project_lookup", {"project_id": "ws-e2e", "query": "beta"})
        return out.get("status") == "ok" and out
    check("mcp.project_lookup_id", t_lookup_id)

    def t_impact():
        out = call("project_impact", {"path": PROJECT, "target": "beta", "direction": "callers", "depth": 1})
        callers = {i.get("symbol") for g in out.get("groups", []) for i in g.get("items", [])}
        return out.get("status") == "ok" and "alpha" in callers and out
    check("mcp.project_impact", t_impact)

    def t_denied():
        out = call("project_lookup", {"path": "/tmp/e2e-all/unregistered", "query": "x"})
        return "project_path_denied" in json.dumps(out, ensure_ascii=False)
    check("mcp.project_path_denied", t_denied)

    # ---------- read_url / tool_resource ----------
    def t_read_url():
        out = call("read_url", {"url": MOCK + "/article/1", "max_chars": 0})
        return out.get("ok") is True and "synthetic cache expires" in (out.get("markdown", "").lower() or "") and out
    check("mcp.read_url_local_extract", t_read_url)

    def t_read_url_bad():
        out = call("read_url", {"url": "http://127.0.0.1:9/nope", "max_chars": 0})
        return out.get("ok") is False and "error_code" in out and "attempts" in out
    check("mcp.read_url_failure_shape", t_read_url_bad)

    def t_tool_resource():
        out = call("tool_resource", {"parentName": "synthetic-skill", "path": "references/guide.md"})
        return "TOOL_RESOURCE_MARKER" in json.dumps(out, ensure_ascii=False)
    check("mcp.tool_resource_ok", t_tool_resource)

    def t_tool_resource_escape():
        out = call("tool_resource", {"parentName": "synthetic-skill", "path": "../../etc/passwd"})
        return "path must be under" in json.dumps(out, ensure_ascii=False) or "escapes" in json.dumps(out, ensure_ascii=False)
    check("mcp.tool_resource_reject_traversal", t_tool_resource_escape)

    def t_websearch():
        out = call("websearch_engine", {"query": "synthetic offline end-to-end check", "limit": 2, "fetch_top": 0}, timeout=45)
        if isinstance(out, dict) and out.get("__rpc_error__"):
            return f"rpc_error={out['__rpc_error__']}"
        text = json.dumps(out, ensure_ascii=False)
        return {"attempted": True, "ok": out.get("ok") if isinstance(out, dict) else None, "excerpt": text[:240]}
    check("mcp.websearch_engine_attempt", t_websearch)

    # ---------- mesh service tools ----------
    def t_mesh():
        listed = call("service_list", {})
        assert listed.get("ok") is True, listed
        reg = call("service_register", {"name": "svc-e2e", "kind": "agent", "transport": "directory", "endpoint": "svc-e2e", "capabilities": "notify"})
        assert reg.get("ok") is True, reg
        probe = call("service_probe", {"service_id": "svc-e2e"})
        hb = call("service_heartbeat", {"service_id": "svc-e2e", "status": "ready"})
        assert hb.get("ok") is True, hb
        send = call("service_send", {"sender": "cli-e2e", "recipient": "svc-e2e", "kind": "notify", "payload": "MESH_MARKER"})
        assert send.get("ok") is True, send
        inbox = call("service_inbox", {"service_id": "svc-e2e", "limit": 5})
        assert inbox.get("ok") is True and "MESH_MARKER" in json.dumps(inbox), inbox
        started = call("service_start", {"service_id": "svc-e2e"})
        dereg = call("service_deregister", {"service_id": "svc-e2e"})
        assert dereg.get("ok") is True, dereg
        after = call("service_list", {})
        names = [s.get("id") for s in (after.get("services") or [])]
        assert "svc-e2e" not in names, after
        return {"list": listed.get("ok"), "probe": probe, "start": started, "deregister": dereg.get("ok")}
    check("mcp.service_mesh_lifecycle", t_mesh)

    # ---------- REST APIs ----------
    def api(method, path, body=None, headers=None, expect=200):
        st, hdrs, text = http(method, EDGE + path, headers=headers, body=body)
        parsed = jload(text)
        if st != expect:
            raise AssertionError(f"{method} {path} status={st} body={text[:300]}")
        return parsed

    check("rest.prompts_reload", lambda: api("POST", "/api/prompts/reload").get("ok") is True)
    check("rest.summarize", lambda: api("POST", "/api/summarize", {"text": "Synthetic text to summarize", "instruction": "Summarize", "max_tokens": 64}))
    check("rest.llm_chat", lambda: "synthetic-ok" in json.dumps(api("POST", "/api/llm/chat", {"prompt": "hello synthetic"})))

    def rest_read_render():
        out = api("POST", "/api/read", {"url": MOCK + "/page-js", "render": True, "max_chars": 0})
        return out.get("ok") is True and "RENDER-E2E-MARKER" in out.get("markdown", "") and out.get("tier") == "render"
    check("rest.read_render_fallback", rest_read_render)

    def rest_quality():
        text = ("Synthetic cache expiry was measured on a controlled test cluster. When the synthetic cache expires, the client retries in batches of ten with exponential backoff and jitter, capping each wait at thirty seconds.\n\n"
                "The investigation compared fixed retry intervals against exponential backoff. Fixed intervals produced duplicate bursts and overloaded the synthetic origin, while backoff reduced duplicate requests by seventy percent in the synthetic workload.\n\n"
                "Implementation details: each batch remembers the last cursor, retries only idempotent operations, and records a structured metric for every attempt. Operators can inspect the retry histogram to select a safe batch size.\n\n"
                "Conclusion: batch retry with exponential backoff is the recommended default for the synthetic cache path, with a documented fallback to single retries when the operation is not idempotent.")
        out = api("POST", "/api/quality/score", {"text": text, "title": "Synthetic article", "source": "synthetic"})
        return out.get("ok") is True and (out.get("score") or 0) >= 60 and out.get("engine") == "llm" and out
    check("rest.quality_score", rest_quality)

    def rest_quality_batch():
        text = "Synthetic article body with concrete analysis, mechanism, evidence and reusable conclusions. " * 8
        out = api("POST", "/api/quality/score_batch", {"items": [{"text": text, "title": "A"}, {"text": text + "two", "title": "B"}]})
        return out.get("ok") is True and len(out.get("results", [])) == 2 and out
    check("rest.quality_score_batch", rest_quality_batch)
    check("rest.quality_stats", lambda: isinstance(api("GET", "/api/quality/stats?days=7"), (dict, list)))

    def rest_add_knowledge():
        out = api("POST", "/api/memory/add_knowledge", {"content": "Synthetic knowledge entry for consolidation verification.", "tags": ["synthetic"], "category": "tech"})
        state["knowledge_id"] = deep_find(out, "id") or deep_find(out, "memory_id")
        return isinstance(out, dict) and out
    check("rest.memory_add_knowledge", rest_add_knowledge)

    def rest_memories_recent():
        out = api("GET", "/api/memories/recent?limit=50")
        text = json.dumps(out, ensure_ascii=False)
        return ("Synthetic batch fact" in text or "Synthetic knowledge" in text) and out
    check("rest.memories_recent", rest_memories_recent)

    def rest_processed_route():
        out = api("POST", "/api/memories/processed", {"memory_ids": [state.get("memory_id")], "bit": 1, "value": 0})
        return out.get("success") is True and out
    check("rest.memories_processed", rest_processed_route)

    def rest_status_route():
        out = api("POST", "/api/memories/status", {"memory_ids": [state.get("memory_id")], "status": "active"})
        return out.get("failed", 1) == 0 and out
    check("rest.memories_status", rest_status_route)

    def rest_archive():
        run = api("POST", "/api/memories/archive", {"action": "run"})
        rb = api("POST", "/api/memories/archive", {"action": "rollback"})
        info = api("GET", "/api/memories/archive")
        return run.get("action") == "run" and rb.get("action") == "rollback" and "hot_archived" in info and {"run": run, "rollback": rb, "get": info}
    check("rest.memories_archive_run_rollback", rest_archive)

    def rest_schedules():
        out = api("GET", "/api/memory/schedules")
        return out.get("ok") is True and "archive" in json.dumps(out) and out
    check("rest.memory_schedules", rest_schedules)

    def rest_anchor_summaries():
        out = api("GET", "/api/memory/anchor-summaries")
        return isinstance(out, (dict, list)) and out
    check("rest.memory_anchor_summaries", rest_anchor_summaries)

    def rest_snapshot():
        target = "/tmp/e2e-all/home/.config/utility/snapshots/memory-e2e"
        exp = api("POST", "/api/memory/snapshot/export", {"target_dir": target})
        assert exp.get("ok") is True, exp
        manifest = os.path.join(target, "manifest.json")
        assert os.path.exists(manifest), "manifest missing"
        # invalid restore path rejected
        st, _, text = http("POST", EDGE + "/api/memory/snapshot/restore", body={"source_dir": "/tmp/e2e-all/missing-snapshot"})
        invalid = jload(text)
        assert st in (400, 404, 409) and isinstance(invalid, dict) and invalid.get("ok") is False, (st, invalid)
        # valid restore (backups made by gateway)
        restore = api("POST", "/api/memory/snapshot/restore", {"source_dir": target})
        assert restore.get("ok") is True, restore
        return {"export": exp.get("schema"), "points": exp.get("point_count"), "restore": restore.get("status"), "invalid_status": st}
    check("rest.memory_snapshot_export_restore", rest_snapshot)

    def rest_consolidation():
        out = api("POST", "/api/consolidation/run", {"job": "daily", "dry_run": True})
        return isinstance(out, dict) and out
    check("rest.consolidation_run_dry", rest_consolidation)

    def rest_retrieval():
        stats = api("GET", "/api/retrieval/stats?limit=10")
        diag = api("POST", "/api/retrieval/diagnose", {"query": "synthetic cache"})
        status = api("GET", "/api/retrieval/rebuild/status")
        return {"stats": type(stats).__name__, "diag": type(diag).__name__, "status": type(status).__name__}
    check("rest.retrieval_stats_diagnose_status", rest_retrieval)

    # ---------- token proxy ----------
    def proxy_req(method, path, body=None, headers=None, raw_body=None, timeout=60):
        return http(method, PROXY + path, headers=headers, body=body, raw_body=raw_body, timeout=timeout)

    def t_proxy_health():
        st, _, text = proxy_req("GET", "/health")
        return st == 200 and jload(text).get("status") == "ok"
    check("proxy.health", t_proxy_health)

    def t_proxy_openai():
        before = len(mock_entries())
        st, _, text = proxy_req("POST", "/v1/chat/completions", {
            "model": "gpt-synthetic",
            "messages": [{"role": "user", "content": "hello proxy"}],
            "stream": False,
        }, headers={"Accept-Encoding": "gzip, br", "User-Agent": "openai-e2e"})
        out = jload(text)
        entries = mock_entries()[before:]
        content = out.get("choices", [{}])[0].get("message", {}).get("content", "") if isinstance(out, dict) else ""
        upstream = entries[-1] if entries else {}
        return (st == 200 and "synthetic-ok" in content and upstream.get("model") == "gpt-synthetic"
                and upstream.get("accept_encoding", "") != "gzip, br" and "x_gateway_profile" in upstream)
    check("proxy.openai_passthrough_and_headers", t_proxy_openai)

    def t_proxy_anthropic():
        before = len(mock_entries())
        st, _, text = proxy_req("POST", "/v1/messages", {
            "model": "claude-synthetic",
            "max_tokens": 64,
            "messages": [{"role": "user", "content": "hello anthropic"}],
            "stream": False,
        }, headers={"anthropic-version": "2023-06-01", "User-Agent": "claude-e2e", "Accept-Encoding": "gzip"})
        out = jload(text)
        entries = mock_entries()[before:]
        content = ""
        if isinstance(out, dict):
            blocks = out.get("content") or []
            content = "".join(b.get("text", "") for b in blocks if isinstance(b, dict))
        upstream = entries[-1] if entries else {}
        return (st == 200 and "synthetic-ok" in content and upstream.get("anthropic") is True
                and upstream.get("accept_encoding", "") != "gzip")
    check("proxy.anthropic_passthrough", t_proxy_anthropic)

    def t_proxy_openai_to_anthropic():
        before = len(mock_entries())
        st, _, text = proxy_req("POST", "/v1/chat/completions", {
            "model": "claude-synthetic",
            "messages": [{"role": "user", "content": "convert me"}],
            "stream": False,
        })
        out = jload(text)
        entries = mock_entries()[before:]
        content = out.get("choices", [{}])[0].get("message", {}).get("content", "") if isinstance(out, dict) else ""
        upstream = entries[-1] if entries else {}
        return (st == 200 and "synthetic-ok" in content and upstream.get("anthropic") is True
                and upstream.get("path", "").endswith("/messages") and "choices" in out)
    check("proxy.openai_to_anthropic_conversion", t_proxy_openai_to_anthropic)

    def t_proxy_anthropic_to_openai():
        before = len(mock_entries())
        st, _, text = proxy_req("POST", "/v1/messages", {
            "model": "gpt-synthetic",
            "max_tokens": 64,
            "messages": [{"role": "user", "content": "convert me"}],
            "stream": False,
        }, headers={"anthropic-version": "2023-06-01"})
        out = jload(text)
        entries = mock_entries()[before:]
        content = "".join(b.get("text", "") for b in (out.get("content") or []) if isinstance(b, dict)) if isinstance(out, dict) else ""
        upstream = entries[-1] if entries else {}
        return (st == 200 and "synthetic-ok" in content and upstream.get("anthropic") is False
                and upstream.get("path", "").endswith("/chat/completions") and "type" in out)
    check("proxy.anthropic_to_openai_conversion", t_proxy_anthropic_to_openai)

    def t_proxy_stream():
        st, _, text = proxy_req("POST", "/v1/chat/completions", {
            "model": "gpt-synthetic",
            "messages": [{"role": "user", "content": "stream please"}],
            "stream": True,
        })
        st2, _, text2 = proxy_req("POST", "/v1/messages", {
            "model": "claude-synthetic",
            "max_tokens": 64,
            "messages": [{"role": "user", "content": "stream please"}],
            "stream": True,
        }, headers={"anthropic-version": "2023-06-01"})
        joined = ""
        for line in text.splitlines():
            if line.startswith("data:"):
                try:
                    obj = json.loads(line[5:].strip())
                except Exception:
                    continue
                for ch in obj.get("choices", []) if isinstance(obj, dict) else []:
                    joined += (ch.get("delta") or {}).get("content") or ""
        joined2 = ""
        for line in text2.splitlines():
            if line.startswith("data:"):
                try:
                    obj = json.loads(line[5:].strip())
                except Exception:
                    continue
                if isinstance(obj, dict) and obj.get("type") == "content_block_delta":
                    joined2 += (obj.get("delta") or {}).get("text") or ""
        return (st == 200 and "data:" in text and "synthetic-ok" in joined
                and st2 == 200 and "text_delta" in text2 and "synthetic-ok" in joined2
                and {"openai": joined[:80], "anthropic": joined2[:80]})
    check("proxy.streaming_openai_anthropic", t_proxy_stream)

    def t_proxy_paths():
        st1, _, t1 = proxy_req("POST", "/open/v1/chat/completions", {"model": "gpt-synthetic", "messages": [{"role": "user", "content": "open"}], "stream": False})
        st2, _, t2 = proxy_req("POST", "/raw/v1/chat/completions", {"model": "gpt-synthetic", "messages": [{"role": "user", "content": "raw"}], "stream": False})
        return st1 == 200 and "synthetic-ok" in t1 and st2 == 200 and "synthetic-ok" in t2 and {"open": st1, "raw": st2}
    check("proxy.open_and_raw_paths", t_proxy_paths)

    def t_proxy_rewrites():
        long_out = "A" * 3000
        dup = "DUP-CONTENT-MARKER-" + ("B" * 40)
        body = {
            "model": "claude-synthetic",
            "max_tokens": 64,
            "messages": [
                {"role": "assistant", "content": [{"type": "tool_use", "id": "t1", "name": "Bash", "input": {"command": "ls"}}]},
                {"role": "user", "content": [
                    {"type": "tool_result", "tool_use_id": "t1", "content": long_out},
                    {"type": "tool_result", "tool_use_id": "t2", "content": dup},
                    {"type": "tool_result", "tool_use_id": "t3", "content": dup},
                ]},
            ],
            "stream": False,
        }
        before = len(mock_entries())
        st, _, text = proxy_req("POST", "/v1/messages", body, headers={"anthropic-version": "2023-06-01"})
        entries = mock_entries()[before:]
        prompt = entries[-1].get("prompt", "") if entries else ""
        return (st == 200 and "bytes truncated" in prompt and "identical to the previous tool call result" in prompt
                and long_out not in prompt and {"st": st, "prompt_len": len(prompt)})
    check("proxy.output_filter_and_tool_dedup", t_proxy_rewrites)

    def t_proxy_annotation():
        st, _, text = proxy_req("POST", "/v1/messages", {
            "model": "claude-synthetic",
            "max_tokens": 64,
            "messages": [{"role": "user", "content": "annotate final reply"}],
            "stream": False,
        }, headers={"anthropic-version": "2023-06-01"})
        out = jload(text)
        content = ""
        if isinstance(out, dict):
            content = "".join(b.get("text", "") for b in (out.get("content") or []) if isinstance(b, dict))
        return st == 200 and "claude-synthetic" in content and "|" in content and content
    check("proxy.response_annotation", t_proxy_annotation)

    def t_proxy_classifier():
        before = len(mock_entries())
        st, _, text = proxy_req("POST", "/v1/messages", {
            "model": "claude-synthetic",
            "max_tokens": 50,
            "messages": [{"role": "user", "content": "Is this safe?"}],
            "system": "You are a safety classifier. Output severity tag.",
            "stream": False,
        }, headers={"User-Agent": "claude-code/2.0 e2e", "anthropic-version": "2023-06-01"})
        entries = mock_entries()[before:]
        models = [e.get("model") for e in entries]
        model_ok = bool(entries) and all(m == "classifier-synthetic" for m in models)
        tokens_ok = bool(entries) and all((e.get("max_tokens") or 0) >= 256 for e in entries)
        return st == 200 and model_ok and tokens_ok and {"status": st, "calls": len(entries), "models": models, "max_tokens": [e.get("max_tokens") for e in entries], "body": text[:200]}
    check("proxy.classifier_routing_and_retry", t_proxy_classifier)

    def t_proxy_local_auth_reject():
        st, _, text = proxy_req("POST", "/v1/chat/completions", {"model": "gpt-synthetic", "messages": [{"role": "user", "content": "x"}]}, headers={"Authorization": "Bearer bogus"})
        out = jload(text)
        return st == 401 and isinstance(out, dict) and out.get("code") in ("unauthorized", "unexpected_authorization") and out
    check("proxy.local_rejects_authorization_header", t_proxy_local_auth_reject)

    def t_edge_local_auth_reject():
        st, _, text = http("GET", EDGE + "/api/memory/schedules", headers={"Authorization": "Bearer bogus"})
        out = jload(text)
        return st == 401 and isinstance(out, dict) and out.get("ok") is False and out
    check("edge.local_rejects_authorization_header", t_edge_local_auth_reject)

    def t_proxy_usage():
        st, _, text = proxy_req("GET", "/usage/summary")
        out = jload(text)
        st2, _, text2 = proxy_req("GET", "/usage/tools")
        st3, _, text3 = proxy_req("GET", "/usage/layers")
        return st == 200 and isinstance(out, dict) and st2 == 200 and st3 == 200 and {"summary": str(out)[:200], "tools": str(jload(text2))[:120], "layers": str(jload(text3))[:120]}
    check("proxy.usage_endpoints", t_proxy_usage)

    # ---------- summary ----------
    ok_count = sum(1 for r in RESULTS if r["ok"])
    summary = {"passed": ok_count, "total": len(RESULTS), "results": RESULTS}
    with open("/tmp/e2e-all/work/verify-all.json", "w", encoding="utf-8") as fh:
        json.dump(summary, fh, ensure_ascii=False, indent=2)
    print(f"\nSUMMARY {ok_count}/{len(RESULTS)}")
    print("VERIFY_ALL_" + ("OK" if ok_count == len(RESULTS) else "PARTIAL"))


if __name__ == "__main__":
    try:
        main()
    except Exception:
        traceback.print_exc()
        sys.exit(2)
