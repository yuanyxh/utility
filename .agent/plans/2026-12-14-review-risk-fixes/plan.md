# 2026-12-13 审查重复风险项修复计划

- 状态：待执行（用户 /goal 已授权）
- 窗口：2026-12-14
- 仓库：agent-gateway（代码/数据/契约）、utility（VERSION、镜像）、notes/MCP/Skills/projects_review（自检）
- 目标：让 7 个重复出现的风险项在写入侧有回归守卫、在数据侧有一次性治理、在报告侧不再误报

## 全局约束

- 所有删除先备份并移到 `~/.Trash`，禁止直接 `rm`
- 生产 DB 改动前 `VACUUM INTO` 备份到废纸篓
- 只提交暂存区，不推送；提交前跑全量测试
- 跨语言契约以 gateway `contracts/` 为源，utility 镜像只由导出器生成
- 不新增一次性注释；新增说明只写不变量与原因

## 修复映射

| 风险项 | 根因位置 | 修复任务 |
|---|---|---|
| fact 边悬空 | `entities.py:167-201` 直接写边；`server_memory.py:799-813` 空 memory_id 跳过实体 | T1、T8 |
| importance 堆积 5 | `server_memory.py:448` 未传也写 5；`link.py:91` 默认 5 | T2、T8 |
| title 截断 | `link.py:19-24` 截断无标记 | T3、T8 |
| RENDER_PROVIDER 契约 | `contracts.py:51` 只认 `_ENV_KEY` | T4 |
| 自检漂移 | `collect_metrics.py` 固定探测 knowledge.sqlite；日志根固定 `~/.cache/agent-gateway` | T6、T7 |
| 知识库残留 | WAL/SHM/日志/Qdrant 旧集合未清 | T9 |
| VERSION 未提交 | 工作区 ` M VERSION` | T10 |

## 任务

### T1 fact 边写入保证端点实体

- 文件：
  - Modify `src/agent_gateway/services/memory/entities.py`：新增 `_ensure_entity(connection, name, now)`，`merge_fact` 在写边前对 subject/object 各调用一次
  - Modify `src/agent_gateway/services/mcp/server_memory.py:808-811`：`store_batch` 无条件执行
  - Test `tests/test_entities.py`：新增「fact 端点缺失时自动建实体」「同名实体不重复」
  - Test `tests/test_memory_graph.py`：空 memory_id 的语义写入也落实体
- 接口：`_ensure_entity(connection, name: str, now: str) -> str` 返回 entity_id
- 验收：
  1. `merge_fact` 后两个端点均存在于 `entities`
  2. 重复调用不产生重复实体
  3. 新写入路径下 `memory_edges` 任一端悬空为 0
- 验证：`pytest tests/test_entities.py tests/test_memory_graph.py -q`
- 依赖：无

### T2 importance 来源标记

- 文件：
  - Modify `server_memory.py:_build_metadata`：写 `importance_source`（`scored`/`default`），`importance` 保持 1-10
  - Modify `link.py:68-98`：`node_meta` 增加 `importance_source`
  - Modify `consolidate.py:381-384,457`：摘要 `importance_source` = 任一源为 scored 则 scored，否则 default
  - Test `tests/test_memory_write.py`：未传 importance 时 source=default；显式传时 scored
  - Test `tests/test_memory_graph.py`：`record_hot_memory` 保留 source
- 验收：
  1. 未传 importance 的新节点 metadata 含 `importance_source=default`
  2. 显式传 importance 的节点为 `scored`
  3. 图节点白名单覆盖 source（下次写入不丢）
- 验证：`pytest tests/test_memory_write.py tests/test_memory_graph.py -q`
- 依赖：无

### T3 title 截断标注

- 文件：
  - Modify `link.py:19-24,68-98`：`_title` 同时返回是否截断；`node_meta` 增加 `title_truncated`
  - Test `tests/test_memory_graph.py`：>120 字标题 `title_truncated=true`，≤120 为 false
- 验收：
  1. 长标题节点 metadata 带 `title_truncated=true`
  2. `metadata.fact` 仍保存全文
- 验证：`pytest tests/test_memory_graph.py -q`
- 依赖：无

### T4 RENDER_PROVIDER 契约导出

- 文件：
  - Modify `src/agent_gateway/cli/contracts.py:51`：`endswith(("_ENV_KEY", "_ENV"))`
  - Test `tests/test_contracts.py`：断言 `GATEWAY_RENDER_PROVIDER` 被收集
  - Modify `contracts/env.json`：由导出器重写
- 验收：
  1. `env.json` 含 `GATEWAY_RENDER_PROVIDER`
  2. `test_contracts.py` 全通过
  3. utility 镜像 `Sources/Gateway/env.json` 同哈希
- 验证：`PYTHONPATH=src python -m agent_gateway.cli.minod --export-contracts --contracts-out /tmp/contracts-check && python -c "import json;print('GATEWAY_RENDER_PROVIDER' in json.load(open('/tmp/contracts-check/env.json'))['env'])"`
- 依赖：无

### T5 memory_expand 解析 point id（新增守卫）

- 文件：
  - Modify `server_memory_graph.py:103-117`：先 `_resolve(node_id)` 再取节点 id 调 `neuron_of`
  - Test `tests/test_memory_graph.py` 或 `tests/test_graph_index.py`：point_id 调用可解析
- 验收：把 recall 返回的 point id 传给 expand 返回 `found=true`
- 验证：`pytest tests/test_graph_index.py tests/test_memory_graph.py -q`
- 依赖：无

### T6 自检脚本漂移

- 文件：
  - Modify `~/Documents/selfdata/notes/MCP/Skills/projects_review/scripts/collect_metrics.py`
    - `knowledge.sqlite 可读`：主文件与 WAL/SHM 均不存在时 `not_applicable`
    - gateway 日志根：优先 `GATEWAY_CACHE`，回退 `~/.cache/utility`，旧根仅作残留单列
- 验收：
  1. `--self-check-only` 无 error，knowledge 项为 not_applicable
  2. `logs.gateway.dir` 指向 `~/.cache/utility`
- 验证：`~/.config/utility/mcp-venv/bin/python <script> --self-check-only`
- 依赖：T9（WAL 清理后）

### T7 假设清单更新

- 文件：Modify `references/assumptions.md`：`last_verified=2026-12-14`，知识库下线、日志根 `GATEWAY_CACHE`
- 验收：自检「假设清单时效」不再 warn
- 验证：同上
- 依赖：T6

### T8 记忆图一次性治理脚本

- 文件：
  - Create `scripts/repair_memory_graph.py`：`--dry-run`/`--apply`，动作：清理任一端不存在的边；回填 `importance_source`；回填 `title_truncated`
  - Test `tests/test_repair_memory_graph.py`：临时库构造悬空边/缺 source/长标题
- 验收：
  1. dry-run 输出待清理边数与三类回填数
  2. apply 前 `VACUUM INTO ~/.Trash/memory_graph-<ts>.sqlite`
  3. apply 后 `fact` 悬空为 0（存量），source/title 标记齐全
- 验证：`pytest tests/test_repair_memory_graph.py -q`；`python scripts/repair_memory_graph.py --db ~/.config/utility/memory_graph.sqlite --dry-run`
- 依赖：T1、T2、T3

### T9 知识库残留清理

- 动作（全部移动，不删除）：
  1. `~/.config/utility/knowledge.sqlite-wal`、`-shm` → `~/.Trash/knowledge-residue-20261214/`
  2. `~/.cache/utility/knowledge_refill.log` → 同上
  3. `~/Documents/selfdata/database/qdrant_data/collection/knowledge_base` → 先复制到废纸篓，再移动；MCP 重启后确认集合消失
- 回滚：移回原路径并重启 MCP
- 验收：`ls ~/.config/utility/knowledge.sqlite*` 无输出；Qdrant 集合列表无 `knowledge_base`；MCP health 200
- 依赖：无

### T10 验证与提交

- 验证命令：
  - `cd agent-gateway && ruff check src tests scripts && pytest tests -q`
  - `cd utility && swift build && bash scripts/run-tests.sh`（若可用）
  - 契约导出后 `shasum -a 256` 三方比对
- 提交：
  - gateway：`fix(memory): ensure fact edge endpoints, mark importance/title provenance, export render provider`
  - utility：`chore: commit VERSION 1.2.75`
- 验收：两仓 `git status` 干净（除计划的运行残留）；不推送
- 依赖：T1-T9

## 检查点

- C1（T1-T5）：单测通过、契约导出含新键
- C2（T6-T9）：自检 0 error、DB 治理完成、残留移走
- C3（T10）：全量测试、隔离端到端、code_review、提交

## 隔离端到端验证

- 临时目录：`/tmp/review-risk-e2e-20261214/`，复制 DB 与最小 fixtures
- 用 `GATEWAY_CACHE`/`--db` 指向临时库跑：写入 fact → 断言两端实体存在；写未评分记忆 → source=default；长标题 → title_truncated；point_id expand → found
- 不调用生产 recall，不写生产库；生产库治理只在 T8 的备份之后执行

## 风险与回滚

| 风险 | 回滚 |
|---|---|
| 治理脚本误删有效边 | 仅删「任一端在 nodes∪entities 中都不存在」的边；执行前 VACUUM INTO 备份，可整库恢复 |
| importance source 改变排序 | 本轮不改强度公式，只加标记；消费方行为不变 |
| Qdrant 旧集合移动影响运行进程 | 先复制备份；异常时移回目录并重启 MCP |
| 技能脚本改动失败 | 该目录不在两仓 git 内，改动前复制 `.bak-20261214` |

## 不做

- 不对 7,823 条 5 分节点做 LLM 批量重评（成本高，用户未要求）
- 不修改 recall 延迟（本轮用户未列；单独排期）
- 不升级 10 个无基座项目（用户未列入本轮范围）
