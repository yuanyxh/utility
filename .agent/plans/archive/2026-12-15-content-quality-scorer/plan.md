# 通用内容质量判别器与 RSS 筛选接入 实施计划

**目标：** 在 agent-gateway 建成可配置、可扩展、可观测、可降级的内容质量评分能力，并让 utility 的 RSS 日报用评分直接决定保留/过滤。
**背景：** RSS 目前只靠 `rss_filter` 对标题+摘要做 keep/filter 初筛，没有可复用的通用质量评分；新增能力需满足高可用、高扩展、高可配置、可观测，并作为 agent-gateway 能力层供多渠道复用。
**架构：** gateway 新增 `services/quality/`（规则前置 + LLM 判分引擎注册表 + SQLite 缓存/事件存储），经现有 REST 面暴露 `/api/quality/*`；utility 在 `rss.daily.quality.mode=replace` 时先抓正文，再调 gateway 批量评分，用阈值与失败策略决定保留/过滤，`rss_filter` 保留为 `off` 回滚路径。
**技术栈：** Python ≥3.12 / starlette / sqlite3 / 现有 `llm_client` 与 `prompt_loader`；Swift 6 / Foundation URLSession / ArgumentParser。
**计划状态：** 已批准
**依据：** 用户 2026-12-15 三项选择（LLM 为主+规则前置、评分直接参与/替代判断、复用现有 gateway REST）；`agent-gateway/CLAUDE.md:3,23,38-46`；`agent-gateway/src/agent_gateway/services/mcp/server_rest.py:1-6,82-86`；`agent-gateway/src/agent_gateway/llm/client.py:288-302,448-451`；`agent-gateway/src/agent_gateway/core/prompt_loader.py:8-26,134-190`；`agent-gateway/src/agent_gateway/core/config.py:42-108`；`agent-gateway/src/agent_gateway/core/config_loader.py:33-102`；`agent-gateway/src/agent_gateway/services/mcp/server.py:248-257,1012-1014`；`agent-gateway/src/agent_gateway/cli/contracts.py:22-28,64-73,123-155`；`utility/Sources/RSS/RSSDigestService.swift:48-145,172-207,210-271,362-412,589-634,675-727`；`utility/Sources/Core/ConfigTypes.swift:704-741`；`utility/Sources/Resources/default-config.yaml:365-387`；`utility/Sources/MCP/MCPClient.swift:22-71`；`utility/Sources/Core/GatewayConfigWriter.swift:18-60`。

## 需求映射

| 要求 | 落点 |
|---|---|
| 高可用 | 每项错误隔离、批量总时限、单条超时重试、失败熔断、规则短路、内容哈希缓存、部分结果降级、REST 异常不外抛 |
| 高可扩展 | 引擎协议 + 注册表（`rules`/`llm` 内置，新引擎注册即用）、配置驱动维度与权重、profile 可选引擎链、稳定输出 schema |
| 高可配置 | gateway `agent-gateway.yaml` 的 `quality.*` + `QUALITY_*` env 覆盖（进契约）；utility `rss.daily.quality.*`（模式/阈值/预算/失败策略） |
| 可观测 | `quality.log` 结构化日志、`quality.sqlite` 事件表、`GET /api/quality/stats`、`/health` 状态、响应 `trace_id` |

## 非目标

- 不做影子对照模式：用户 2026-12-15 选择「直接参与/替代判断」，只实现 `off`/`replace`。
- 不新增 MCP 工具入口：用户选择复用 gateway REST；后续可基于同一 service 包装。
- 不新建常驻进程或独立端口：用户选择复用现有 gateway REST 进程。
- 不改日报归档格式、不迁移旧归档；`rss_filter` 的 off 路径与提示词保留。
- 不引入新模型 SDK 或远程评分服务；LLM 只经现有 `llm_client` 与主模型配置。

## 全局约束

- 跨仓分别改动、分别验证；未获明确授权不提交、不推送。
- gateway：Python ≥3.12；代码注释/日志英文；配置唯一来源 `agent-gateway.yaml`，env 只做覆盖且新 env 必须被 `contracts/env.json` 收集；提示词源仓在 `src/agent_gateway/prompts/<lang>/`；不出现宿主名或宿主路径耦合。
- gateway 核心约束 14：质量判定输入必须是原始正文，不能用 `title`/`snippet`/摘要代替；截断必须显式标记 `truncated`。
- utility：i18n 唯一数据源 `Sources/Resources/<lang>.json`，改后运行 `scripts/gen-l10n.py`，禁止手改 `L10nKeys.swift`；`Sources/Gateway/prompts/` 是打包副本，提示词只改 gateway 源仓；删除文件移入废纸篓。
- 测试命令：gateway `PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .`；utility `bash scripts/run-tests.sh` 与 `swift build`。

## 复杂度追踪

无。`rss_meta` 只做条目形态分类与标题翻译，不承担质量判定；质量评分输入为抓取后的正文，不违反 gateway 核心约束 14。

## 假设

- 假设 A：评分复用现有 `llm_client.chat(default_target())`；LLM 未配置时返回 `llm_unavailable`，不新增 provider 体系。
- 假设 B：`/api/quality/*` 与 MCP 同在 `server.py` 进程，沿用现有端口探测与生命周期。
- 假设 C：replace 模式需先抓取全部候选正文；单次日报候选通常 <100，超过 `maxItems` 的条目按 `onError`（默认 keep）并记日志。
- 假设 D：utility 新配置默认 `mode: off`，部署并验证后用户改为 `replace` 启用；`off` 即回滚开关。
- 假设 E：维度权重与阈值均来自配置；代码默认值只是初始值，不把单次实测值写成不可改常量。

## 取舍

| 决策 | 代价 | 什么证据会让我改主意 |
|---|---|---|
| 独立 `services/quality/` + REST 能力面 | 新增一个能力面与 SQLite 存储 | 其他宿主也需评分且契约稳定后再抽出公共协议 |
| replace 模式先抓正文再评分 | 抓取量从「初筛通过项」扩大到「全部候选」，失败条目增多 | 实测抓取失败率 >20% 或单次日报超 2 倍预算 |
| 通用评分器不输出 keep/filter 布尔 | utility 需自己维护阈值与失败策略 | 多个宿主重复实现同一阈值策略时再上移策略层 |
| 新增 `rss_meta` 轻量提示词 | 多一次批量小请求 | 评分提示词被允许携带业务字段（当前禁止） |
| 缓存与事件落 SQLite | 磁盘写入、并发锁开销 | 并发锁冲突导致评分失败或磁盘增长异常 |
| 规则仅做短路与信号，不生成主分数 | 短文本直接 0 分，可能误杀短而精内容 | 样本显示短文本误杀率高时把 `minChars` 调小或加信号衰减 |

## 交付分档

| 阶段 | 范围 | 交付标准 |
|---|---|---|
| MVP | T1-T4、T6-T9 | gateway 评分服务与 REST 可用；utility 可切 `replace` 跑通日报决策；单元测试通过 |
| 完整版 | T1-T10 | 契约导出、双语文档、扩展点测试、全量门禁与隔离端到端验证通过 |
| 增强 | 后续 | 规则引擎增强、按 profile 熔断/限流、评分回归样本库与阈值标定脚本 |

## 存储与迁移

| 场景 | 行为 |
|---|---|
| 首次运行（无数据文件） | `quality.sqlite` 在首次写入缓存/事件时创建目录与表，`PRAGMA user_version=1` |
| 有旧格式数据 | 无历史质量库；若发现 `user_version` 未知，不改表名，只按缺表 `CREATE TABLE IF NOT EXISTS` 补齐 |
| 数据文件解码失败 | 打开/写入失败记 warning；损坏文件改名为 `quality.sqlite.corrupt-<timestamp>` 后重建，本次评分退化为无缓存/无统计 |
| 旧版本程序写回 | 旧 gateway 不打开 `quality.sqlite`；旧 utility 解码 `rss.daily.quality` 时忽略未知块，继续走 `rss_filter`，归档格式不变 |
| 旧版本读到新数据 | 降级 gateway 忽略质量库；降级 utility 不读质量块并用旧流程重写当天归档。恢复：`mv ~/.cache/agent-gateway/quality.sqlite ~/.Trash/quality.sqlite.$(date +%s)`；配置改 `rss.daily.quality.mode: off` |

## 性能与资源预算

| 项 | 上限 | 超限行为 | 验收基线 |
|---|---|---|---|
| 单条输入正文 | 默认 12000 字符，可配 500-60000 | 超过 `max_chars` 截断并标 `truncated=true` | 12000 字符文章返回 `truncated=false` |
| 批量请求 | 50 条、总字符 600000 | 返回 `too_many_items` / `too_many_chars`，不发 LLM | 51 条拒绝且 LLM 调用数=0 |
| 单次 LLM 调用 | 超时 60 s（5-180），最多 2 次尝试，退避 0.5 s | 该条返回 `llm_timeout`/`llm_unavailable`，批次继续 | mock 慢调用 60 s 内返回 |
| 批量总时限 | 默认 180 s（10-900） | 未开始条目 `deadline_exceeded`，已开始按剩余时间调用 | 超时批次在时限内返回 |
| LLM 并发 | 默认 4（1-16） | 信号量排队 | 观测活动调用 ≤ 并发配置 |
| 熔断 | 连续 5 次失败开 30 s | 期间返回 `circuit_open`，冷却后半开 | 5 次失败后第 6 次不调 LLM |
| 规则短路 | 正文去空白 <200 字符 | `too_short` 直接 0 分且不调 LLM | mock LLM 调用数=0 |
| 内容缓存 | TTL 30 天，最多 20000 行 | 超上限删最旧 10%；写失败只告警 | 同文二次调用 `cached=true` 且 LLM 调用数=0 |
| 统计事件 | 保留 30 天或 100000 行 | 超限删最旧 | `stats?days=7` 返回计数/分位/分布 |
| RSS 评分预算 | 单次日报最多 100 条、总预算 180 s、批大小 20 | 超出条目或剩余时间耗尽按 `onError`（默认 keep） | 120 条候选仅 100 条进入评分且日报完成 |

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `agent-gateway/src/agent_gateway/services/quality/__init__.py` | 新建 | 导出 service 入口 |
| `agent-gateway/src/agent_gateway/services/quality/types.py` | 新建 | 数据类型、错误码、引擎协议 |
| `agent-gateway/src/agent_gateway/services/quality/config.py` | 新建 | `quality.*` 配置加载、校验与钳制 |
| `agent-gateway/src/agent_gateway/services/quality/engines.py` | 新建 | 规则引擎、LLM 引擎、注册表、按名解析 |
| `agent-gateway/src/agent_gateway/services/quality/store.py` | 新建 | `quality.sqlite` 缓存与事件统计，失败降级 |
| `agent-gateway/src/agent_gateway/services/quality/service.py` | 新建 | 单条/批量编排、缓存、熔断、时限、观测 |
| `agent-gateway/src/agent_gateway/prompts/{zh-Hans,en}/quality_score.md` | 新建 | 通用质量评分提示词 |
| `agent-gateway/src/agent_gateway/core/config.py` | 修改 | `_YAML_FALLBACKS` 登记 `QUALITY_*` |
| `agent-gateway/src/agent_gateway/services/mcp/server_rest.py` | 修改 | `/api/quality/score`、`/api/quality/score_batch`、`/api/quality/stats` |
| `agent-gateway/src/agent_gateway/services/mcp/server.py` | 修改 | `/health` 附带 quality 状态 |
| `agent-gateway/contracts/env.json` | 修改 | 导出新增 env 键 |
| `agent-gateway/README.md`、`README.zh.md`、`CLAUDE.md` | 修改 | 配置、接口、扩展方式文档 |
| `utility/Sources/MCP/MCPClient.swift` | 修改 | `scoreQualityBatch` 与响应模型 |
| `utility/Sources/Core/ConfigTypes.swift` | 修改 | `RSSDailyConfig.quality` 解码默认值 |
| `utility/Sources/Resources/default-config.yaml` | 修改 | `rss.daily.quality` 默认块 |
| `utility/Sources/Resources/prompts/rss_meta.{zh-Hans,en}.md` | 新建 | 条目 kind 分类与标题翻译 |
| `utility/Sources/Resources/{zh-Hans,en}.json` | 修改 | `rss.filter_score_failed` 文案 |
| `utility/Sources/RSS/RSSQualitySelection.swift` | 新建 | 评分到 keep/filter 的纯决策函数 |
| `utility/Sources/RSS/RSSDigestService.swift` | 修改 | replace 流水线与旧路径分流 |
| `utility/.claude/docs/architecture/rss.md` | 修改 | 记录质量评分接入约定 |

## 依赖图

```mermaid
flowchart TD
    T1[T1 配置与类型] --> T2[T2 规则/LLM 引擎与提示词]
    T2 --> T3[T3 服务编排/缓存/观测]
    T3 --> T4[T4 REST 与 /health]
    T4 --> T5[T5 契约与文档]
    T4 --> T6[T6 utility 客户端与质量配置]
    T6 --> T9[T9 RSS replace 流水线]
    T7[T7 rss_meta 与 l10n] --> T9
    T8[T8 RSS 决策纯函数] --> T9
    T9 --> T10[T10 文档与端到端验证]
    T5 --> T10
```

## 任务索引

| 任务 | 内容 | 依赖 | 规模 |
|---|---|---|---|
| T1 | 质量配置、类型、错误码、env 契约登记 | 无 | S |
| T2 | 规则/LLM 引擎、注册表、双语提示词 | T1 | M |
| T3 | 服务编排、批量时限、缓存、事件存储、熔断 | T2 | M |
| T4 | REST 三端点、参数校验、`/health` | T3 | S |
| T5 | 契约导出、gateway 文档、扩展点回归 | T4 | S |
| T6 | utility 客户端、RSS 配置模型与默认值 | T4 | S |
| T7 | `rss_meta` 双语提示词与新增 l10n 键 | 无 | S |
| T8 | `RSSQualitySelection` 决策纯函数 | T6 | S |
| T9 | RSS replace 流水线接入（抓正文→评分→决策） | T6,T7,T8 | M |
| T10 | 文档同步、提示词副本核对、双仓完整验证 | T5,T9 | S |

任务详细文件、接口、验收与步骤见同目录 `tasks.md`。

## 检查点

- **检查点 A（T1-T3 后）**：gateway 配置/引擎/服务单测通过；`ruff format --check src tests scripts`、`ruff check src tests scripts` 通过。
- **检查点 B（T4-T5 后）**：REST 三端点测试通过；`contracts/env.json` 含全部 `QUALITY_*` 且二次导出无差异；全量 gateway 测试通过。
- **检查点 C（T6-T9 后）**：`swift build`、`bash scripts/run-tests.sh` 通过；off 路径回归不变；replace 决策边界测试通过。
- **检查点 D（T10 后）**：双仓全量门禁通过；隔离配置 dry-run 与端到端结果已记录，L3 未验证项明确列出。

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应测试任务 |
|---|---|---|
| 空/纯空白 text | `ok:false, error_code:"empty_text"`，不调 LLM | T2/T4 |
| 正文 < `minChars` | 规则短路，`ok:true, score:0, engine:"rule"` | T2 |
| 超长正文 | 截断并 `truncated:true` | T1/T3 |
| 未知 profile | `ok:false, error_code:"unknown_profile"` | T3/T4 |
| 批量为空 / >50 条 / 总字符超限 | `empty_items` / `too_many_items` / `too_many_chars` | T4 |
| LLM 未配置 / 超时 / 返回非 JSON / 截断 | 重试后返回对应错误码；批次其余条目继续 | T2/T3 |
| 批次部分失败 | 逐条错误；RSS 按 `onError`（默认 keep） | T3/T9 |
| 批量超时 | 剩余条目 `deadline_exceeded` | T3 |
| 缓存/事件库锁或损坏 | 记 warning，禁用缓存/统计，评分继续 | T3 |
| gateway 不可达或非 200 | utility 该批结果缺失；全部缺失且非 dry-run 中止日报 | T6/T9 |
| 旧配置无 `quality` 块 | utility 默认 `mode: off`，行为不变 | T6 |
| 汇总/周刊条目 | 条目本身不评分；沿用 `rss_digest` 拆出外链后逐条抓正文评分，抓取失败/无外链沿用现有已过滤原因 | T9 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| 评分标准与现有筛选偏差 | 误杀或错留 | 默认 `mode: off`；开启前跑 dry-run/样本核对；保留 reasons/signals | 配置改 `rss.daily.quality.mode: off`；当天归档用开启前备份 `cp <archive> <archive>.bak-<ts>`，回滚 `mv <archive>.bak-<ts> <archive>` |
| 抓正文量放大导致耗时/失败 | 日报变慢、失败条目增多 | `maxItems=100`、总预算 180 s、沿用抓取并发 4、`onError: keep` | 设 `mode: off` 回到 `rss_filter` 路径，无需清理数据 |
| 规则短路误杀短内容 | 短而精条目 0 分 | `minChars` 可配；信号入日志/响应 | 设 `quality.rules.minChars: 0` 关闭短路并重启 MCP |
| SQLite 锁冲突或损坏 | 缓存/统计失效 | WAL + busy_timeout 1000 ms；失败仅告警 | `mv ~/.cache/agent-gateway/quality.sqlite ~/.Trash/quality.sqlite.$(date +%s)` |
| 批处理拖慢主进程 | MCP/代理响应受影响 | 并发上限、每请求时限、拒绝超大批、熔断、异常捕获 | `quality.enabled: false` 禁用 quality 路由计算并重启 MCP |
| 契约或提示词副本漂移 | 宿主缺 env 或评分提示词缺失 | 导出 env.json 并核对；双语言提示词测试；打包前比对副本 | 重新运行 `.venv/bin/agent-gateway --export-contracts` 并同步 `Sources/Gateway/prompts/` |
| 用户覆盖提示词损坏 | 评分失败 | prompt_loader 自动回退内置提示词并告警 | `mv ~/.config/agent-gateway/prompts/quality_score.md ~/.Trash/` |

## 设计自检

- 模块边界：quality 只依赖 gateway 通用层（llm_client / prompt_loader / paths / config），不引用 utility 或业务字段；utility 只经 REST 与本地配置交互。
- 最弱一项：replace 模式把正文抓取面从「初筛通过项」扩大到「全部候选」，耗时与失败条目会上升。若实测抓取失败率 >20%、单次日报耗时超过预算 2 倍，或误杀样本高于 5%，则将替换为「标题摘要初筛 + 正文评分二级」或只评分排序不更改 keep/filter。
- 测试覆盖：规则/LLM 归一/缓存/时限/熔断/降级/REST/配置解码/决策边界均有单元测试；真实 LLM 与 App 定时任务仅能在部署后做 L3。
- 规模与回滚：单批上限与总时限限制规模；`mode: off` 与 `quality.enabled: false` 提供秒级回滚，质量库可移入废纸篓重建。

## 开放问题

- 无。三项关键选择已于 2026-12-15 由用户确定；默认值与预算均列为可配置项。

## 批准记录

- 状态：已批准
- 批准人：用户
- 批准时间：2026-12-15（指令「开始吧，改完后 review，接入 rss 后找一些 rss 订阅，隔离模拟测试」）
