# 2026-12-29 审计缺陷修复

范围（两仓）：修复 2026-12-29 审计确认的 8 项问题，按切片实现并逐项验证。

| 切片 | 问题 | 仓 | 状态 |
| --- | --- | --- | --- |
| 1 | 启动错误日志早于 GATEWAY_LOG_ROLE 写入 | agent-gateway | 已完成 |
| 2 | 渲染器非零退出丢结构化错误码 | agent-gateway | 已完成 |
| 3 | 只读 SQLite mode=ro 在 WAL 无旁路文件时失败 | agent-gateway | 已完成 |
| 4 | 项目图 git_head 不能证明索引等于 HEAD | agent-gateway | 已完成 |
| 5 | graph.log op=sync 摘要恒 0（及 unresolved 监测） | agent-gateway | 已完成 |
| 6 | cold payload 缺 owner/visibility/protected | agent-gateway | 已完成 |
| 7 | Python/Swift UDS socket 路径回退不一致 | agent-gateway + utility | 已完成 |
| 8 | fact_relevance 权重阈值硬编码 | agent-gateway + utility(契约) | 已完成 |

非目标：不提交推送，不部署（生产回填按用户后续授权单独执行，见下）。

## 证据

各切片以对应回归测试为 L2 证据，交叉契约以两仓契约/文档检查为 L1。

- gateway 全量：`PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .` → 2324 tests OK（skipped=1），rc=0
- gateway 质量门：`ruff format --check`、`ruff check`、`mypy`（276 source files）、`--check-contracts`、`--check-config-schema`、`scripts/check_docs.py`（55 files）、`scripts/check_overfitting.py`（758 files 0 findings）均 rc=0
- utility：`swift build` rc=0；`bash scripts/run-tests.sh` 359 tests 0 failures、9/9 checks rc=0；`scripts/gen-contracts.py --check`、`scripts/check-contracts.py`（17 checks）、`scripts/check-doc-contracts.py`（67 files）、`scripts/check-docs.py`（52 files）、`scripts/check-overfitting.py`（698 files 0）、`scripts/check-dynamic-access.py`、`xcrun swift-format lint`（改动文件无告警）均 rc=0
- 端到端：`bash scripts/e2e-isolated.sh` L3 rc=0（临时 HOME：首建 4 symbols/2 edges、watcher 增量 6 symbols、lookup/impact ok、索引器退出清理）
- 未执行生产数据迁移/回填写入；冷层生产数据修复需用户另行授权后运行 `scripts/migrate_cold_scope.py --apply`


## 部署后验证与生产回填（2026-12-29，用户授权）

- 部署验证：运行中 Utility 1.3.64；安装 wheel 关键模块与仓库源码一致；`/health` 全组件 ok；四个角色日志各自写入新文件，旧 `server.log` 不再增长；渲染器状态码（`render_timeout`/`network_error`/`invalid_url`/`render_failed`）映射与消息格式实测正确；UDS 生产短路径存在且与 transport 一致，长路径回退按 100 字节规则；生产只读 SQLite 经 `connect_readonly` 读取正常且 `integrity_check=ok`。
- 冷层回填：先停止服务并备份 Qdrant 目录与 `memory_graph.sqlite`（同时间戳 `.bak-cold-scope-*`），以仓库源码执行迁移（含本次新增的 SQLite `metadata.protected` 回填修复与回归测试）。dry-run 全量识别、apply 完成 payload 与 SQLite 关联重写；回填后 Qdrant 字段计数与 SQLite cold 行/点 id 全部一致、完整性 ok；二次 dry-run `changed=0` 幂等；重启后健康检查通过。迁移期间 worker 出现短暂 `storage_locked` 并在锁释放后自动恢复，无并发写入或数据损坏。
- 图表重建：2026-12-29 经用户授权，先以 sqlite `.backup` 备份 4 个生产 `graph.sqlite`（`.bak-engine2-20261229102558`），再优雅停止 2 个旧 graph indexer（其余 2 个无活跃 indexer），用部署版 `utility graph --sync --root` 逐库重建。4 库均为 `engine_version=3`、`schema_version=1`、`up_to_date=true`、`integrity_check=ok`，`graph.log` `op=sync` 记录的 edge/unresolved 计数与 `store.stats()` 一致；其中干净工作区 1 个 `git_clean=1`/`head_matches=true`，3 个有未提交改动的工作区按设计记录 `git_clean=0`/`head_matches=false`。旧 agent 会话进程仍存活，indexer 标记已清理，后续请求会按当前安装 wheel 重启新 indexer。
- 复跑质量门：gateway 2324 tests OK（skipped=1）、ruff format/check、mypy 276 source files 全部 rc=0。

## 检索性能 / 冷层 id / 文件 locator（2026-12-29 第二轮）

用户确认处理 1/2/3（recall 串行 p95、冷层返回 id 悬空、project_lookup 文件 locator 为 0），近失补位机制（历史设计 D1）不动。

- 检索并行：`Pipeline.run_query` 多 query variants 并行、`_retrieve` 同 stage 多 arms 并行，线程池传播 contextvar scope filter；`ColdMemoryArm` episode 展开按 seed 并行预取候选，`_expand_edges` 多 seed 并行查邻居；固定合并/排序/截断顺序。threading 回归覆盖并发、保序与 scope 过滤。
- 冷层 id：`find_nodes_by_point_ids` 批量解析 `metadata.point_id`/`legacy_id`/`legacy_ids`/`node_id` 并按 `node_visible` 过滤；冷层召回与 episode 展开返回 canonical node id，heat 仍用原始 point id；`plan_point`/`_rewrite_graph` 重写 id 时写入 `legacy_ids`。
- 文件 locator：图库 `files.line_count`（旧库自动补列），增量/全量扫描写入，`project_lookup` 文件命中原 `line=0/end_line=0` 改为 `startLine=1`/`endLine=line_count`（旧库回退最大符号 end_line 或 1）；`ENGINE_VERSION=4`、`SCHEMA_VERSION=2`，两仓契约与 Swift 生成协议同步。

验证：gateway 2331 tests OK（skipped=1）、ruff format --check/ruff check、mypy 554 source files、--check-contracts、--check-config-schema、check_docs（55）、check_overfitting（758 files 0）；utility `swift build`、`bash scripts/run-tests.sh` 359 tests 0 failures 9/9、`bash scripts/e2e-isolated.sh` rc0、`gen-contracts.py --check`、`check-contracts.py`（17）、`check-graph-contract.py`、`check-doc-contracts.py`（67）、`check-docs.py`（52）、`check-overfitting.py`（698 files 0）均 rc=0。

未解决：生产冷层已于本轮之前迁移并重写 id，存量行没有 `legacy_ids`；新召回返回 canonical node id 已不再悬空，但历史 trace 中的旧 point id 仍无法解析，补齐需用户授权后基于迁移前 Qdrant 备份回填。未触碰生产。

## 部署验证、冷层 legacy_ids 回填与项目图重建（2026-12-29，用户授权）

- 部署验证：Utility 1.3.65 运行中（PID 61205；token-proxy 61274、memory-worker 61275、scheduler-worker 61277、gateway-edge 61279）；`/health` 全组件 ok、`127.0.0.1:8613/health` ok；安装 wheel 276 个 `.py` 与源码逐文件哈希一致；bundle 21 个 Gateway 资源与 `Sources/Gateway` 完全一致；部署后 11 个角色日志文件 0 ERROR/Traceback，旧 `server.log` mtime 停在部署前。
- 冷层 legacy_ids 回填：以迁移前 Qdrant 备份 `qdrant_data.bak-cold-scope-20261229092157` 的 1920 个 cold point 与旧 SQLite 备份按 `content_hash` 唯一匹配（1920/1920，旧 point id 与 Qdrant 备份 1920/1920 一致），先在线备份 `memory_graph.sqlite.bak-legacy-ids-20261229110626`；单事务写入全部 1920 行 SQLite `metadata.legacy_ids`（保留既有 `legacy_id`，加入旧 point id 与旧 node id），写入后 `integrity_check=ok`，批量解析旧 point/旧 node 均 1920/1920 命中当前 node，0 缺失、无跨行冲突；未修改 Qdrant payload（其无嵌套 metadata，解析走 SQLite）。回填期间/后服务健康正常。
- 项目图受控重建：先以 sqlite backup 备份 4 个库为 `.bak-engine3-20261229110626`，优雅停止 utility indexer PID 61538（`indexer.json` 清零），用部署版 CLI `utility graph --sync --root` 重建 4 个库（286/11165/8038、554/11069/24869、113/2546/1141、1474/44350/23979，均为 files/symbols/edges），全部 engine 4/schema 2、`files.line_count` 全量非零、`integrity_check=ok`；`graph.log op=sync` edge/unresolved 与 `GraphStore.stats()` 一致（3659/4486/21365/5614 unresolved）；`project_lookup` 实测 4 个项目文件命中 `startLine=1`/`endLine=line_count`；1 个干净工作区项目 head_matches=true，其余 3 个有工作区改动的项目为 false。

## 笔记 scope 目录与代理规则注入修复（2026-12-29 第三轮）

用户指出 local 不应追加 scope，生产笔记目录布局异常。核查确认：

- 异常根因：旧版 `_migrate_legacy_notes` 在绑定个人 scope 时将基础笔记整体迁入 `scopes/personal:<user>`（生产基础目录只剩旧残留，`MCP/System_Prompts.md`、Skills 等位于 scoped 目录）；token-proxy 本地模式不绑定身份因此读取基础目录，规则注入静默失效。local 追加 scope 本身是错误逻辑。
- 修复：新增 `core.scope.bound_scope_id`，本地租户固定返回空，命名租户仅返回绑定的活动 scope；`config.notes_dir`、`NotesSettings.from_config`、规则注入、动态 skills、摘要入口、提示词缓存 key、embedder 查询缓存 key 与 retrieval trace 统一使用该解析，`NotesSettings` 不再二次拼接；`summarize.main` 绑定环境租户上下文；规则文件缺失按路径告警一次并复用 `system_prompt_read_failed`。
- 回归测试：本地基础目录规则注入且忽略 scoped 文件、JWT 绑定 scope 注入、缺失告警一次；本地环境 skills 走基础目录且命名租户绑定 scope 走 scoped 目录；本地即使绑定 scope 仍解析基础 notes；命名租户 JWT NotesSettings 单层 scoped；`summarize.main` 绑定环境上下文。
- 文档：两仓中英文架构/指南/参考与 utility token-proxy 架构文档同步：本地租户不使用 scope 目录，命名租户绑定活动 scope 时使用 `<notes root>/scopes/`。
- 验证：gateway 全量 2339 tests OK（skipped=1）、ruff format/check、mypy 554 source files、contracts/config schema、check_docs 55、check_overfitting 758 files 0；utility check-docs 52、check_overfitting 698 files 0 均 rc=0；按生产环境变量只读确认本地路径解析到笔记根目录且不读取 scoped 目录。

## 生产笔记目录恢复（2026-12-29，用户授权）

- 备份：将整个生产 notes 目录 `cp -a` 备份为相邻目录 `notes.bak-scope-merge-20261229114028`，`diff -qr` 校验 rc=0、无差异。
- 合并：将 `scopes/personal:<user>/` 下 2205 个文件合并回基础 notes；仅 `.DS_Store` 与 `MCP/Rules/norms_global.md` 冲突，采用 scoped 版本并保留原基础版本于备份；空 `scopes` 目录清理，`.git` 移回基础 notes 根；基础 notes 现 2224 个文件（不含 `.git`）。
- 校验：备份中 scoped 文件 2205/2205 在基础目录存在且内容一致（0 缺失、0 mismatch）；原基础文件除 2 个冲突外 19/19 保留；`.git` 恢复且 `rev-parse --is-inside-work-tree=true`；按生产环境只读实跑本地规则注入 1 条、动态 skills 发现 12 个。未提交未部署。

## 工具状态/延迟与归因/RSS 日志去重/基座契约余量（2026-12-29 第四轮）

- gateway：Anthropic 缺失 `is_error` 的 tool_result 按成功记录；`api_usage` 新增 `session_key`（索引与旧库补列），`tool_output_log` 新增 `duration_ms`（同会话上一响应结束到本次请求到达），`usage_cost` 输出新增 `attribution.request_type/tool/session`；文档同步。
- utility：RSS 抓取/日报日志恢复独立 `rss_daily.log`；URL 归一化与入库去重按 scheme/host 小写、去 fragment 与尾斜杠（path/query 保持大小写）；迁移 v6 清理大小写重复（保留未读）、v7 按 feed 最早 `created_at` 回填；部分 feed 失败写日报后抛 `partialFetchFailed`（退出 1/通知）；补迁移/归一化/错误文案回归测试。
- 基座契约：两个外部业务项目的 CLAUDE.md 分别压缩至 187/144 行，保留 core 块与全部知识索引条目。
- 验证：gateway 2352 tests OK（skipped=1）、ruff format/check、mypy 277、contracts/config schema、check_docs 55、check_overfitting 759 files 0、git diff --check；utility run-tests 362 tests 0 failures 9/9 checks、docs 52、overfitting 699 files 0、git diff --check。
- 未执行：未提交、未部署；生产 RSS v6/v7 迁移与 gateway 新列迁移需部署后生效，需用户授权部署。
