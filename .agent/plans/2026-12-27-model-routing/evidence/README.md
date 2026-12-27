# AI 模型名 + 本地代理严格路由验证（2026-12-28）

被测改动：内部 AI/翻译只配置模型名称（`ai.model` / gateway `llm.model`），经本地 token-proxy `/raw/v1/chat/completions` 按提供方 `models`/`aliases` 路由；移除 `ai.baseURL`/`ai.apiKey`、gateway `llm.baseURL`/`llm.apiKey`、`AI_API_KEY`、`SUMMARY_API_URL`；内部请求严格路由且不回退 `providers[0]`；内部运行时令牌与协议转换原始用量保真。

## 1. 自动化验证（宿主）

| 命令 | 退出码 | 结果 |
| --- | --- | --- |
| `bash scripts/run-tests.sh` | 0 | 348 tests 0 failures，9/9 门禁（含契约 17 项、8 生成器、overfitting 0） |
| `bash scripts/e2e-settings.sh` | 0 | coverage 124/124、roundtrip ok、render 14 categories、production config hashes unchanged |
| `bash scripts/e2e-isolated.sh` | 0 | graph/workspace 隔离 E2E passed |
| `xcrun swift-format lint`（手写改动文件） | 0 | 无告警 |
| gateway `ruff format --check` / `ruff check` / `mypy` | 0 | 548 文件格式、lint 与 261 source files 类型通过 |
| gateway `--check-contracts` / `--check-config-schema` / `scripts/check_docs.py` / `scripts/check_overfitting.py` | 0 | 契约、schema、53 文档、729 文件过拟合检查通过 |
| gateway `unittest discover -s tests` | 0 | 2227 tests OK（skipped=1） |

## 2. 虚拟机端到端隔离验证（L3）

- Level: virtual-machine（L3 隔离实跑），复用 Lume `utility-env`；最终真实打包产物 `Utility-1.3.55.app`（二进制 SHA-256 `5737c7ae920ec2e3a1ae5842d7d303abc1f42632d7a45518ffd4db5021d1bba2`，宿主与 VM 哈希一致）。
- 环境：GUI 会话下 `open -n --env HOME=... CFFIXED_USER_HOME=... TMPDIR=...` 启动隔离 HOME `/tmp/e2e-route/home`；不注入生产配置/数据/凭据。独立端口 `19301`（edge）/`19302`（proxy）/`19310-19311`（本地模拟上游）；合成模型 `mimo-v2.6-flash`、别名 `mimo-alias`、Anthropic 提供方模型 `anthro-flash`（测试计价公式与缓存字段）。
- 脚本：`verify_route_e2e.py` + `mock_upstream.py`（本目录）；通过已安装 wheel 的应用 venv 运行。
- 结果：首启 wheel 安装完成，`MemoryWorker`/`SchedulerWorker`/`GatewayEdge`/`TokenProxy` ready，`verify_route_e2e.py` **15/15 passed，`ROUTE_E2E_OK`**：
  1. edge/proxy `/health` ready，调试日志中 TokenProxy 启动早于 MCP；
  2. 所有子进程共享运行时 `GATEWAY_INTERNAL_TOKEN`（32 字符）；MCP remember/recall 在 mem0 构造使用代理占位密钥下正常；
  3. `/api/llm/chat`、`/api/summarize`、`/api/quality/score`（engine=llm）经代理按 `mimo-v2.6-flash` 命中 OpenAI 提供方，上游收到 `Authorization: Bearer <mock-provider-key>` 且无内部 token/route/tenant 头；
  4. `/raw` 严格内部请求形态（thinking enabled + reasoning_effort low）命中模型；无内部 token + 伪造 Bearer 返回 401，带内部 token 绕过命名租户鉴权分支返回 200；
  5. 严格路由未命中模型返回 400 `code=model_not_routed`，上游调用增量为 0；别名 `mimo-alias` 映射到 `mimo-v2.6-flash`；非严格外部请求保持回退行为；
  6. OpenAI→Anthropic 非流式转换：上游路径 `/v1/messages`、`x-api-key` 替换、`max_tokens=4096`、`thinking={enabled,budget_tokens:1024}`、不转发 `reasoning_effort`；客户端响应 usage `prompt_tokens=13`/`completion_tokens=5`/`cached_tokens=2`；
  7. 流式转换返回 SSE `synthetic-ok`；MCP `usage_cost(days=0)` 中 `anthro-flash` 行增量为 requests 2、input 20、output 10、cache_read 4、cache_write 2、cost `60.00¥`（按原始 Anthropic usage 记账，含 cache 字段，priced=true）。
- 重启恢复：`osascript quit` 后 app 与子进程退出、19301/19302 无监听；再次启动日志 `already installed`，三角色与代理 ready，复跑 `verify_route_e2e.py` 仍 **15/15 passed，`ROUTE_E2E_OK`**（用量累计 requests 4 / cost 120.00，脚本按增量断言 60.00）。
- 清理：优雅退出 app、停止 mock、测试目录移入 VM 废纸篓、撤销临时自动登录与 `/etc/kcpassword`、`lume stop utility-env`；宿主临时包/脚本移入宿主废纸篓。生产配置/数据库/进程未在 VM 中读取或写入。

## 3. 限制

- 真实外网模型未接入（隔离环境使用本地模拟上游验证路由、协议转换、用量与计价边界）；生产配置已另行同步为 `mimo-v2.6-flash` 并要求部署新构建后生效。
- 翻译面板 GUI 快捷键未点击（VM 无辅助功能授权）；翻译请求形态（模型名、thinking/effort、内部头、严格路由）经 `/raw` 端到端代理路径验证，面板缺失模型/代理未启用错误由 Swift 单测与设置检查覆盖。
