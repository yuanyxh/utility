# 阶段 4 个人本机与租户全场景实测

## 个人本机 smoke

- 本机未生成 `~/.config/agent-gateway/agent-gateway.yaml`，阶段 4 未读取或修改生产配置/数据。
- utility 隔离设置回归通过：`coverage: 125/125`、`roundtrip: ok`、14 分类离屏渲染、`production config hashes unchanged`。
- 隔离 `agent-gateway --check` 退出码 0；`e2e_multitenant_scope.py` 使用临时 `HOME`/`GATEWAY_HOME`/`XDG_CONFIG_HOME` 与本地 mock LLM，未外联。

## 租户全场景

`e2e_multitenant_scope.py --isolated` 在双租户合成数据上验证：多用户个人/部门/租户公共 scope、三检索模式（personal/authorized/global）、跨租户与同租户跨用户拒绝、项目配置与路径白名单、LLM profile 路由、旧配置 v1 降级、v11 库迁移备份/回填/续跑入口、真实角色进程 JWT 鉴权、日志脱敏与临时环境清理，结果 `E2E_MULTITENANT_OK`。

## 证据等级与未达 L3 项

- L3：隔离双租户真实角色进程 JWT E2E、VM 测试、utility 设置 E2E。
- 未执行：连接真实企业网关 JWKS 与真实 LLM 上游的生产式联调；未在真实个人 `utility app` 上做长期使用 smoke。上述由本地 mock JWKS/JWT/LLM 与隔离测试替代，需部署联调时再验。
