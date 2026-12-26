# 除 UI 外全功能验证（2026-12-26）

被测对象：部署版 `/Applications/Utility.app` 1.3.43（复制到 VM，二进制 SHA-256 `fb52cd14a018f6df1586cdd8192a0cf3e5b76ce9753d6c8e2b21f1de8f6370a9` 与宿主部署产物一致）。

环境：VM `utility-env`（Lume 0.7.0），GUI 会话下 `open -n --env HOME=/tmp/e2e-all/home ...` 启动隔离 HOME；不读取/不触碰宿主生产配置、数据、进程。合成数据（tenant-a/tenant-b、user-a/user-b、synthetic-*、dummy-key），本地 mock 上游 `127.0.0.1:19310/19311`（OpenAI/Anthropic 协议、RSS feed、本地页面）；隔离端口 19301/19302/19310/19311 与多租户 19101/19102/19200/19201。VM 无 tmux；外网可直连 Bing、Google 不可达；系统代理指向未运行的 `127.0.0.1:7897`。

证据级别（TST-07）：L1 存在性 / L2 行为 / L3 端到端。

## 1. 真实打包 app 首启、服务编排、重启与退出（L3）

- 首启：`open -n --env ... /tmp/e2e-all/Utility.app` → 日志 `Installed agent_gateway-0.1.0-py3-none-any.whl`；`MemoryWorker`/`TokenProxy`/`SchedulerWorker`/`GatewayEdge` ready；`GET /health`（19301）200 `ready:true`、`GET /health`（19302）200。
- 二次启动复用：日志 `agent_gateway-0.1.0-py3-none-any.whl already installed`，服务恢复。
- 优雅退出：`osascript -e 'tell application "Utility" to quit'` → 日志 `[Shutdown] menu tasks terminated`、`workspace persisted`、`mesh stopped`，退出后应用与子进程列表无残留（仅保留测试用 mock）。

## 2. CLI 自检子命令（L2/L3，隔离 HOME）

| 命令 | 退出码 | 关键输出 |
|---|---|---|
| `utility config --migrate --dry-run` | 0 | `missing=0`；最小配置下 `added ai.apiKey...`、`added ...` |
| `utility settings-check --coverage` | 0 | `coverage: 125/125` |
| `utility settings-check --roundtrip` | 0 | `roundtrip: ok` |
| `utility settings-check --render <dir>` | 0 | `render: 14 categories`，生成 14 个 PNG（general/mcp/proxy/rss/tasks/prompts/...） |
| `utility setup-check` | 0 | `python: ok version=3.12.16`；`gateway: ok version=agent_gateway-0.1.0-py3-none-any.whl`；本次 VM 迁移后 tmux 仍 missing |
| `utility workspace-check --state/--roundtrip <file>` | 0 | `roundtrip: ok`、`workspaces: 1`、`sessions: 0`、`selected: ws-e2e` |
| `utility workspace-check --sessions legacy-sessions.json --dry-run` | 0 | `workspaces: 1`、`sessions: 1`、`main: sess-legacy-1` |
| `utility workspace-check --sessions ... --reattach <document>` | 0 | `reattach: ok`、`workspace: ws-e2e ... main: sess-legacy-1` |
| `utility workspace-check --restore <document> --live ...` | 0 | `rebuild-main: true` 计划输出 |
| `utility archive-check --root ... --scopes` | 0 | `available: config,memory,local,terminal,notes`；`default: ...` |
| `utility archive-check --export <zip> --scope config,notes` | 0 | 写出 archive.zip（2 files）；导入端 `--dry-run` `validate: ok`；实际 `--import --remap notes=...` `apply-core: ok`、`apply-external: ok` |
| `utility archive-check --roundtrip` | 0 | `roundtrip: ok` |
| `utility render --url http://127.0.0.1:19310/page-js --timeout 10` | 0 | `ok:true`、`RENDER-E2E-MARKER`、`status: ok` |
| `utility graph --sync --root /tmp/e2e-all/project` | 0 | `files=2 symbols=4 edges=2 elapsedMs=1142`，写入租户状态目录 |
| `utility -a "sleep 8" --dir /tmp/e2e-all/agent-project` | 0 | 初始 2 files/4 symbols/2 edges → watcher 增量 2 files/6 symbols/4 edges；`indexer.json` 退出清空；`Agent exited (exit code: 0)` |
| `utility rss --fetch` / `--unread` / `--mark-read <id>` / `--mark-all-read` | 0 | 抓取 2 条新内容；按 ID 标记已读后 unread 1；全部已读生效 |
| `utility rss --digest --dry-run` | 0 | `unread=... candidates=...` |
| `utility rss --digest --fetch --date 2026-12-26` | 0 | `articles=1 filtered=1 failed=0 failedFeeds=0`，写出 `notes/RSS/2026/四季度/2026-12-26.md`（含质量保留文章与过滤项） |
| `utility workspace status --json` / `list` | 0 | 返回 `ws-e2e` workspace 卡（status offline、startable true） |
| `utility workspace enable/disable --workspace ws-e2e --start-command ...` | 0 | `workspaces.json` 的 `protocol.enabled`/`startCommand` 正确增删改保留 |
| `utility workspace send --to ws-e2e --kind notify --text ...` / `inbox --service ws-e2e` | 0 | 返回消息 id，inbox 读回同一消息 payload |
| `utility websearch --query "Swift programming language"` | 1 | 返回合规失败 JSON：`ok:false`、`status:"network_error"`、`error:"Could not connect to the server."`（VM 系统代理 127.0.0.1:7897 未运行且直连 Google 不可达；非代码路径失败） |
| `utility config --dry-run`（无 `--migrate`） | 0 | 打印帮助（命令要求 `--migrate`，按设计 `CleanExit.helpRequest`） |

## 3. MCP 全工具与网关 REST API（L3）

脚本 `verify_all.py`（由 VM 内应用 venv Python 运行）结果 `SUMMARY 56/56`、`VERIFY_ALL_OK`，明细见 `verify-all.out` / `verify-all.json`：

- MCP 协议：`initialize`；`tools/list` 25 个工具（24 个内置 + 动态 skill 工具 `synthetic_skill`，需 skill 位于 notes/MCP/Skills 且服务启动时注册）。
- 记忆工具：`remember`、`remember_batch`（2/2 成功）、`recall`（关键词+语义层+无记忆命中时 notes 回退命中知识库笔记）、`memory_get`、`memory_expand`、`memory_graph`、`anchor_get("self")`、`anchor_list`、`catch_up`、`set_memory_processed`、`forget` 均返回预期结构；`memory_graph`/`anchor` 数据来自隔离库。
- 项目工具：`project_lookup`（path / project_id）、`project_impact`（callers 含 alpha）、未登记路径 `project_path_denied`。
- 读取与资源：`read_url` 本地抽取成功（899 chars）、失败返回 `ok:false+error_code+attempts`；`tool_resource` 读取 skill references 内容并拒绝 `../../etc/passwd` 穿越。
- 搜索：`websearch_engine` 实际返回外网结果（Bing/DuckDuckGo 级联，Excerpt 为真实结果标题/URL）；VM 直连 Bing 200、Google 不通。
- Mesh 服务工具：`service_list` / `service_register`（directory）/ `service_probe` / `service_heartbeat` / `service_send` / `service_inbox` / `service_start`（already_running）/ `service_deregister` 全链路通过。
- REST API：`/api/prompts/reload`、`/api/summarize`、`/api/llm/chat`、`/api/read`（本地 + `render:true` 渲染兜底见 `RENDER-E2E-MARKER`，tier=render）、`/api/quality/score`（分数 80、engine=llm、gates 通过）、`/api/quality/score_batch`、`/api/quality/stats`、`/api/memory/add_knowledge`、`/api/memories/recent`、`/api/memories/processed`、`/api/memories/status`、`/api/memories/archive`（run/rollback/GET）、`/api/memory/schedules`、`/api/memory/anchor-summaries`、`/api/memory/snapshot/export`（schema `agent-gateway/memory-snapshot/v1`，6 points）→ 缺目录 restore 400 拒绝 → 有效 restore `status:"restored"`、`/api/consolidation/run`（dry_run）、`/api/retrieval/stats|diagnose|rebuild/status`。
- 本地模式鉴权：网关 REST 带 `Authorization: Bearer bogus` → 401 `{"ok":false,"error_code":"unauthorized"}`。

## 4. Token Proxy（L3，mock 上游 19310）

脚本 `verify_all.py` 与 `proxy_extra.py`：

- 健康 `/health` 与用量 `/usage/summary`、`/usage/tools`、`/usage/layers` 200。
- OpenAI 直通、Anthropic 直通、OpenAI→Anthropic 协议转换、Anthropic→OpenAI 协议转换均 200 且正文/结构正确。
- 流式：OpenAI SSE（delta 拼接 `synthetic-ok`）与 Anthropic SSE（`text_delta` 拼接 `synthetic-ok` + 注记）均 200。
- 路径：`/v1/*`、`/open/*`、`/raw/*` 均 200；`/raw` 透明（不截断、不去重、无注记），`/open` 与 `/v1` 执行改写（截断标记+去重注记）。
- 改写：长 Bash tool_result 截断（`[... N bytes truncated ...]`）；重复 tool_result 替换为复用注记（第二次起）；请求 assistant 注记回声被剥离（`prose_kept:true`、`echo_removed:true`）。
- 响应注记：Anthropic 非流式正文追加 `claude-synthetic | 10 context | no rewrite`；流式同。
- 分类器：`User-Agent: claude-code/...` + 短非流式请求命中 `claude-classifier` → 上游 model 覆盖为 `classifier-synthetic`、`max_tokens` 由 50 提升到 256；无 `<severity>` 标签时重试上游一次（2 次调用）后 fail-closed 原样透传。
- 上游 `Accept-Encoding` 不透传客户端值（客户端 `gzip, br`，上游为代理白名单 `gzip, deflate, br, zstd`）。
- 本地模式带 `Authorization` 请求被拒 401（`code:"unauthorized"`）。

## 5. 任务与内置任务（L3）

- 用户任务 `sh` / `js` / `py` 三类 cron 每分钟任务在重启后按分钟各执行一次，输出 `task-sh-ok` / `task-js-ok` / `task-py-ok`（`task-*.out`）；`task_state` 表持久化 `mcp-summary`、`e2e-sh`、`e2e-py`、`e2e-js` 的 `last_fire`，重启不重复触发同一分钟。
- `py` 任务在 VM 首次（系统 `python3` 为 Xcode CLT 占位）失败并写入错误日志；第二次启动注入 venv `PATH` 后成功（验证任务环境/回归）。
- 内置任务注册：日志 `[MCP] Summary task registered (cron: 0 18 * * *)`、`[RSS] Daily task registered (manual)`。
- 摘要任务 L3：删除 `mcp-summary` 的 `task_state` 后重启，应用在 gateway edge 就绪前即补触发（冷启动竞态，详见“观察与限制”）；服务就绪后以同一摘要入口与环境（`GATEWAY_HOME/GATEWAY_CACHE/GATEWAY_CONFIG/MEMORY_SERVER_URL=http://127.0.0.1:19301/GATEWAY_TENANT_ID=local`）实际执行：处理 1 条未处理记忆，`Files written: 1` → `notes/Extracts/tech/synthetic_cache_retry_note.md`，`summarize_last_run` 更新；再次触发被 6 小时冷却拦截（`duplicate-trigger guard`，设计行为）。
- RSS 内置任务命令等价路径已通过 `rss --digest --fetch` 验证（mock feed + mock LLM 摘要/标题/质量评分）。

## 6. 多租户加固回归（L3，部署包 wheel）

- 用部署 app 安装到隔离 HOME 的 wheel 复跑 `mt_e2e.py`（VM 端口 19101/19102/19200/19201）：
  `MT_E2E_OK {"proxy_auth": "ok", "personal_isolation": "ok", "project_scope": "ok", "self_isolation": "ok", "promotion": "ok", "metrics_trace": "ok", "worker_isolation": "ok", "jwks_rotation": "ok", "ipc_pool_concurrency": "ok"}`（`mt-e2e-rerun.out`）。

## 7. 观察与限制

- 冷启动竞态（观察项，非本次改动引入）：`mcp-summary` 若在应用启动的补触发路径命中且 gateway edge 尚未就绪，摘要入口会拉取失败并快速退出；该次任务在 `task_state` 记为已触发。正常定时（应用已运行）不受影响，本次未等待真实整点验证。
- VM 环境限制：无 `tmux`（终端面板/tmux 会话交互未做 GUI 级验证；workspace 模型、会话迁移/恢复计划与 workspace CLI 协议已验证）；无可用系统代理且直连 Google 不可达（CLI `websearch` 返回规范 `network_error`；网关 `websearch_engine` 经可用引擎返回真实结果）；未配置 `shortcuts` 快捷指令（`shortcuts` 型任务未验证）。
- 真实 LLM 未调用：使用本地 OpenAI/Anthropic 兼容 mock 上游验证完整协议链路与业务字段；生产凭据/配置/进程均未触碰。
- UI 交互（热键、面板、剪贴板、翻译面板、Stage、菜单栏、OCR、终端窗口）按用户要求排除；设置页离屏渲染 14 分类通过。
