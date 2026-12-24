# P0 旧 `.utility` 目录与过期兼容扫描清单

扫描日期：2026-12-21（UTC+8）。线索来自 `project_lookup` 符号索引与定点读源；实际移除统一归 P4/P9，本清单只记录名称、位置、现状与处置归属。

## 一、旧 `.utility` 目录残留

| # | 仓库 | 位置 | 现状 | 处置 |
|---|---|---|---|---|
| 1 | utility | `Sources/CLI/FileWatcher.swift:133` | `stateDirs = [".agent-gateway", ".utility"]` 仍跳过旧目录 | P4 与 graph stateDir 契约对齐后移除 `.utility` |
| 2 | utility | `Sources/Scanner/ScannerConfig.swift:43` | 默认 excludes 含 `".utility/**"` | P4 移除旧目录项 |
| 3 | agent-gateway | `src/agent_gateway/services/graph/analysis.py:26` | `SKIP_DIRS` 含 `".utility"`（宿主名历史残留） | P4 移除；`test_no_host_coupling` 白名单随同收敛 |

## 二、过期/历史兼容候选

| # | 仓库 | 位置/符号 | 判定 | 处置 |
|---|---|---|---|---|
| 1 | utility | `Sources/Core/GatewayConfigWriter.swift:41,72-77` `legacySearch()` | 非死代码但过时：仍直接读旧 `config.yaml` 的 `search` 段 | P2 改由 `ConfigTypes.SearchConfig` 模型序列化后移除 |
| 2 | utility | `Sources/Core/ConfigTypes.swift:166` `runtime.selfManaged` | 非死代码：与 Python 自读 config.yaml 形成双轨 | P2 按 config schema 收敛为单一配置路径，不按死代码直删 |
| 3 | utility | `Sources/Core/LegacyPromptMigration.swift:13-178` | 启动迁移：`translation.prompt`/`prompts.templates` 迁出并移除 | 受控迁移保留，待旧键淘汰窗口关闭后于 P9 评估 |
| 4 | utility | `Sources/Workspace/WorkspaceStore.swift:136-153` `backUpLegacyVersionIfNeeded` | 旧版本布局备份，支撑降级读取 | 受控兼容保留，P9 评估是否仍需要 |
| 5 | utility | `Sources/RSS/RSSDigestRender.swift:274-276` `legacyRowRegex` | 解析旧版摘要列表行格式 | 受控读取兼容，P6 摘要契约落地时核对格式后于 P9 评估 |
| 6 | agent-gateway | `services/memory/anchors.py:25-32` `LEGACY_SELF_ENTITY_NAME`/`ALIAS_SOURCE_LEGACY` | 旧 v7 自我锚点迁移与别名来源标记 | 迁移期兼容保留，P5 记忆契约列明后于 P9 评估 |
| 7 | agent-gateway | `services/memory/facts.py:96-99` `LEGACY_*_SLOTS` | 旧槽位单值/多值默认表 | P5 契约化为 functional 规则后于 P9 评估 |
| 8 | agent-gateway | `services/proxy/proxy_protocol.py:46-51` `LEGACY_*_RULE_*_MARK` | 剥离历史响应中旧规则标记 | 防泄漏读取兼容，P6 核对后保留 |
| 9 | agent-gateway | `services/proxy/proxy_provider.py:35-36` `_LEGACY_FORMAT_KEY`/`_LEGACY_API_KEY` | 读旧 camelCase provider 键 | P6 provider 契约定稿后于 P9 评估收敛 |
| 10 | agent-gateway | `services/memory/self_migration.py:10-20` `_V7_LEGACY_SELF_*` | v7→v8 迁移函数 | 迁移期保留，P5 契约登记 |
| 11 | agent-gateway | `core/models.py:64` `LEGACY_TAG` | 旧嵌入模型 tag 解析 | 保留以识别无 tag 旧库，P5 契约登记 |

## 三、后续补全方式

- P4 执行 `.utility` 三处移除并更新耦合测试白名单。
- P5/P6 在各域契约中登记上述历史兼容语义；P9 做全量复扫，未消费项与过期兼容项移入废纸篓并留回滚说明。
