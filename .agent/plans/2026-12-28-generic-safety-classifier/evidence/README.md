# 通用安全分类器验证与生产配置同步（2026-12-28）

被测改动：安全分类器通用层移除 Claude 专属代码，适配层改由 `modelProxy.classifierAdapters` 声明；旧 `proxy_claude_classifier.py` 与 `modelProxy.clientAccel` 移除；内置 Claude Code 适配项默认可启停、可新增自定义适配器共享通用规则；格式感知默认值、`apiFormat` 过滤、流式跳过本地短路、`categoryPattern` 全匹配与旧配置迁移同步两仓代码/契约/i18n/文档/设置界面。

## 1. 自动化验证（宿主）

| 命令 | 退出码 | 结果 |
| --- | --- | --- |
| gateway `unittest discover -s tests -q` | 0 | Ran 2275 tests in 78.9s, OK (skipped=1) |
| gateway `ruff format --check src tests` / `ruff check src tests` | 0 | 565 files already formatted / All checks passed |
| gateway `mypy src`（全量） | 0 | Success: no issues found in 277 source files |
| gateway `--check-contracts` / `--check-config-schema` / `scripts/check_docs.py` / `scripts/check_overfitting.py` | 0 | contracts ok / config schema ok / 55 md / 755 files 0 findings |
| utility `bash scripts/run-tests.sh` | 0 | 355 Swift tests 0 failures，9/9 门禁（含契约 17 项、8 生成器、overfitting 691 files 0） |
| utility `bash scripts/e2e-settings.sh` | 0 | coverage 122/122、roundtrip ok、render 15 categories、production config hashes unchanged |
| utility 文档/契约/架构/l10n | 0 | check-docs 52 files、check-overfitting 691 files 0、l10n 797 keys 0 warning、gen-contracts 8 generators、check-contracts 17 checks、doc-contracts 67 files、architecture 41 Core files |
| utility 打包 `SIGNING_IDENTITY=<sha1> bash scripts/package-utility.sh` | 0 | clean release build、Gateway wheel/契约同步、`Utility-1.3.60.dmg`、二进制 SHA-256 `d09c132b5b2838d2de87c746d8c11036710271297e93120091b533929758a7d7` |

Review 修复项（迁移旧 `clientAccel`、`categoryPattern` inline flags/锚点、OpenAI 默认 stop/refusal、`apiFormat` 过滤、流式跳过本地短路、空 refusal/客户端匹配校验）均有单测覆盖。

## 2. 虚拟机端到端隔离验证（L3）

- Level: virtual-machine（L3 隔离实跑），复用 Lume `utility-env`；真实打包 `Utility-1.3.60.app`（宿主与 VM 二进制 SHA-256 `d09c132b5b2838d2de87c746d8c11036710271297e93120091b533929758a7d7` 一致）。
- 环境：GUI 会话下 `open -n --env HOME=/tmp/e2e-classifier/home --env CFFIXED_USER_HOME=... --env TMPDIR=...` 启动隔离 HOME；合成配置 `/tmp/e2e-classifier/home/.config/utility/config.yaml`（不复制生产配置/数据/凭据），独立端口 `19301`（edge）/`19302`（proxy）/`19310`（本地 mock 上游）；配置含内置 `claude-code` 适配器与自定义 `openai-demo`（`apiFormat: openai`、自定义标签 `risk`/`kind`/`reason`、自定义 rewriteInstruction、`allowStream: true`）。
- 脚本：`verify_classifier_e2e.py` + `mock_classifier_upstream.py`（本目录）；合成配置模板 `e2e-config.json`。
- 首启结果：应用首启安装 wheel、四角色 ready，`verify_classifier_e2e.py` **12/12 passed，`CLASSIFIER_E2E_OK`**：
  1. edge/proxy ready；隔离 HOME 生成 `agent-gateway.yaml` 含 `classifierAdapters`（claude-code + openai-demo）、无 `clientAccel`。
  2. 内置 Claude 适配器按 header 匹配本地 allow（`<severity>0</severity>`，上游 0 调用，用量 `route_reason=local_classifier`、`route_detail` 含 `adapter=claude-code rule=allow-readonly decision=allow`）；按 UA 匹配本地 block（`<severity>100</severity><category>Destructive Operation</category>`，上游 0 调用）。
  3. 用户规则目录共享：自定义 `policy/10-custom.yaml` 的 `mkfs` block 同时作用于两个适配器（分类 `Custom Format`）。
  4. 内置适配器 escalate：重写为精简提示词、模型覆盖 `classify-model`、`max_tokens=32`、去掉大段原始上下文、经 OpenAI provider 转发；上游返回带 prose 的裁决由通用守卫修复为 `<severity>20</severity>` 并记录 `classifier_verdict_repaired(adapter=claude-code, reason=prose_wrapped)`。
  5. 自定义 OpenAI 适配器：本地 allow/block 输出 OpenAI 响应 envelope 与自定义 `risk`/`kind` 标签；escalate 使用自定义 `rewriteInstruction`、无 `thinking` 字段、守卫修复 `<risk>25</risk>`；流式请求即使 `allowStream: true` 命中适配器也跳过本地短路/改写，只做模型与 `minMaxTokens=128` 策略后转发 SSE（`SYNTHETIC-STREAM-OK`）。
  6. 客户端不匹配（无 `x-openai-classifier` 且 UA 不符）时原样转发，不本地分类/改写。
  7. 运行中修改用户策略文件后规则热加载生效（`wipefs` → `<category>Custom Wipe</category>`，上游 0 调用）。
- 重启恢复：`osascript` 优雅退出后无 19301/19302 监听；同隔离 HOME 再次启动复用已安装 venv，四角色与代理 ready，复跑 `verify_classifier_e2e.py` 仍 **12/12 passed，`CLASSIFIER_E2E_OK`**。
- 清理与残留：优雅退出 app、停止 mock、19301/19302/19310 无监听、VM 测试目录移入 VM `~/.Trash`、`lume stop utility-env`；宿主临时包/脚本/日志移入宿主废纸篓；生产配置/数据库/进程未在 VM 中读取或写入。
- 限制：隔离环境用本地 mock 上游验证适配器/协议/守卫/改写，未调用真实外网模型；GUI 未点击交互；VM 系统代理 `127.0.0.1:7897` 未运行时首启 pip 需 `no_proxy='*'` 直连依赖源（环境配置，非业务代码）。

## 3. 生产配置同步

- 备份：`~/.config/utility/config.yaml.bak-classifier-20261228-181524`、`~/.config/utility/agent-gateway.yaml.bak-classifier-20261228-181524`（CLI 另保留 `config.yaml.bak`）；权限已收紧为 `600`。
- 使用本次打包 CLI 执行 `utility config --migrate --dry-run`（`missing=0`，退出 0）后执行 `utility config --migrate`（退出 0，`backup=.../config.yaml.bak`）。
- 语义差异仅 `added modelProxy.classifierAdapters` 与 `removed modelProxy.clientAccel`（其余键无变化）；迁移后内置适配器 `claude-code` 延续旧 `clientAccel` 的 `enabled: true` 与默认匹配条件，`agent-gateway.yaml` 已同步 `server.proxy.classifierAdapters`（1 项、无 `clientAccel`），`PROD_CONFIG_OK`。
- 生产已安装应用当前仍为 `Utility 1.3.59`（不含通用适配器运行时）；需部署本次 `Utility 1.3.60` 后新配置与新网关代码生效。
