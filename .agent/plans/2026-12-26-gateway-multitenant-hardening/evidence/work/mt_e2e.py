import base64, concurrent.futures, json, os, shutil, signal, sqlite3, subprocess, sys, tempfile, threading, time, urllib.error, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import jwt
from cryptography.hazmat.primitives.asymmetric import rsa

WORK = Path("/tmp/e2e-mt/mt")
CACHE = "/tmp/e2e-mt/home/.cache/utility/fastembed"
VENV_PY = "/tmp/e2e-mt/home/.config/utility/mcp-venv/bin/python"
EDGE_PORT = 19101
PROXY_PORT = 19102
UPSTREAM_PORT = 19200
PAGE_PORT = 19201
EDGE = f"http://127.0.0.1:{EDGE_PORT}"
PROXY = f"http://127.0.0.1:{PROXY_PORT}"

def b64(value: int) -> str:
    raw = value.to_bytes((value.bit_length() + 7) // 8, "big")
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")

def make_key(kid: str):
    priv = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    nums = priv.public_key().public_numbers()
    jwk = {"kty": "RSA", "kid": kid, "use": "sig", "alg": "RS256", "n": b64(nums.n), "e": b64(nums.e)}
    return priv, jwk

def base_env():
    env = dict(os.environ)
    for k in ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "http_proxy", "https_proxy", "all_proxy", "GATEWAY_CONFIG", "MCP_PORT", "MODEL_PROXY_PORT", "GATEWAY_TENANT_ID", "GATEWAY_TENANT_ROOT", "GATEWAY_USER_ID"):
        env.pop(k, None)
    env.update({"HOME": "/tmp/e2e-mt/home", "CFFIXED_USER_HOME": "/tmp/e2e-mt/home", "TMPDIR": "/tmp/e2e-mt/tmp", "no_proxy": "*", "NO_PROXY": "*", "PYTHONDONTWRITEBYTECODE": "1", "PYTHONUNBUFFERED": "1"})
    return env

def http(method, url, headers=None, body=None, timeout=60):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(url, data=data, headers={**(headers or {}), **({"Content-Type": "application/json"} if body is not None else {})}, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return resp.status, dict(resp.headers), resp.read().decode()
    except urllib.error.HTTPError as exc:
        return exc.code, dict(exc.headers), exc.read().decode()

class Mcp:
    def __init__(self, token, tenant):
        self.headers = {"Accept": "application/json, text/event-stream", "Connection": "close", "Authorization": "Bearer " + token, "X-Tenant-Id": tenant}
        self.next_id = 1
        self.initialize()
    def rpc(self, method, params=None):
        body = {"jsonrpc": "2.0", "id": self.next_id, "method": method}
        self.next_id += 1
        if params is not None:
            body["params"] = params
        status, headers, raw = http("POST", EDGE + "/mcp", self.headers, body)
        if status != 200:
            raise RuntimeError(f"mcp http {status}: {raw[:200]}")
        if not raw.strip():
            raise RuntimeError("empty mcp response")
        if headers.get("content-type", "").startswith("text/event-stream"):
            for line in raw.splitlines():
                if line.startswith("data:"):
                    return json.loads(line[5:].strip())
            raise RuntimeError("no sse data: " + raw[:200])
        return json.loads(raw)
    def initialize(self):
        self.rpc("initialize", {"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "mt-e2e", "version": "0"}})
    def call(self, name, args):
        out = self.rpc("tools/call", {"name": name, "arguments": args})
        if "error" in out:
            raise RuntimeError(f"{name} rpc error: {out['error']}")
        result = out["result"]
        texts = [c.get("text", "") for c in result.get("content", []) if c.get("type") == "text"]
        text = texts[0] if texts else ""
        try:
            parsed = json.loads(text)
        except Exception:
            parsed = text
        if result.get("isError"):
            return {"isError": True, "text": text}
        return parsed

class Upstream(BaseHTTPRequestHandler):
    calls = []
    def log_message(self, *args): pass
    def do_POST(self):
        length = int(self.headers.get("content-length", "0"))
        raw = self.rfile.read(length) if length else b"{}"
        try:
            payload = json.loads(raw or b"{}")
        except Exception:
            payload = {}
        Upstream.calls.append({"path": self.path, "body": payload})
        if "system" in payload or "anthropic-version" in {k.lower() for k in self.headers.keys()}:
            out = {"id": "resp", "type": "message", "role": "assistant", "model": payload.get("model", "synthetic-model"), "content": [{"type": "text", "text": "proxy-ok"}], "stop_reason": "end_turn", "usage": {"input_tokens": 1, "output_tokens": 1}}
        else:
            out = {"id": "resp", "object": "chat.completion", "created": 0, "model": payload.get("model", "synthetic-model"), "choices": [{"index": 0, "message": {"role": "assistant", "content": "proxy-ok"}, "finish_reason": "stop"}], "usage": {"prompt_tokens": 1, "completion_tokens": 1, "total_tokens": 2}}
        data = json.dumps(out).encode()
        self.send_response(200); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
    def do_GET(self):
        html = f"<html><head><title>{self.path}</title></head><body><article><h1>Synthetic Page</h1><p>这是合成页面 {self.path}，用于端到端读取验证。</p></article></body></html>".encode()
        self.send_response(200); self.send_header("Content-Type", "text/html; charset=utf-8"); self.send_header("Content-Length", str(len(html))); self.end_headers(); self.wfile.write(html)

def wait_http(desc, url, headers, timeout=180, ok=(200,)):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        try:
            st, _, body = http("GET", url, headers, timeout=10)
            last = (st, body[:200])
            if st in ok:
                return body
        except Exception as exc:
            last = repr(exc)
        time.sleep(1.5)
    raise RuntimeError(f"timeout waiting for {desc}: {last}")

def main():
    if WORK.exists():
        shutil.rmtree(WORK)
    WORK.mkdir(parents=True)
    roots = {t: WORK / t for t in ("tenant-a", "tenant-b")}
    for root in roots.values():
        root.mkdir()
    shared_scope = "tenant:tenant-a"
    scopes = {
        "a": f"personal:tenant-a:user-a",
        "b": f"personal:tenant-a:user-b",
        "bb": f"personal:tenant-b:user-b",
    }
    priv1, jwk1 = make_key("k1")
    priv2, jwk2 = make_key("k2")
    for root in roots.values():
        (root / "jwks.json").write_text(json.dumps({"keys": [jwk1]}), encoding="utf-8")
        (root / "agent-gateway.yaml").write_text(f"""server:
  auth:
    mode: jwt
    members: ["*"]
    jwt:
      issuer: https://issuer.test
      audience: gateway
      jwksFile: jwks.json
      jwksTtlSeconds: 1
      jwksMinRefreshSeconds: 1
      jwksMaxStaleSeconds: 5
  mcp:
    enabled: true
  proxy:
    enabled: true
    url: http://127.0.0.1:{UPSTREAM_PORT}
    port: {PROXY_PORT}
    classifierModel: synthetic-model
memory:
  qdrantPath: {root}/data
  embedder:
    cacheDir: {CACHE}
llm:
  baseURL: http://127.0.0.1:9/v1
  apiKey: dummy
  model: synthetic-model
""", encoding="utf-8")
    # Projects and their declared configs
    proj_a = WORK / "projects" / "pa"
    proj_b = WORK / "projects" / "pb"
    for proj, tenant, cfg in (
        (proj_a, "tenant-a", {"version": 2, "ownership": {"tenant": "tenant-a"}, "memory": {"scope": shared_scope, "retrievalMode": "authorized"}, "llm": {"providerProfile": "profile-a"}}),
        (proj_b, "tenant-b", {"version": 2, "ownership": {"tenant": "tenant-b"}, "memory": {"scope": "personal", "retrievalMode": "personal"}}),
    ):
        (proj / ".agent-gateway").mkdir(parents=True)
        (proj / ".agent-gateway" / "config.json").write_text(json.dumps(cfg), encoding="utf-8")
        (proj / "main.py").write_text("def alpha():\n    return 1\n", encoding="utf-8")
    sys.path.insert(0, "/tmp/e2e-mt/home/.config/utility/mcp-venv/lib/python3.12/site-packages")
    from agent_gateway.core.project_registry import register_project
    from agent_gateway.core.tenant import TenantContext
    register_project(TenantContext("tenant-a", "user-a", str(roots["tenant-a"])), "pa", str(proj_a))
    register_project(TenantContext("tenant-b", "user-b", str(roots["tenant-b"])), "pb", str(proj_b))
    # Tokens
    now = int(time.time())
    def tok(tenant, user, *, scopes, writable="omit", roles=None, active=None, key=priv1, kid="k1", extra=None):
        payload = {"iss": "https://issuer.test", "aud": "gateway", "sub": user, "tenant_id": tenant, "scope_ids": scopes, "agent_id": "agent-1", "exp": now + 3600, "iat": now}
        if writable != "omit":
            payload["writable_scope_ids"] = writable
        if roles is not None:
            payload["roles"] = roles
        if active is not None:
            payload["active_scope_id"] = active
        if extra:
            payload.update(extra)
        return jwt.encode(payload, key, algorithm="RS256", headers={"kid": kid})
    t_ua = tok("tenant-a", "user-a", scopes=[scopes["a"]])
    t_ub = tok("tenant-a", "user-b", scopes=[scopes["b"]])
    t_ub_shared = tok("tenant-a", "user-b", scopes=[scopes["b"], shared_scope])
    t_ua_shared_rw = tok("tenant-a", "user-a", scopes=[scopes["a"], shared_scope], writable=[scopes["a"], shared_scope])
    t_ua_shared_ro = tok("tenant-a", "user-a", scopes=[scopes["a"], shared_scope])
    t_ua_nullw = tok("tenant-a", "user-a", scopes=[scopes["a"], shared_scope], writable=None)
    t_admin = tok("tenant-a", "admin-a", scopes=[f"personal:tenant-a:admin-a", scopes["a"], shared_scope], writable=[f"personal:tenant-a:admin-a", shared_scope], roles=["admin"])
    t_ua_shared_active = tok("tenant-a", "user-a", scopes=[scopes["a"], shared_scope], writable=[scopes["a"], shared_scope], active=shared_scope)
    t_ub_shared_active = tok("tenant-a", "user-b", scopes=[scopes["b"], shared_scope], writable=[scopes["b"], shared_scope], active=shared_scope)
    t_bb = tok("tenant-b", "user-b", scopes=[scopes["bb"]])
    t_ua_k2 = tok("tenant-a", "user-a", scopes=[scopes["a"]], key=priv2, kid="k2")
    t_ub_k2 = tok("tenant-a", "user-b", scopes=[scopes["b"]], key=priv2, kid="k2")
    tenv = base_env()
    tenants_json = json.dumps([{"tenant_id": t, "user_id": "user-a" if t == "tenant-a" else "user-b", "root": str(roots[t])} for t in ("tenant-a", "tenant-b")])
    tenv["GATEWAY_TENANTS"] = tenants_json

    upstream = ThreadingHTTPServer(("127.0.0.1", UPSTREAM_PORT), Upstream)
    page = ThreadingHTTPServer(("127.0.0.1", PAGE_PORT), Upstream)
    threading.Thread(target=upstream.serve_forever, daemon=True).start()
    threading.Thread(target=page.serve_forever, daemon=True).start()
    procs = []
    logs = []
    def spawn(name, cmd, env):
        log = open(WORK / f"{name}.log", "wb")
        p = subprocess.Popen(cmd, env=env, stdout=log, stderr=subprocess.STDOUT)
        procs.append(p); logs.append(log)
        return p
    sup_env = dict(tenv); sup_env["GATEWAY_HOME"] = str(WORK / "supervisor-home"); sup_env["GATEWAY_CACHE"] = str(WORK / "cache")
    edge_env = dict(tenv); edge_env["MCP_PORT"] = str(EDGE_PORT); edge_env["GATEWAY_HOME"] = str(WORK / "edge-home"); edge_env["GATEWAY_CACHE"] = str(WORK / "cache")
    proxy_env = dict(tenv); proxy_env.update({"MODEL_PROXY_PORT": str(PROXY_PORT), "MODEL_PROXY_URL": f"http://127.0.0.1:{UPSTREAM_PORT}", "MODEL_PROXY_CLASSIFIER_MODEL": "synthetic-model", "GATEWAY_HOME": str(WORK / "proxy-home"), "GATEWAY_CACHE": str(WORK / "cache")})
    try:
        supervisor = spawn("supervisor", [VENV_PY, "-m", "agent_gateway.cli.minod", "supervisor", "run", "--interval", "0.5"], sup_env)
        edge = spawn("edge", [VENV_PY, "-c", "from agent_gateway.services.edge.server import main; raise SystemExit(main())"], edge_env)
        proxy = spawn("proxy", [VENV_PY, "-c", "from agent_gateway.services.proxy.token_proxy import main; main()"], proxy_env)
        auth_ua = {"Authorization": "Bearer " + t_ua, "X-Tenant-Id": "tenant-a"}
        wait_http("edge health", EDGE + "/health", auth_ua, timeout=180)
        wait_http("proxy usage", PROXY + "/usage/summary", {"Authorization": "Bearer " + t_ua, "X-Tenant-Id": "tenant-a"}, timeout=90)
        results = {}

        # 1. token-proxy auth matrix
        assert http("GET", PROXY + "/usage/summary")[0] == 401
        for bad in ("garbage", "Bearer forged", "Bearer "):
            assert http("GET", PROXY + "/usage/summary", {"Authorization": bad})[0] == 401, bad
            assert http("POST", PROXY + "/open/v1/chat/completions", {"Authorization": bad}, {"model": "synthetic-model", "messages": []})[0] == 401, bad
        assert http("POST", PROXY + "/open/v1/chat/completions", {}, {"model": "synthetic-model", "messages": []})[0] == 401
        assert http("GET", PROXY + "/usage/summary", {"Authorization": "Bearer " + t_ua, "X-Tenant-Id": "tenant-b"})[0] == 401
        st, _, body = http("POST", PROXY + "/open/v1/chat/completions", {"Authorization": "Bearer " + t_ua, "X-Tenant-Id": "tenant-a"}, {"model": "synthetic-model", "messages": [{"role": "user", "content": "hi"}]})
        assert st == 200 and "proxy-ok" in body and Upstream.calls, (st, body)
        results["proxy_auth"] = "ok"

        # 2. JWT/MCP personal isolation
        ma, mb, mbb = Mcp(t_ua, "tenant-a"), Mcp(t_ub, "tenant-a"), Mcp(t_bb, "tenant-b")
        rem_a = ma.call("remember", {"content": "alpha-secret 本地端到端：缓存失效按批次重试", "context": "mt e2e"})
        assert rem_a.get("success") is True, rem_a
        mem_a = rem_a["memory_id"]
        rec_b = mb.call("recall", {"keywords": ["alpha-secret"], "limit": 5})
        assert "alpha-secret" not in json.dumps(rec_b, ensure_ascii=False), rec_b
        rec_bb = mbb.call("recall", {"keywords": ["alpha-secret"], "limit": 5})
        assert "alpha-secret" not in json.dumps(rec_bb, ensure_ascii=False), rec_bb
        rem_b = mb.call("remember", {"content": "beta-secret tenant-a user-b", "context": "mt e2e"})
        assert rem_b.get("success") is True, rem_b
        assert "beta-secret" not in json.dumps(ma.call("recall", {"keywords": ["beta-secret"], "limit": 5}), ensure_ascii=False)
        assert "beta-secret" not in json.dumps(mbb.call("recall", {"keywords": ["beta-secret"], "limit": 5}), ensure_ascii=False)
        results["personal_isolation"] = "ok"

        # 3. Project scope read/write + tenant/project isolation
        ro = Mcp(t_ua_shared_ro, "tenant-a")
        denied = ro.call("remember", {"content": "shared write must fail", "project_id": "pa"})
        assert denied.get("success") is False and "scope_forbidden" in json.dumps(denied), denied
        nullw = Mcp(t_ua_nullw, "tenant-a")
        denied2 = nullw.call("remember", {"content": "null writable must fail", "project_id": "pa"})
        assert denied2.get("success") is False and "scope_forbidden" in json.dumps(denied2), denied2
        rw = Mcp(t_ua_shared_rw, "tenant-a")
        rem_shared = rw.call("remember", {"content": "项目共享知识：部署批次重试策略", "project_id": "pa"})
        assert rem_shared.get("success") is True, rem_shared
        rec_shared = rw.call("recall", {"keywords": ["共享知识"], "project_id": "pa", "limit": 5})
        assert "共享知识" in json.dumps(rec_shared, ensure_ascii=False), rec_shared
        ub_shared = Mcp(t_ub_shared, "tenant-a")
        rec_ub = ub_shared.call("recall", {"keywords": ["共享知识"], "project_id": "pa", "limit": 5})
        assert "共享知识" in json.dumps(rec_ub, ensure_ascii=False), rec_ub
        denied_read = mb.call("recall", {"keywords": ["共享知识"], "project_id": "pa", "limit": 5})
        assert "scope_forbidden" in json.dumps(denied_read, ensure_ascii=False), denied_read
        assert "project_path_denied" in json.dumps(ma.call("project_lookup", {"path": str(proj_b), "query": "alpha"}), ensure_ascii=False)
        assert "project_path_denied" in json.dumps(mbb.call("project_lookup", {"path": str(proj_a), "query": "alpha"}), ensure_ascii=False)
        results["project_scope"] = "ok"

        # 4. Self isolation in shared scope via MCP + direct installed-package fact probe
        pa_active = Mcp(t_ua_shared_active, "tenant-a")
        pb_active = Mcp(t_ub_shared_active, "tenant-a")
        ag_a = pa_active.call("anchor_get", {"anchor": "self"})
        ag_b = pb_active.call("anchor_get", {"anchor": "self"})
        eid_a = (ag_a.get("anchor") or {}).get("entity_id") if isinstance(ag_a, dict) else None
        eid_b = (ag_b.get("anchor") or {}).get("entity_id") if isinstance(ag_b, dict) else None
        assert eid_a and eid_b and eid_a != eid_b, (ag_a, ag_b)
        la = pa_active.call("anchor_list", {"include_implicit": True})
        lb = pb_active.call("anchor_list", {"include_implicit": True})
        assert str(eid_a) in json.dumps(la) and str(eid_b) not in json.dumps(la), (la, eid_b)
        assert str(eid_b) in json.dumps(lb) and str(eid_a) not in json.dumps(lb), (lb, eid_a)
        # fact isolation on a temp DB using installed wheel (same code packaged in VM)
        sys.path.insert(0, "/tmp/e2e-mt/home/.config/utility/mcp-venv/lib/python3.12/site-packages")
        from agent_gateway.core.principal import Principal, ScopeFilter, ScopeRef
        from agent_gateway.core.scope import bind_identity
        from agent_gateway.services.memory import anchors as mem_anchors, entities as mem_entities, store as mem_store
        tmp_db = str(WORK / "self_probe.sqlite")
        def shared_identity(user):
            pr = Principal(tenant_id="tenant-a", user_id=user, readable_scope_ids=(shared_scope,), writable_scope_ids=(shared_scope,), active_scope_id=shared_scope, mode="jwt")
            rf = ScopeRef("tenant-a", shared_scope, user)
            fl = ScopeFilter("tenant-a", (shared_scope,), shared_scope, mode="global", writable_scope_ids=(shared_scope,))
            return pr, rf, fl
        ia, ib = shared_identity("alice"), shared_identity("bob")
        with mem_store.connect(tmp_db) as conn:
            mem_anchors.ensure_default_anchors(conn, ia[1]); mem_anchors.ensure_default_anchors(conn, ib[1])
        for (pr, rf, fl), val in ((ia, "tea"), (ib, "coffee")):
            with bind_identity(pr, rf, fl), mem_store.connect(tmp_db) as conn:
                mem_entities.upsert_entities(conn, f"m-{val}", {"entities": [{"name": "self", "role": "self", "aliases": ["我"]}]})
                mem_entities.merge_fact(conn, {"subject": "self", "predicate": "likes", "object": val, "anchor_worthy": True, "anchor_reason": "stable preference"}, f"m-{val}")
        with bind_identity(*ia), mem_store.connect(tmp_db) as conn:
            prof_a = mem_anchors.anchor_profile(conn, "self", ia[2], user_id="alice")
        with bind_identity(*ib), mem_store.connect(tmp_db) as conn:
            prof_b = mem_anchors.anchor_profile(conn, "self", ib[2], user_id="bob")
        assert [f["object"] for f in prof_a["facts"]] == ["tea"], prof_a
        assert [f["object"] for f in prof_b["facts"]] == ["coffee"], prof_b
        results["self_isolation"] = "ok"

        # 5. Promotion REST: admin only, audit persisted
        promo_body = {"source_scope_id": scopes["a"], "target_scope_id": shared_scope, "memory_ids": [mem_a], "reason": "mt e2e promotion"}
        st, _, body = http("POST", EDGE + "/api/memories/promote", {"Authorization": "Bearer " + t_ua, "X-Tenant-Id": "tenant-a"}, promo_body)
        assert st == 403, (st, body)
        st, _, body = http("POST", EDGE + "/api/memories/promote", {"Authorization": "Bearer " + t_admin, "X-Tenant-Id": "tenant-a"}, promo_body)
        assert st == 200 and json.loads(body).get("count", 0) >= 1, (st, body)
        db = roots["tenant-a"] / "memory_graph.sqlite"
        with sqlite3.connect(db) as conn:
            rows = conn.execute("SELECT source_scope_id, target_scope_id, actor_user_id, reason FROM promotion_audit").fetchall()
        assert any(r[0] == scopes["a"] and r[1] == shared_scope and r[2] == "admin-a" and r[3] == "mt e2e promotion" for r in rows), rows
        results["promotion"] = "ok"

        # 6. Metrics / trace isolation
        assert http("GET", EDGE + "/api/runtime/status", {"Authorization": "Bearer bad", "X-Tenant-Id": "tenant-a"})[0] == 401
        st, _, metrics_a = http("GET", EDGE + "/metrics", {"Authorization": "Bearer " + t_ua, "X-Tenant-Id": "tenant-a"})
        st2, _, metrics_b = http("GET", EDGE + "/metrics", {"Authorization": "Bearer " + t_bb, "X-Tenant-Id": "tenant-b"})
        assert st == 200 and st2 == 200
        def denied_total(text):
            total = 0
            for line in text.splitlines():
                if line.startswith("agent_gateway_auth_denied_total"):
                    total += int(float(line.rsplit(" ", 1)[1]))
            return total
        assert denied_total(metrics_a) >= 1 and denied_total(metrics_b) == 0, (metrics_a, metrics_b)
        page_a = f"http://127.0.0.1:{PAGE_PORT}/page-a"
        page_b = f"http://127.0.0.1:{PAGE_PORT}/page-b"
        ra = ma.call("read_url", {"url": page_a})
        rb = mbb.call("read_url", {"url": page_b})
        assert "page-a" in json.dumps(ra, ensure_ascii=False) and "page-b" in json.dumps(rb, ensure_ascii=False), (ra, rb)
        # edge trace files are per tenant root
        ta_trace = "".join(p.read_text() for p in (roots["tenant-a"] / "trace" / "gateway-edge").glob("*.jsonl"))
        tb_trace = "".join(p.read_text() for p in (roots["tenant-b"] / "trace" / "gateway-edge").glob("*.jsonl"))
        assert "page-a" in ta_trace and "page-b" not in ta_trace, ta_trace[-500:]
        assert "page-b" in tb_trace and "page-a" not in tb_trace, tb_trace[-500:]
        # memory worker trace ring is filtered by tenant and scope
        ma.call("recall", {"keywords": ["trace-marker-a"], "limit": 1})
        mbb.call("recall", {"keywords": ["trace-marker-b"], "limit": 1})
        st, _, stats_a = http("GET", EDGE + "/api/retrieval/stats", {"Authorization": "Bearer " + t_ua, "X-Tenant-Id": "tenant-a"})
        st2, _, stats_b = http("GET", EDGE + "/api/retrieval/stats", {"Authorization": "Bearer " + t_bb, "X-Tenant-Id": "tenant-b"})
        assert st == 200 and st2 == 200
        ja, jb = json.loads(stats_a), json.loads(stats_b)
        assert ja["stats"]["samples"] >= 1 and jb["stats"]["samples"] >= 1, (ja, jb)
        assert all(e.get("tenant_id") == "tenant-a" for e in ja["recent"]), ja
        assert all(e.get("scope_id") == scopes["a"] for e in ja["recent"]), ja
        assert all(e.get("tenant_id") == "tenant-b" for e in jb["recent"]), jb
        assert all(e.get("scope_id") == scopes["bb"] for e in jb["recent"]), jb
        assert "tenant-b" not in stats_a and "tenant-a" not in stats_b, (stats_a, stats_b)
        results["metrics_trace"] = "ok"

        # 7. Supervisor worker failure isolation
        def worker_pids(tenant):
            out = subprocess.check_output(["ps", "-axo", "pid=,ppid=,command="], text=True)
            pids = {"memory": [], "scheduler": []}
            for line in out.splitlines():
                parts = line.strip().split(None, 2)
                if len(parts) < 3: continue
                pid, ppid, cmd = int(parts[0]), int(parts[1]), parts[2]
                if ppid != supervisor.pid: continue
                role = "memory" if "memory.worker" in cmd else ("scheduler" if "scheduler.worker" in cmd else None)
                if not role: continue
                envd = subprocess.run(["ps", "eww", "-p", str(pid), "-o", "command="], capture_output=True, text=True).stdout
                if f"GATEWAY_TENANT_ID={tenant}" in envd:
                    pids[role].append(pid)
            return pids
        deadline = time.time() + 30
        before_a = before_b = None
        while time.time() < deadline:
            pa = worker_pids("tenant-a"); pb = worker_pids("tenant-b")
            if pa["memory"] and pa["scheduler"] and pb["memory"] and pb["scheduler"]:
                before_a, before_b = pa, pb; break
            time.sleep(1)
        assert before_a and before_b, "supervisor workers missing"
        os.kill(before_a["memory"][0], signal.SIGKILL)
        new_a = None
        deadline = time.time() + 45
        while time.time() < deadline:
            now_a = worker_pids("tenant-a")
            if now_a["memory"] and now_a["memory"][0] != before_a["memory"][0]:
                new_a = now_a; break
            time.sleep(1)
        assert new_a, "tenant-a memory worker did not restart"
        now_b = worker_pids("tenant-b")
        assert set(now_b["memory"]) == set(before_b["memory"]) and set(now_b["scheduler"]) == set(before_b["scheduler"]), (before_b, now_b)
        # single-tenant worker rejects multi-tenant table with exit 2
        bad_env = base_env(); bad_env["GATEWAY_TENANTS"] = tenants_json; bad_env["GATEWAY_HOME"] = str(WORK / "bad-home")
        bad = subprocess.run([VENV_PY, "-c", "from agent_gateway.services.memory.worker import main; raise SystemExit(main())"], env=bad_env, capture_output=True, text=True, timeout=30)
        assert bad.returncode == 2, (bad.returncode, bad.stdout, bad.stderr)
        wait_http("edge health after worker restart", EDGE + "/health", auth_ua, timeout=90)
        results["worker_isolation"] = "ok"

        # 8. JWKS rotation (tenant-a only; tenant-b unchanged)
        (roots["tenant-a"] / "jwks.json").write_text(json.dumps({"keys": [jwk2]}), encoding="utf-8")
        deadline = time.time() + 20
        while True:
            st, _, _ = http("GET", EDGE + "/api/runtime/status", {"Authorization": "Bearer " + t_ua_k2, "X-Tenant-Id": "tenant-a"})
            if st == 200:
                break
            if time.time() > deadline:
                raise RuntimeError("rotated JWKS key was not accepted")
            time.sleep(1)
        st, _, _ = http("GET", EDGE + "/api/runtime/status", {"Authorization": "Bearer " + t_bb, "X-Tenant-Id": "tenant-b"})
        assert st == 200
        results["jwks_rotation"] = "ok"

        # 9. Concurrent multi-user/multi-tenant IPC pool smoke
        def one(args):
            token, tenant, kw = args
            m = Mcp(token, tenant)
            return m.call("recall", {"keywords": [kw], "limit": 3})
        jobs = [(t_ua_k2, "tenant-a", "alpha-secret"), (t_ub_k2, "tenant-a", "beta-secret"), (t_bb, "tenant-b", "alpha-secret")] * 4
        with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
            outs = list(pool.map(one, jobs))
        assert len(outs) == len(jobs)
        assert "beta-secret" not in json.dumps(outs[0], ensure_ascii=False)
        assert "alpha-secret" not in json.dumps(outs[1], ensure_ascii=False)
        assert "alpha-secret" not in json.dumps(outs[2], ensure_ascii=False)
        results["ipc_pool_concurrency"] = "ok"

        print("MT_E2E_OK", json.dumps(results, ensure_ascii=False))
        return 0
    finally:
        for p in reversed(procs):
            if p.poll() is None:
                p.terminate()
        for p in procs:
            try:
                p.wait(timeout=8)
            except subprocess.TimeoutExpired:
                p.kill()
        for log in logs:
            log.close()
        upstream.shutdown(); page.shutdown()

if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        import traceback
        traceback.print_exc()
        print("MT_E2E_FAIL", exc)
        raise SystemExit(1)
