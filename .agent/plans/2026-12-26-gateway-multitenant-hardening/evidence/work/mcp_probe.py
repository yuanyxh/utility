import json, sys, urllib.request

BASE = "http://127.0.0.1:19001/mcp"
ACCEPT = "application/json, text/event-stream"

def rpc(req_id, method, params=None, token=None):
    body = {"jsonrpc": "2.0"}
    if req_id is not None:
        body["id"] = req_id
    body["method"] = method
    if params is not None:
        body["params"] = params
    headers = {"Content-Type": "application/json", "Accept": ACCEPT, "Connection": "close"}
    if token:
        headers["Authorization"] = "Bearer " + token
    req = urllib.request.Request(BASE, data=json.dumps(body).encode(), headers=headers, method="POST")
    with urllib.request.urlopen(req, timeout=60) as resp:
        raw = resp.read().decode()
        ctype = resp.headers.get("content-type", "")
        status = resp.status
    if not raw.strip():
        raise RuntimeError(f"empty response status={status} ctype={ctype}")
    if ctype.startswith("text/event-stream"):
        for line in raw.splitlines():
            if line.startswith("data:"):
                return json.loads(line[5:].strip())
        raise RuntimeError("no sse data: " + raw[:200])
    return json.loads(raw)

def call(req_id, name, args, token=None):
    out = rpc(req_id, "tools/call", {"name": name, "arguments": args}, token=token)
    if "error" in out:
        raise RuntimeError(f"{name} error: {out['error']}")
    result = out["result"]
    texts = [c.get("text", "") for c in result.get("content", []) if c.get("type") == "text"]
    text = texts[0] if texts else ""
    parsed = text
    try:
        parsed = json.loads(text)
    except Exception:
        pass
    if result.get("isError"):
        return {"isError": True, "text": text}
    return parsed

rpc(1, "initialize", {"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "vm-e2e", "version": "0"}})
mode = sys.argv[1]
if mode == "local":
    rem = call(3, "remember", {"content": "本地端到端合成记忆：缓存失效时按批次重试。", "context": "虚拟机隔离验证"})
    print("remember:", rem)
    rid = rem.get("id") or rem.get("memory_id") or rem.get("result", {}).get("id") if isinstance(rem, dict) else None
    assert rid, rem
    rec = call(4, "recall", {"keywords": ["缓存失效", "重试"], "query": "缓存失效时如何重试", "limit": 5})
    assert "缓存失效" in json.dumps(rec, ensure_ascii=False), rec
    got = call(5, "memory_get", {"node_id": rid})
    assert "缓存失效" in json.dumps(got, ensure_ascii=False), (rid, got)
    look = call(6, "project_lookup", {"path": "/tmp/e2e-mt/project", "query": "alpha"})
    assert look.get("status") == "ok" and any(r.get("name") == "alpha" for r in look.get("results", [])), look
    by_id = call(7, "project_lookup", {"project_id": "ws-e2e", "query": "alpha"})
    assert by_id.get("status") == "ok", by_id
    imp = call(8, "project_impact", {"path": "/tmp/e2e-mt/project", "target": "beta", "direction": "callers", "depth": 1})
    assert imp.get("status") == "ok", imp
    callers = {i.get("symbol") for g in imp.get("groups", []) for i in g.get("items", [])}
    assert "alpha" in callers, imp
    denied = call(9, "project_lookup", {"path": "/tmp/e2e-mt/unregistered", "query": "x"})
    assert "project_path_denied" in json.dumps(denied, ensure_ascii=False), denied
    print("LOCAL_MCP_OK", rid)
else:
    token = sys.argv[2]
    args = json.loads(sys.argv[3]) if len(sys.argv) > 3 else {"keywords": ["合成"], "limit": 5}
    print(json.dumps({"result": call(3, sys.argv[4] if len(sys.argv) > 4 else "recall", args, token=token)}, ensure_ascii=False))
