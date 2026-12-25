# 阶段 2 分层、proxy 与 scheduler 实跑（2026-12-25 UTC+8）

真实启动命名租户 JWT 与本地单用户两组角色进程后，分层记忆、神经网、token-proxy 多用户 usage 与 consolidation 入口均按预期工作。

## 环境与方法

- 脚本：`/tmp/stage2_run.py`（合成租户 `acme`，用户 `alice`、`bob`；合成 upstream 返回固定 usage）。
- 进程：真实 `minod --serve --service all`，包含 `gateway-edge`、`memory-worker`、`scheduler-worker` 与 token-proxy；租户场景启用 JWT（临时 RSA JWKS），本地场景使用 `local` 模式。
- 资源：临时租户根目录、临时端口、临时 SQLite 与合成 upstream；执行结束后停止进程。
- 输出：`/tmp/stage2_run_out.json`，退出码 `0`，顶层 `ok=true`。

## 结果摘要

| 检查项 | 租户 `acme` | 本地 `local` |
| --- | --- | --- |
| edge `/health` | HTTP 200 | HTTP 200 |
| proxy `/health` | HTTP 200 | HTTP 200 |
| proxy chat 请求 | alice 200、bob 200 | 200 |
| usage 归属 | alice `personal:acme:alice/agent-a`；bob `personal:acme:bob/agent-b` | `local/local-user`，scope 为空 |
| usage 汇总隔离 | alice `input_tokens=11`；bob `input_tokens=12` | `input_tokens=13` |
| 日志脱敏 | 无 JWT、无正文标记、含 scope 事件 | 无 JWT、无正文标记、含 scope 事件 |

租户分层实跑（子进程调用真实 `migrate_network`、`consolidate.run_daily`、`attractor.activate`）：

- alice 与 bob 各自生成 `net:personal:acme:alice` 与 `net:personal:acme:bob` 网络，各 1 个 neuron，作用域内 neuron id 为 `personal:acme:<user>:shared-ep-<n>`。
- `run_daily` 各自成功返回；`attractor.activate` 各自只激活自己的 neuron。
- `POST /api/consolidation/run` 使用 alice 的 admin JWT 返回 HTTP 200，`job=daily`、`scope_id=personal:acme:alice`。

## 关键原始片段

```json
{
  "tenant": {
    "edge_health": true,
    "proxy_health": true,
    "proxy_status_alice": 200,
    "proxy_status_bob": 200,
    "usage_rows": [
      ["acme", "alice", "personal:acme:alice", "agent-a"],
      ["acme", "bob", "personal:acme:bob", "agent-b"]
    ],
    "summary_alice": [200, {"input_tokens": 11, "output_tokens": 1}],
    "summary_bob": [200, {"input_tokens": 12, "output_tokens": 1}],
    "consolidation_run": [200, {"job": "daily", "scope_id": "personal:acme:alice"}]
  },
  "local": {
    "edge_health": true,
    "proxy_health": true,
    "proxy_status": 200,
    "usage_rows": [["local", "local-user", "", ""]],
    "summary": [200, {"input_tokens": 13, "output_tokens": 1}]
  }
}
```

## 失败与排查记录

首次实跑租户场景 `gateway-edge` 健康检查失败：`minod` 用无身份请求探测 `/health`，JWT 部署下被认证中间件拒绝并返回 400/401，minod 判定失败后关闭全部子角色。排查确认 `MembershipResolver` 要求 tenant 上下文而健康探测无 token/tenant 头；修复为 JWT 部署下无 `Authorization` 的 `GET /health` 返回最小公开健康响应（edge 与 proxy 同步处理），无效 token 仍拒绝，并补测试。重跑后两组场景全部通过。

## 验证边界

- 该实跑覆盖真实角色进程、JWT 认证、proxy 转发、usage 写入与查询、分层记忆/神经网任务与 consolidation HTTP 入口；真实外部 LLM 上游与桌面端 UI 链路未在本阶段执行（L3 待验）。
- 实跑使用假 upstream 与合成数据，未触碰生产配置与数据。

## 结论

阶段 2 命名租户与本地场景真实进程实跑通过（L2），退出码 `0`。
