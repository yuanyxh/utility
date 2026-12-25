# 阶段 1 双用户双租户实跑（2026-12-25 UTC+8）

真实启动三租户角色进程后，多用户与多租户的写入、召回、画像与 cold 层读写均按 scope 隔离。

## 环境与方法

- 脚本：`/tmp/stage1_run.py`（合成租户 `acme`、`beta`，用户 `alice`、`bob`、`carol`，临时根目录与临时端口）。
- 进程：真实 `gateway-edge`、`memory-worker`、`scheduler-worker`，JWT 认证（临时测试密钥与本地 JWKS）。
- 资源：临时租户根目录、临时端口、临时 Qdrant 路径；执行结束后清理 socket 与锁文件。
- 实跑日志：`/tmp/stage1_run_out_final.json`，退出码 `0`。

## 结果摘要

| 场景 | 观察值 |
| --- | --- |
| 健康检查 | `acme_alice`、`acme_bob`、`beta` 均 `ready=true`，`auth_mode=jwt` |
| remember | alice/bob/carol 均 `success=true`，三个 `memory_id` 互不相同（`distinct=true`） |
| recall | `alice_isolated=true`、`bob_isolated=true`、`carol_isolated=true` |
| 跨用户按 id 读取 | alice 的 `node_id` 被 bob 读取返回 `found=false`、`error=not_found` |
| 锚点 | alice、bob 各 1 个 self 锚点，`disjoint=true`；`anchor_get` 各自成功 |
| cold 写入 | alice、bob 均返回 HTTP 200，`success=true`、`layer=cold` |
| cold 召回 | `isolated=true`，alice 与 bob 返回不同 `memory_id` / point id |
| 跨用户 cold forget | bob 的 point 被 alice 删除返回 `not_found`，无副作用 |
| 日志脱敏 | `has_token=false`、`has_secret_content=false`、`has_cross_scope_event=true` |
| 清理 | `sockets_cleaned=true`、`locks_cleaned=true` |

## 关键原始片段

```json
{
  "remember_ids": {"alice": true, "bob": true, "carol": true, "distinct": true},
  "recall": {
    "alice_isolated": true,
    "bob_isolated": true,
    "carol_isolated": true
  },
  "memory_get_cross": {"found": false, "error": "not_found"},
  "anchor_list": {"alice_count": 1, "bob_count": 1, "disjoint": true},
  "cold_recall": {"isolated": true},
  "cold_forget_cross": {"cold": {"success": false, "error": "not_found"}},
  "logs": {
    "has_token": false,
    "has_secret_content": false,
    "has_cross_scope_event": true
  },
  "cleanup": {"sockets_cleaned": true, "locks_cleaned": true}
}
```

## 验证边界

- 该实跑覆盖 gateway 角色进程与 HTTP/MCP 入口的真实读写；未覆盖 utility macOS 桌面端完整 UI 链路（L3 待验）。
- 临时 Qdrant 使用本地路径；共享 Qdrant 服务模式的跨实例隔离在阶段 4 压测中继续验证。

## 结论

阶段 1 双用户双租户真实服务实跑通过（L2），退出码 `0`。
