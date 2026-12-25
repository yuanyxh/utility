# 阶段 0 个人 local 与租户实测（2026-12-25 UTC+8）

## 个人 local 模式（隔离临时 HOME，不触碰生产）

- 真实启动 `gateway-edge`（临时 `HOME`/`GATEWAY_HOME`，端口 19012，无 `GATEWAY_TENANTS`，`GATEWAY_USER_ID=alice`）。
- `GET /api/runtime/status` → 200 `partial`（仅 edge 进程启动，worker 未启动属预期）。
- 伪造 `x-user-id: mallory` → 仍 200，身份由本租户 local Principal 决定（`scope_id=personal:alice` 在日志中）。
- 日志事件：`scope_resolved`；无认证拒绝，无 token 输出。
- 个人正常使用回归：
  - utility `swift build` 通过；`bash scripts/run-tests.sh` 326 Swift tests 0 failure，9/9 门禁通过（含动态访问门禁、过拟合 0 findings）。
  - gateway 全量 1885 tests（含既有 memory/recall/anchors/graph/quality/proxy）通过，未改变 local 默认回退与个人数据路径。

## 租户 mock 实测

- 临时生成 RSA 密钥与 JWKS 文件，租户 `acme`/`beta` 独立根目录与 YAML（`server.auth.mode: jwt`，`mesh.enabled: false`），共用 mock JWKS。
- 结果：`acme` 有效 token 200；`beta` 有效 token 200；`acme` 携带 `beta` token 401 `invalid_token`；无 token 401 `unauthorized`；畸形 token 401 `invalid_token`；日志无 token 原文。
- 项目配置隔离：测试分别写入 v1/v2 fixture，验证 `graph` 优先、未知字段保留、敏感键拒绝与热重载；迁移测试验证旧数据归默认个人 scope 且不同 scope 可同名。

## 结论

个人 local 路径与阶段 0 前行为兼容（只读 smoke + 全量回归，L2）；租户 mock 隔离有效（进程实跑，L3）；未触碰真实生产配置或数据。待验项：阶段 1 多用户 IPC/worker 全链路与真实租户网关签发 JWT 的端到端验证（留待 G1+）。
