# 迁移路径彻底清理（2027-01-02）

## 事实基线
- 生产 Utility.app 1.3.123、`memory_graph.sqlite` `user_version=14`（= `MEMORY_SCHEMA_VERSION=14`），旧 `scope` 列已删，wiki 806 页 / claims 7438 行，Extracts 已迁完。
- 生产配置仍含 `Extracts` 排除项与 `backupRetentionDays=5`；`memory_nodes` 3853 行带 `legacy_id`/`legacy_ids`；废纸篓约 1.9G 备份类数据用户决定保持现状不永久删。
- 用户决策：彻底清理含 `legacy_ids`，历史 trace 旧 id 不再可反查；一律使用新路径。

## 范围
1. `agent-gateway`：
   - 移除 v12–v14 schema 升级分支与一次性迁移模块（`self_migration.py`、`self_migration_v13.py`、`cold_scope_migration.py`、`migrate_extracts.py`）；把运行时仍依赖的 `reconcile_self_scope` 内联到常规实体/锚点路径或等价逻辑，保持当前行为。
   - 移除 `legacy_id`/`legacy_ids` 别名解析与存量元数据字段；`find_node_by_point_id`/`find_nodes_by_point_ids` 仅按 `point_id`/`node_id`。
   - 移除 `LEGACY_LOGGING_EVENTS`/`legacy_logging_fields` 与 `legacy_scope_backfill` 事件、`LEGACY_*_RULE_MARK`、`legacy_unscoped_visible` 等旧兼容分支；`contracts/{data,observability}.json` 同步。
   - 移除 `scripts/` 下 15 个一次性 `migrate_*/backfill_*/repair_*` 与对应迁移测试。
   - 移除 `backup_before_upgrade` 与升级前备份路径；保留 `backup.py` 的运行期备份保留能力（`mcp.backupRetentionDays` 属正常功能配置，不删）。
2. `utility`：
   - 移除 `ConfigManager.migratingLegacyAdapters`、`removedLegacyPaths`、`strippingLegacyProxyURL`、`GatewayErrorEnvelope` legacy 分支、`GatewayMemoryContract.legacyEmbedderTag`、`ConfigCommand --migrate`；同步 settings/l10n/i18n/双语文档。
   - `Sources/Core/Database.swift` 的 GRDB v1–v7 是宿主活动 schema 定义，保留；仅清理明确一次性的兼容解析分支。
   - 同步 `Sources/Gateway/*.json`、生成 Swift 文件与契约计数。
3. 生产数据（代码清理前/同步执行）：
   - 清除 `memory_nodes.metadata` 中 `legacy_id`/`legacy_ids`；`noteExcludeDirs`/`notes.excludeDirs` 移除 `Extracts`；清理 `qdrant_data` 中 190 个 `.lock.stale-*` 移入废纸篓。
   - 废纸篓备份保持现状，不永久删除。

## 验证
- gateway：全量 unittest、ruff format/check、mypy、contracts/config schema/docs/overfitting。
- utility：`swift build`、`bash scripts/run-tests.sh`、`bash scripts/e2e-settings.sh`、check-docs/check-overfitting/check-doc-contracts/gen-contracts/check-contracts/gen-l10n/check-l10n-contract。
- 生产：9001/8613 `/health`、真实 `recall`/`memory_get`、无 ERROR/Traceback；部署由用户操作并授权后核验。
