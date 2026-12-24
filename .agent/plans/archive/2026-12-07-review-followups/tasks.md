# 2026-12-07 审查遗留整改 任务清单

- [ ] T1 翻译面板目标应用冻结（依赖：无，规模：S）
- [ ] T2 重试判定顺序与可保留判据（依赖：T1，规模：S）
- [ ] T3 Translator 重试路径统一并注入（依赖：T2，规模：M）
- [ ] T4 RSS 抓取结果结构化（依赖：无，规模：M）
- [ ] T5 RSS 失败与无内容分离（依赖：T4，规模：M）
- [ ] T6 402 余额告警（依赖：无，规模：S）
- [ ] T7 promoted 口径字段（依赖：T6，规模：S）
- [ ] T8 主题生成预算按实扣减（依赖：T7，规模：S）
- [ ] T9 跳过目录诊断（依赖：T8，规模：S）
- [ ] T10 supersede 冲突记忆（依赖：无，规模：XS）
- [ ] T11 seed 安全规则（依赖：无，规模：S）
- [ ] T12 检查器覆盖 `.claude/rules`（依赖：T11，规模：S）

## 检查点 A（T1-T3）

- [ ] `swift build` 通过
- [ ] `scripts/run-tests.sh` 全过
- [ ] 翻译面板三条路径有测试

## 检查点 B（T4-T5）

- [ ] `swift build` 通过
- [ ] 全量测试通过
- [ ] 全失败场景断言退出非 0

## 检查点 C（T6-T9）

- [ ] gateway unittest 通过
- [ ] `ruff check` 与 `ruff format --check` 通过
- [ ] 402 告警去重有测试

## 检查点 D（T10-T12）

- [ ] 旧记忆状态为 superseded
- [ ] seed 规则含 SEC-05 / SEC-06
- [ ] 检查器输出含 `.claude/rules` 超限项

## 任务明细

### T1 翻译面板目标应用冻结

文件：`Sources/Translation/TranslationPanelController.swift:354-379`、`:411-423`、`:445-479`；测试 `Tests/UtilityTests/TranslationPanelTargetTests.swift`。

接口：新增 `private func captureTriggerAppIfNeeded()`，仅当 `!isPanelVisible` 时写 `previousFrontmostApp`。`show(with:)` 与 `showEmpty()` 改调它；`showPanel` 删除 `:447` 与 `:466-467` 的无条件捕获，复用 `previousFrontmostApp` 取选中文本。

验收：
- [ ] 面板可见时再次触发，`previousFrontmostApp` 不被覆盖
- [ ] 首次触发仍捕获外部应用
- [ ] utility 自身触发时 `restoreTargetApplication` 仍返回 nil

验证：`swift build`；`bash scripts/run-tests.sh`。

### T2 重试判定顺序与可保留判据

文件：`Sources/Translation/TranslationRetryPolicy.swift:6-11`、`:26-42`；测试 `Tests/UtilityTests/TranslationRetryPolicyTests.swift`。

接口：`shouldRetry` 空输出分支改为 `return !isPreservable(input)`；`isPreservable` 的代码判据改为「含 `://`、`www.`、围栏、或字母数字与符号混合的 token 结构」，缩略语改为「单 token 全大写 ASCII 且长度 ≤ 6」。

验收：
- [ ] `shouldRetry(input: "https://x.dev", output: "")` 为 false
- [ ] `shouldRetry(input: "Hello (world)", output: "Hello (world)")` 为 true
- [ ] `shouldRetry(input: "README", output: "README")` 为 false

验证：`bash scripts/run-tests.sh --filter TranslationRetryPolicyTests`。

### T3 Translator 重试路径统一并注入

文件：`Sources/Translation/Translator.swift:53-139`；测试 `Tests/UtilityTests/TranslatorRetryTests.swift`。

接口：新增 `typealias ChatCall = (OpenAIChatRequest, @escaping (Result<OpenAIChatResponse, Error>) -> Void) -> Void`；`internal static func runRetryPolicy(text:source:target:firstLang:secondLang:chat:completion:)` 承载现有逻辑，`translate` 回调与 async 两条路径都转调它。

验收：
- [ ] 空输出触发一次固定方向重试
- [ ] 重试失败回退首次输出
- [ ] 非 auto 目标不重试

验证：`swift build`；`bash scripts/run-tests.sh`。

### T4 RSS 抓取结果结构化

文件：`Sources/RSS/RSSManager.swift:47-71`；调用点 `Sources/RSS/RSSCommand.swift:62-67`、`Sources/RSS/RSSDigestService.swift:32-35`、`Sources/Core/MenuBarManager.swift:477`。

接口：新增 `struct RSSFetchReport { let inserted: [RSSItem]; let succeeded: Int; let failedFeeds: [String]; var total: Int }`；`fetchAll() async throws -> RSSFetchReport`，单 feed 失败重试 1 次、间隔 1 s。

验收：
- [ ] 失败 feed 进入 `failedFeeds`，不影响其他 feed
- [ ] 成功 feed 数 + 失败数 = 总数
- [ ] `--fetch` 输出仍只报新增条数

验证：`swift build`；`bash scripts/run-tests.sh`。

### T5 RSS 失败与无内容分离

文件：`Sources/RSS/RSSDigestService.swift:25-93`；测试 `Tests/UtilityTests/RSSDigestOutcomeTests.swift`。

接口：`run` 在全失败（`succeeded == 0 && total > 0`）时抛 `RSSDigestError.fetchFailed(failed:total:)`；部分失败在 `summary` 与日报首行标注 `failed/total` 并记 WARNING。

验收：
- [ ] 43/43 失败：抛错、命令退出 1、不写日报
- [ ] 1/43 失败：退出 0、日报含失败计数
- [ ] 0/43 失败：行为不变

验证：`swift build`；`bash scripts/run-tests.sh`。

### T6 402 余额告警

文件：`agent-gateway/src/agent_gateway/services/proxy/proxy_rewrite.py:489-500`；测试 `agent-gateway/tests/test_token_proxy.py`。

接口：新增 `_note_balance_exhausted(state, status, body)`，在写 `UpstreamHTTP{status}` 处调用；`status == 402` 时按 provider 60 s 去重记 ERROR `upstream_balance_exhausted`，字段 `provider`、`request_id`、`upstream`。

验收：
- [ ] 连续两条 402 只产生 1 条 ERROR
- [ ] 非 402 错误不触发
- [ ] 原 `UpstreamHTTP402` 记录不变

验证：`python -m unittest tests.test_token_proxy`。

### T7 promoted 口径字段

文件：`agent-gateway/src/agent_gateway/services/retrieval/pipeline.py:555-600`；测试 `tests/test_retrieval_pipeline.py`。

接口：trace 与 payload 增加 `promoted_rows`（`len(promoted_ids)`）与 `promoted_lead`（首条是否 promoted），不改 `promoted_count` 语义。

验收：
- [ ] 空槽补位时三个字段同时出现
- [ ] 无 promoted 时 `promoted_rows=0`、`promoted_lead=false`
- [ ] 排序结果与改动前逐条一致

验证：`python -m unittest tests.test_retrieval_pipeline`。

### T8 主题生成预算按实扣减

文件：`agent-gateway/src/agent_gateway/services/knowledge/knowledge_engine.py:176-213`、`knowledge_refill.py:33-47`；测试 `tests/test_knowledge_refill.py`。

接口：`propose_topics` 返回 `(topics, calls)`；`_refill_topics` 按 `calls` 扣预算。

验收：
- [ ] 首轮解析失败、次轮成功时扣 2
- [ ] 单次成功扣 1
- [ ] 预算不足时不发起调用

验证：`python -m unittest tests.test_knowledge_refill tests.test_knowledge_engine`。

### T9 跳过目录诊断

文件：`agent-gateway/src/agent_gateway/services/graph/analysis.py:47-63`；测试 `tests/test_graph_analysis.py`。

接口：`skip_dir` 保持布尔语义；`walk_files` 对命中 `out`/`target`/`vendor` 的目录记录一次 `skipped_dir` 诊断（含目录名与相对路径），不改跳过集合。

验收：
- [ ] 三种目录各产生一条诊断
- [ ] 隐藏目录不重复记录
- [ ] 索引文件与符号数不变

验证：`python -m unittest tests.test_graph_analysis`。

### T10 supersede 冲突记忆

动作：`remember` 写入新事实（`analysis.py:16-44` 六项跳过目录与 1 MiB 上限均已具备），`supersedes=["<1d9f35be 全 id>"]`。

验收：
- [ ] 新记忆 `status=active`
- [ ] 旧记忆 `status=superseded` 且行保留
- [ ] `memory_graph` 的 supersedes 边可达

### T11 seed 安全规则

文件：`agent-vibe/seeds/zh/rules/core/safety.md`。

接口：新增 `SEC-05`（外部工具调用显式允许操作列表，禁止默认全权限）与 `SEC-06`（构建后扫描产物与配置的敏感信息并还原）。

验收：
- [ ] 两条规则含 ID、约束与验证方式
- [ ] 不改既有 SEC-01..04
- [ ] 文件仍在 120 行预算内

验证：`agent-vibe/scripts/verify-instantiation.sh`。

### T12 检查器覆盖 `.claude/rules`

文件：`notes/MCP/Skills/projects_review/scripts/check_agent_vibe.py:197-203`。

接口：行数检查同时遍历 `.agent/rules` 与 `.claude/rules`，阈值 120，超限写入 `warnings` 并标注文件与行数。

验收：
- [ ] `demo-project-framework` 三份、`sample-wms-app` 一份超限被列出
- [ ] 现有 aligned 项目结论不受影响
- [ ] `--self-check-only` 不新增失败项

验证：`python check_agent_vibe.py --root <projects>` 输出对比。
