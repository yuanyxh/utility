# 阶段 2 个人 local 回归与租户实测（2026-12-25 UTC+8）

个人 `local` 单用户使用链路保持可用，命名租户多用户 proxy、分层记忆与神经网链路实测通过。

## 个人 local 回归

场景来自 `/tmp/stage2_run.py` 的 `local` 分组：真实启动 `minod --serve --service all`，临时 HOME 与本地模式，退出码 `0`。

| 检查项 | 结果 |
| --- | --- |
| `gateway-edge /health` | HTTP 200 |
| token-proxy `/health` | HTTP 200 |
| proxy chat 请求 | HTTP 200 |
| usage 归属 | `tenant_id=local`、`user_id=local-user`、scope/agent 为空 |
| usage 汇总 | `input_tokens=13`、`output_tokens=1`、`total_requests=1` |
| 日志脱敏 | 无 JWT、无 `SECRET_MARKER`、含 `scope_resolved` |
| 清理 | 进程停止、临时目录移入废纸篓 |

## 命名租户实测

完整结果见 [run.md](run.md)：

- `acme` 的 alice 与 bob 经同一 JWT proxy 请求均返回 200；usage 行分别归属 `personal:acme:alice/agent-a` 与 `personal:acme:bob/agent-b`，汇总互不可见（11 与 12 input tokens）。
- 分层记忆：alice/bob 各自运行 `migrate_network` 生成独立网络（`net:personal:acme:alice`、`net:personal:acme:bob`），`run_daily` 与 `attractor.activate` 各自只作用于自身 scope。
- admin JWT 调用 `POST /api/consolidation/run` 返回 200，结果 scope 为 `personal:acme:alice`。
- 日志无 JWT 原文与正文标记，含 `scope_resolved` 事件。

## 验证边界

- 本地与租户实测使用临时 HOME、临时端口、合成 upstream 与合成数据，不触碰生产 `~/.config/utility` 与 Qdrant 数据。
- utility 桌面端 UI 的完整人工交互与真实外部 LLM provider 未在本阶段执行，列入阶段 4 L3 待验。

## 结论

阶段 2 个人 local 链路无回归，命名租户多用户分层与 proxy 链路实测通过（L2）。
