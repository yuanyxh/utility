# 阶段 0 暴力测试（2026-12-25 UTC+8）

## 用例与覆盖

测试文件：`agent-gateway/tests/bruteforce/test_stage0_auth_migration.py`（L2，全部通过）

1. 畸形 JWT：空串、`.`、非法 base64、`none` 算法、100KB 超长 token、120 个随机字符 token（含 NUL/Unicode 边界）均抛 `AuthError` 且不崩溃。
2. Scope/claim 注入：`../escape`、NUL、>192 字符、空格、相对路径、跨租户 scope、空列表、非字符串/对象类型都返回 `401 invalid_token`，错误信息不含 token 原文。
3. 畸形 JWKS：空 keys、缺字段 RSA、字符串 keys、非对象、数组/字符串/None，均不信任任何 key 并抛 `AuthError`。
4. 迁移数据模糊：40 条带引号/特殊字符 `node_id` + 实体，批量 `limit=7` 游标续跑共更新 41 行，最终 `scope_backfill_status == {}` 且 `user_version == 12`。
5. 项目配置模糊：随机 JSON 结构（嵌套对象/数组/敏感键/错误类型）加载永不抛异常，敏感键被剔除且日志不含敏感值，结果始终为合法默认或解析配置。

## 执行结果

```text
PYTHONPATH=src .venv/bin/python -m unittest tests.bruteforce.test_stage0_auth_migration
Ran 5 tests ... OK
```

并纳入阶段 0 定向套件（54 tests OK，VM 同套件 54 + mesh 24 = 78 tests OK）。

## 结论

恶意 JWT/JWKS、scope 注入、迁移异常数据与项目配置攻击面均被拒绝或安全降级，无崩溃、无敏感信息泄露（L2）。
