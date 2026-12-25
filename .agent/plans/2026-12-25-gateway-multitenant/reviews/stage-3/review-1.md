# 阶段 3 审查 1（正确性与并发）

声明：本环境未启用独立多 agent 审查，本轮为当前会话单遍自查，存在确认偏差；已按 diff 维度逐项核对。

## 范围

- `core/project_registry.py`、`core/project_config.py`、`services/graph/{tools,refresh}.py`、`services/memory/service.py`
- `llm/client.py`、`services/rest/routes.py`、`services/proxy/{proxy_config,proxy_provider,proxy_state}.py`
- utility `ScannerConfig.swift`、`WorkspaceSidebarView.swift`、`ConfigTypes.swift`

## 发现与处理

1. `project_registry.register_project` 原先先经 `list_projects` 共享锁读取、再由 `write_projects` 独占锁写回，并发注册存在丢失更新窗口。已改为同一独占锁内读取、去重、追加并原子写入；`tests/bruteforce/test_stage3_project_llm.py::test_registry_fuzz_and_concurrent_registration` 8 线程并发注册 48 条全部保留。
2. `llm/client.py` 的 `chat`/`chat_result`/`achat` 直接调用 `resolve_llm_target` 导致测试/调用方替换 `default_target` 不生效，并使未指定 profile/project 的默认路径绕过默认解析钩子。已新增 `_resolve_call_target`：显式 profile/project 走 `resolve_llm_target`，否则走 `default_target()`；`test_server_rest` 与 `test_llm_routing` 通过。
3. 早期设计曾把 `resolve_project_path` 仅按规范路径匹配，符号链接逃逸被误报为 `path_not_registered`；已改为真实路径优先匹配、祖先 realpath 检测，符号链接返回 `path_escape`，测试通过。

## 结论

上述 3 项均已修复并通过定向测试；未发现剩余阻断项。
