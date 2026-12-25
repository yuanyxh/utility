# 阶段 1 个人 local 回归与租户实测（2026-12-25 UTC+8）

个人 `local` 单用户使用链路保持可用，命名租户多用户隔离链路实测通过。

## 个人 local 回归

脚本：`/tmp/stage1_local_smoke.py`，真实启动 `gateway-edge`、`memory-worker`、`scheduler-worker`，临时 HOME 与本地模式，退出码 `0`。

| 检查项 | 结果 |
| --- | --- |
| `/health` | `status=ok`，`ready=true`，`tenant_id=local`，`auth_mode=local` |
| 伪造身份头 | 携带伪造 `x-user-id` 返回 HTTP 200，不改变本地身份 |
| remember | `success=true`，返回 `memory_id` 与 `layer=hot` |
| recall | 返回刚写入的记忆，`recall_self=true` |
| `memory_get` | `found=true` |
| 锚点 | `anchor_count=1` |
| 日志脱敏 | `has_secret_content=false`、`has_scope_resolved=true` |
| 清理 | `sockets_cleaned=true`、`locks_cleaned=true` |

原始结果：`/tmp/stage1_local_out_final.txt`。

## 命名租户实测

双用户双租户真实服务实跑结果见 [run.md](run.md)：

- `acme` 的 alice/bob 与 `beta` 的用户写入、召回、按 id 读取、锚点与 cold 层均隔离。
- 跨用户按 id 读取返回 `not_found`；跨用户 cold forget 返回 `not_found`。
- 日志无 token 与正文，含 `scope_resolved` / `cross_scope_denied` 事件。

## 验证边界

- 本地回归采用临时 HOME，不触碰生产 `~/.config/utility` 与生产 Qdrant 路径。
- utility 桌面端 UI 的完整人工交互未在本阶段执行，列入阶段 4 L3 待验。

## 结论

阶段 1 个人 local 链路无回归，命名租户多用户链路实测通过（L2）。
