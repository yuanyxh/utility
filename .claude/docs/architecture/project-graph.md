# 项目依赖图（graph.sqlite）

`utility -a` 触发 gateway 在租户状态目录写图库（`<tenant_root>/projects/<sha256(realpath(project_root))[:16]>/graph.sqlite`，local 租户 root 默认 `~/.config/utility/`），MCP 工具 `project_lookup` / `project_impact` 读租户项目注册表白名单内的图库。
两个工具接受 `project_id` 或已登记项目根 `path`；旧 `.utility/` 状态目录的兼容回退已移除。
旧 `.utility/deps.sqlite` 扫描链已于 2026-11-02 移除，图库是唯一的项目索引。

## 组件

| 层 | 位置 | 职责 |
|---|---|---|
| 宿主 | `Sources/Scanner/Graph/` | 常驻进程生命周期、文件事件、启动对账触发 |
| 服务 | agent-gateway `services/graph/indexer.py` | JSON-Lines 协议；解析、绑定、写库 |
| 扫描 | `services/graph/project_scan.py` | walk、include/exclude、stat/hash 对账、全量重建 |
| 存储 | `services/graph/store.py` | 唯一 schema 所有者；原子替换、增量写、stale 回收 |
| 刷新 | `services/graph/refresh.py` | 查询触发 30 秒后台重建；每项目一个任务 |
| 查询 | `services/graph/tools.py` | 只读 SQLite，返回 provenance |

## 数据流

1. 宿主 watcher 只发文件事件；`GraphScanner` 不再收集文件或写库。
2. 启动时 `GraphScanner.syncScan()` 发 `sync`；gateway 自己 walk、按 `size + mtime + hash` 判断变化。
3. 有任何变化或版本不一致时，gateway 全量解析并单事务 `replaceGraph`；无变化直接返回 stats。
4. 增量：watcher 调 `indexFile`，gateway 读文件、校验 hash、解析并 `replaceFile`；`force=false` 且 hash 未变时返回 `unchanged`。
5. 删除走 `remove_file`，语义为**路径子树**，目录删除会清掉其下全部文件并把入边标 stale。

## 查询触发刷新（2026-11-04）

索引器启动时把 PID、进程启动时间和项目根写入租户状态目录 `<tenant_root>/projects/<sha256(realpath(project_root))[:16]>/indexer.json`；索引器正常退出时从列表移除自己，崩溃留下的条目由下一次查询用 `ps` 状态和启动时间清理。

`project_lookup` / `project_impact` 先读登记表。有活索引器直接返回当前结果；没有则安排一个 30 秒后执行的后台任务。任务再查一次登记表，拿不到租户状态目录下的 `refresh.lock` 就说明另一个 gateway 进程正在刷新，直接结束；拿到锁后调用 `project_scan.sync()`。`sync` 自己判断图库版本、根目录、文件增删和 `size + mtime`，没有变化时立即返回。

查询不等待扫描：第一次仍是旧结果，下一次查询才是新结果。刷新与索引器启动的短窗口不加跨进程图库写锁，依靠 SQLite 写事务串行和下一次扫描纠正。

## 日志（2026-11-18）

索引日志写租户状态目录下的 `graph.log`，与图库同目录。路径决定的唯一入口是 gateway `services/graph/logging_setup.py` 的 `graph_logger()`；`analysis.py` 与 `indexer.py` 都从它取 logger，禁止各自 `setup_logging("graph")`——两处同时建 handler 时，先 import 的把路径定死，后者被 `if root.handlers: return root` 静默吞掉。

| 项 | 说明 |
|---|---|
| 行格式 | JSON Lines，含 `ts`（UTC ISO8601）、`trace_id`、`op`、`project`、`file`、`elapsed_ms`、`edge_count`、`unresolved_count`；`op=sync` 的摘要取 `stats.edges` 与 `stats.unresolved`，不再恒为 0 |
| 轮转 | `RotatingFileHandler`，`logging.maxSize` 默认 10 MB，`backupCount` 3 |
| root 来源 | 常驻进程取 `argv[1]`；CLI 取 `--root`；都没有则回退 `~/.cache/agent-gateway/graph.log` |
| 与 Swift 日志 | Swift `GraphLog` 写 `~/Library/Logs/Utility/graph.log`，记 `ping`/`status`；Python 记索引明细，两者不合并 |

2026-11-18 之前所有项目共写 `~/.cache/utility/graph.log`。每个项目的 indexer 是独立进程，各自持有 `RotatingFileHandler`，rollover 按各自 fd 位置判断而非文件真实大小，互相改名对方正在写的文件，表现为 `.1`/`.2` 的 mtime 不单调。落项目目录后竞争消失。

## 检索层接入（2026-11-02）

`project_lookup` 走 `Pipeline("project_lookup")`：单臂 `ProjectLookupArm` + `MaxScoreFusion` + `PassThroughGate`。

- 打分是**位次分** `1/(rank+1)`（`score_kind="rank"`），不引入拟合权重；图查询本身已按精确/路径优先级排序
- `kind` / `file_path` 固定在 arm 构造器，不走 filters
- 空 query overview、目录缺失、图库缺失在 handler 短路，保持原响应
- 响应条目是 `name/kind/file/startLine/endLine/callerCount/resolver`，`include_callers=true` 时额外返回 `topCallers`；文件命中的 locator 为整文件 `startLine=1`、`endLine=line_count`；`trace_id` 前缀由 `gl_` 变为 Pipeline 的 `rt_`
- `project_impact` 仍是确定性图遍历，不接 Pipeline

## 未解决引用分类（2026-11-19）

`unresolved.reason` 的 `external` 判据：receiver 只有是类型（`TYPE_KINDS`）、导入命名空间或模块路径才算项目内符号；函数体内的局部变量、字面量、Swift 链式调用结果（如 `Bundle.main.object(...)`、`Text(...).font(...)`）与 Python 内置或无法解析到项目文件的绝对导入名/别名判 `external`，不再落 `no_binding`。Swift `attribute` 节点（如 `@MainActor`）与内置 `defer` 不作为调用引用。resolver/parser 行为变更不会自动触发重建，需 bump `ENGINE_VERSION`（当前 `4`，`SCHEMA_VERSION` 当前 `2`）或删库后重建。

## 索引可信度（2026-12-29）

`meta` 记录 `git_head`、`git_tree`（`HEAD^{tree}`）、`git_clean`（全量构建时工作树干净为 `"1"`）与 `built_at`/`updated_at`。`project_scan.head_matches(db, root)` 只有在 `git_head` 非空且等于当前 HEAD、`git_tree` 等于当前树、`git_clean == "1"` 且当前工作树干净时才返回真；增量写入 `stamp_freshness` 会把 `git_clean` 置 `"0"`，缺失 `git_head` 或树变化会触发全量重建。

## 不变量

- **符号 key 含行号**：`sym_key = sha1(path|name|kind|signature|start_line)`。`replace_file` 必须按 `(name,kind,signature)` 把旧 key 的入边重绑到新 key，否则编辑任意上方一行就让该符号的 impact 永久失效。
- **写入前按 key 去重**：压缩的单行 JS 产物会重复产出同 `sym_key` 的符号，`replace_graph` / `replace_file` 必须先 `unique_symbols()`，否则全量 `sync` 触发 `UNIQUE constraint failed: symbols.sym_key`。
- **stale 可恢复**：删除文件时同时把 `file:<path>` 入边标 stale；重建同路径文件时复活这些入边。
- **stale 回收**：`sync` 前后各执行一次 `delete_dangling_stale_edges()`，删除目标符号/文件已不存在的 stale 边；仍存在的目标保持可恢复。
- **引擎版本一致**：`services/graph/constants.py` 的 `ENGINE_VERSION` / `SCHEMA_VERSION` 是唯一源，导出到 `contracts/graph.json`；Swift `GraphProtocol` 由 `check-graph-contract.py` 校验。
- **文件行数入图**：`files.line_count` 由扫描/增量写入时按文件字节计算（空文件为 1，末尾无换行按多一行计）；旧库 `GraphStore` 打开时自动补列，查询对缺失值回退符号最大 `end_line` 或 `1`，保证文件命中 locator 非零。
- **扩展名唯一源**：python `services/graph/constants.py` 是扩展名/语言族唯一表；Swift 侧对应 `GraphProtocol.languagesByExtension`，只用于 watcher 事件过滤，并由契约脚本断言一致。
- **Watcher 入图白名单**：`FileWatcher.processChanges` 只把 `ScannerConfig.shouldInclude` 通过且是普通文件的路径发给 indexer；目录与无 parser 扩展名在客户端截断，不再依赖 indexer 报错。
- **解析器独立降级**：`parsers/__init__.py` 逐语言 try-import，缺一个 grammar 只禁用该语言，ping 仍可用。
- **项目白名单（阶段 3）**：`project_lookup`/`project_impact` 与建图只接受租户注册表 `<tenant_root>/projects.json`（或租户配置 `projects`）中的 `project_id` 或登记路径；未登记、相对路径、`..` 与符号链接越界返回 `project_path_denied` 且不读文件、不建图；注册表损坏移入废纸篓并拒绝请求。utility 在启动、首次加载及工作区增删时自动把 local 工作区登记到该文件（`WorkspaceProjectRegistry`），手工登记条目保持不变；登记项不含 `scope_id`。项目声明配置固定 `<project_root>/.agent-gateway/config.json`，项目状态位于租户 root 下 `projects/<sha256(realpath(root))[:16]>/`（`graph.stateDir`/`GATEWAY_PROJECT_DIR` 仅相对路径，绝对或逃逸拒绝），命名租户必须 `ownership.tenant` 匹配，旧项目内 `.agent-gateway/graph.sqlite` 不迁移按租户路径重建。
- **常驻进程单线程**：stdin 请求串行处理；DB 写与解析在同一线程。
- **日志单一入口**：graph logger 只能由 `services/graph/logging_setup.py` 创建，模块级 `setup_logging("graph")` 会让先 import 者决定路径。
- **退出**：`Darwin.exit` 跳过 defer，`AgentRunner` 必须显式 `watcher.stop()` → `graph.stop()`；PID 由 `onProcessChange` 回填供信号处理使用。索引器 `main()` 的 `finally` 把自己从 `indexer.json` 移除。

## 验证

```bash
# agent-gateway
PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .
.venv/bin/ruff check src/agent_gateway/services/graph tests/graph
PYTHONPATH=src .venv/bin/python -m agent_gateway.cli.minod graph index --root /tmp/demo --json
# utility
swift build
python3 scripts/check-gateway-entries.py --entries Sources/Gateway/entries.json
python3 scripts/check-graph-contract.py --contract Sources/Gateway/graph.json
bash scripts/e2e-isolated.sh   # 临时 HOME：首建 + watcher 增量 + lookup/impact
```
