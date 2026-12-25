# 阶段 3 影响点报告

## MCP 查询说明

首次对 gateway 新符号调用 `project_impact` 返回 `no_match`，`project_lookup` 显示索引 `builtAt=2026-12-25T13:36:05Z` 且不包含新建文件；按 MCP 规则未将其解释为符号不存在，运行 `agent-gateway graph index --root <gateway-root> --json` 重建索引（506 files / 9779 symbols / 21873 edges）后重查。

## 符号影响面

| 符号 | 方向 | 调用方/被调方（摘要） | 证据 |
| --- | --- | --- | --- |
| `resolve_llm_target` | both | 调用链分布于 `llm/client.py`、`services/rest/routes.py`、proxy 各模块及测试；callee 含 `_legacy_target`、`_log_profile_resolved`、`config.llm_profiles` 等 | `gi_20261225_0dc46c55`（total 195，截断） |
| `resolve_project_path` | both | 调用方：`services/graph/refresh.py:schedule_project_graph_refresh`、`_run_refresh`、`services/graph/tools.py:_resolve_registered_project`、`services/memory/service.py`、`services/proxy/proxy_state.py:_request_profile`；测试覆盖 | `gi_20261225_6f174454`（total 87，截断） |
| `register_project` | both | 调用方：`tests/test_project_registry.py`、`tests/bruteforce/test_stage3_project_llm.py`、`tests/test_project_refresh_handlers.py:_register`；内部调用 `_registry_lock`、`_read_entries_unlocked`、`_write_entries_unlocked` | `gi_20261225_bd22a5a5`（total 77，截断） |
| `schedule_project_graph_refresh` | callers | 调用方入口：`services/memory/service.py:1352`、`services/memory/worker.py`、`services/memory/worker_rpc.py` 及图相关测试 | `gi_20261225_79723303`（total 21） |
| `ScannerConfig`（utility） | both | 调用方：`WorkspaceSidebarView.configure`、`AgentRunner.run`、`FileWatcher`、`ScannerConfigTests`；callee 含新增 `ProjectInfo`/`OwnershipInfo`/`MemoryInfo`/`LLMInfo` | `gi_20261225_64c5c23d`（total 18） |

## 结论

T17-T20 改动符号的调用方均在已审查与测试覆盖范围内；graph 索引对新建文件存在构建时滞，已重建后复查，无遗漏的运行时调用点。
