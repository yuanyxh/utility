# P1 全局协议评估表

日期：2026-12-21（UTC+8）。事实来源：`agent-gateway` 源码盘点（`core/conventions.py`、REST、Mesh、quality、read、memory、proxy、grader、调度与存储）与 `utility` 消费侧核对。纳入项统一导出到 `agent-gateway/contracts/conventions.json`，由 `agent-gateway/src/agent_gateway/core/conventions.py` 提供常量与校验辅助，`utility` 生成 `Sources/Core/ProtocolConventions.swift`。

## 一、候选协议判定

| 候选 | 判定 | 事实依据 | 落点 |
|---|---|---|---|
| 状态码与错误码 | 纳入 | REST、Mesh、quality、read、graph、memory 错误码各自散落；Mesh 已有 `error_code`，REST 有 HTTP 状态与 200 业务错混用 | `errors.namespaces` 按命名空间登记 `code → http_status`；代码常量进 `core/conventions.py`，Swift 生成 `ErrorCode` 常量 |
| 响应信封 | 纳入 | 成功 `{"ok": true, ...}`，错误 `{"ok": false, "error_code": ..., "detail": ...}`，memory/proxy 仍有 `{"error": "..."}` 旧形态 | `response_envelopes` 固化 success/error 形状与 legacy_error 注记；网关提供 `success_envelope`/`error_envelope`；存量路由迁移归 P3/P6/P7 |
| 分页/游标/截断 | 纳入 | 摘要截断已有 `truncated`/`truncated_by`/`next_cursor`，回忆与列表接口各自定义 limit/offset | 统一字段语义与 `truncated_by` 取值（chars/limit/scan/has_more）、`validate_pagination`/`validate_truncation` |
| 时间与时区 | 纳入 | 日志、mesh、trace、归档时间格式不统一 | 传输层统一 RFC3339 UTC 毫秒 `YYYY-MM-DDTHH:MM:SS.sssZ`，解析接受带时区偏移；提供 `format_utc_timestamp`/`parse_utc_timestamp`；DB 内部 naive 时间归 P5 |
| ID/trace | 纳入 | `trace_id` 已出现在 MCP 响应（`rt_YYYYMMDD_HHMMSS_xxxxxx`），graph 工具用 `gl_`/`gi_`，message_id 为 uuid4 hex | `ids` 固化各 ID 正则与 header `X-Trace-Id`；提供 `new_trace_id`/`validate_trace_id`/`validate_service_id` |
| 配置优先级与空值语义 | 纳入 | gateway `config.raw` 已实现 env→yaml→default，宿主注入 env 与 yaml 空值行为需要跨语言共识 | `config.priority`、根目录与 `empty_semantics`：env 存在即生效（含空串），yaml null/空串回落默认，文件缺失或非法按空映射 |
| 并发锁与原子写 | 纳入 | 宿主 `workspaces.json` 用 flock；网关 summarize/graph/qdrant 各有锁，mesh 写入 temp+os.replace；SQLite busy_timeout 不一 | `persistence` 固化原子写方法、命名锁清单、SQLite WAL/busy_timeout 与可恢复删除；实现收敛归 P8 |
| 版本协商 | 纳入 | P0 已定顶层 `contract_version=1`，缺统一不匹配行为 | `version_negotiation` 固化拒绝策略与 `contract_version_mismatch` 错误码；`check_contract_version` 辅助 |
| 命名与序列化 | 纳入 | 跨仓 JSON 字段风格、编码、契约文件排版无明文约束 | 跨仓 JSON 统一 snake_case、UTF-8、ensure_ascii=false；契约文件 2 空格缩进 + 尾换行 |
| 日志与 trace | 纳入 | 网关日志字段按事件散落（tool_call、quality_score、graph_indexer、gateway_log 等），部分有 trace_id；宿主日志无统一字段 | 全局仅收格式（文本/JSONL）与必需关联字段 `trace_id`/`error_code`；域事件字段清单由 P7/P8 域契约收敛 |
| 健康与就绪 | 纳入 | MCP `/health` 返回 status/service/memory_network/quality，proxy `/health` 返回 status，mesh `/mesh/health` 返回 ok/gateway；宿主 `isHealthyBody` 手写 `"status"=="ok"` | `health` 固化状态枚举、端点与字段；宿主改用生成常量 `ProtocolConventions.Health` |
| 鉴权边界 | 纳入 | MCP/proxy 默认仅监听 127.0.0.1，非 loopback 的 mesh 需 Bearer token，否则启动失败；存在 local-only 路由与 401/403/421 拒绝码 | `security` 固化 loopback 主机、默认绑定、token 要求、Bearer 比较方式与拒绝状态；不新增鉴权机制 |

## 二、协议所有者与消费方式

- 定义与导出：`agent-gateway` 的 `core/conventions.py` 是唯一常量源，`contracts.py` 导出 `contracts/conventions.json` 并纳入 manifest。
- 消费与校验：`utility/scripts/check-contracts.py` 校验 manifest 与 `conventions.json` 结构；`utility/scripts/gen-conventions.py` 生成 `Sources/Core/ProtocolConventions.swift`，`--check` 在测试与打包门禁中拦截漂移。
- 依赖方向：gateway 不读取 utility 文件或生成物；utility 只读 gateway 导出的契约副本。

## 三、本阶段替换范围

- 已替换：宿主 MCP 健康检查（`PythonDaemon.isHealthyBody`）改用 `Health.statusField`/`statusOK`/`serviceField`；`MeshClient` 卡默认状态与响应信封字段改用 `DomainStatus.MeshService.ready` 与 `Envelope.ok`/`errorCode`/`detail`。
- 后续协同：REST/Mesh/quality/read/memory 的域内错误码扩展、旧 `{"error": ...}` 路由迁移与各域日志字段在 P3/P6/P7 落地，最终在 P9 清零手写字面量。
