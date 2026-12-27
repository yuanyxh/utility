# 验证证据（2026-12-27）

- gateway 全量：`PYTHONPATH=src .venv/bin/python -m unittest discover -s tests -t .` → rc=0，`Ran 2210 tests ... OK (skipped=1)`
- gateway 门禁：`ruff format --check src tests scripts`、`ruff check src tests scripts`、`.venv/bin/mypy`（534 source files）、`python3 scripts/check_docs.py`、`python3 scripts/check_overfitting.py`（729 files, 0 findings）、`--check-contracts`、`--check-config-schema` 全部 rc=0
- utility：`bash scripts/run-tests.sh` → rc=0，348 Swift tests 0 failures，9/9 checks，overfitting 682 files 0 findings
- utility 设置 E2E：`bash scripts/e2e-settings.sh` → rc=0，coverage 126/126，roundtrip ok，render 14 categories，隔离 HOME 且测试期间生产配置哈希未变
- utility 门禁：`check-docs.py`、`check-doc-contracts.py`、`check-overfitting.py`、`gen-l10n.py --check`（740 keys）、`check-l10n-contract.py`、`check-contracts.py`（17 项）、`gen-contracts.py --check`（8 生成器）全部 rc=0
- 文档公式示例：`docs/zh/guides/model-pricing.md` 与 `docs/en/guides/model-pricing.md` 中 24 条公式经 gateway 计价引擎 `compile_formula` 全部通过
- 本机生产配置：宿主配置与网关配置的 `pricing` 段已写入 6 条上游模型规则并语义一致；经 gateway `load_pricing_config` 读取校验 `valid=true`、币种符号 `¥`、6 条规则可编译求值（模型名与公式不进入仓库跟踪文件）

## Review 修复摘要

- edge/rest 隔离：计价与用量费用聚合移至中立 `services/usage/`（`pricing.py`、`cost.py`、`scope.py`），edge 不再导入 `services.proxy`；作用域过滤与 `proxy_models` 共用同一实现
- 公式求值：布尔运算改为短路求值（避免 `and`/`or` 守卫分支除零）；`round` 异常归一为 `FormulaError`；币种符号拒绝空白
- 迁移：`api_usage.upstream_model` 回填仅在新增列时执行，避免每次启动全表扫描
- 聚合缓存：缓存键纳入 principal 模式与用户维度，避免 local/scoped 结果串用
- 尾注识别：模型段与费用段正则支持带 `/` 等字符的上游真实模型名，补测试
- 测试隔离：响应尾注集成测试使用独立合成模型/别名并在清理时删除插入行；修正工具数量与模块收敛快照
- 设置 E2E：补充 `SettingsCheckSample` 的 pricing 字段与网关配置校验，修复 roundtrip 缺键失败
- 部署后用户反馈尾注费用位置：旧格式 `model | 上下文 ... | model - 已使用 cost¥` 末尾重复模型；已改为首段 `model - 已使用 cost¥ | 上下文 ...`，不再重复模型，同时保留旧格式剥离兼容。验证：`build_note` 实际输出符合目标形态、尾注/计价/工具 16 定向测试 OK、gateway 全量 2210 tests OK (skipped=1)、ruff/mypy/docs/overfitting 通过；当前已部署 1.3.52 仍为旧格式，需重新部署生效
- 用户指出最初要求 `usage_cost` 支持 `days` 参数：已补齐非负整数 `days`（默认 `0` 即截止日期当天，`N` 从 `date` 往前数 `N` 天到 `date` 含首尾），范围聚合与缓存键同步；返回新增 `days`/`startDate`/`endDate` 并保留 `date`；工具 schema/注册、跨仓契约、文档、生成文件同步；验证：usage_cost 单元/工具/契约 24 定向测试 OK、gateway 全量 2212 tests OK (skipped=1)、utility 348 tests 0 failures 9/9、ruff/mypy/docs/overfitting/contracts 全部通过
- 1.3.53 部署验证：运行中 utility 版本 `1.3.53`，token-proxy/edge 进程为部署后新启动，`/health` 9001 与 8613 均 HTTP 200；生产 venv `services/usage/cost.py`、`proxy_response_note.py`、`tool_schema.py`、`tool_registration.py`、`edge/routes.py`、`core/tool_text.py` 与源码字节一致并含 `days`；edge/token-proxy 日志近期无 ERROR/Traceback；对运行中 `127.0.0.1:9001/mcp` 实调 `tools/list`，`usage_cost` 参数为 `date`/`days`/`timezone`，`days` 描述与 schema 正确；实调 `tools/list` 后调用 `usage_cost(days=1)` 返回 `days=1`、`date=2026-12-27`、`startDate=2026-12-26`、`endDate=2026-12-27`、`timezone=Asia/Shanghai`、`pricingValid=true`
- 官方用量导出核对：官方各档单价与当前配置公式一致；本地代理 `usage_cost` 只统计经过 token-proxy 的调用，差额来自同一 API Key 的直连调用（含宿主内部摘要/记忆直连调用），用户确认这些用量不走代理；计价公式无需修改。
