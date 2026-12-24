# 渲染抓取组件与 RSS 日报改版 实施计划

**目标：** 抽出可复用的离屏 WebView 渲染抓取组件并接入 read_url，同时按新模板重做 RSS 日报输出。
**背景：** RSS 正文走 gateway 的静态 HTTP 抽取，JS 渲染站点只能拿到空壳；日报格式也一直用 blockquote 预览，失败条目没有出口。
**架构：** Swift CLI 新增 `render` 子命令（隐藏 WKWebView 渲染后输出 HTML）；gateway `read_url` 增加 render tier（local → use_proxy → render），HTML 仍交给统一的 `extract_article` 转 Markdown；RSS 侧两阶段抓取并按新格式渲染。
**技术栈：** Swift 6 / AppKit / WebKit；Python ≥3.12 / trafilatura（可选）。
**计划状态：** 已批准（用户 2026-12-11 `/goal` 直接下达执行指令）
**依据：** 用户 2026-12-11 `/goal` 九项要求；`Sources/CLI/WebSearchCommand.swift`、`agent-gateway/src/agent_gateway/services/read/read_service.py`、`Sources/RSS/RSSDigestService.swift`、`Sources/RSS/RSSDigestRender.swift`。

## 非目标

- 不做旧日报归档迁移（用户明确「已存在数据不处理」）。
- 不替换 `WebSearchCommand` 的 Google 抽取逻辑，只复用其离屏窗口模式。
- 不给 MCP `read_url` 工具开放 `render` 参数（用户已拍板：不开放）。
- 不删除 `html_to_markdown`：它有调用方（`extract_article` 回退、`html_to_text`），不满足删除条件。
- 不做 RSS 历史条目补抓。

## 全局约束

- 跨仓：utility 与 agent-gateway 各自独立提交；未获授权不提交。
- 删除文件移入 `~/.Trash/`，不物理删除。
- 新增跨语言 env 必须同时进 `baseEnvironment()` 与 `taskEnvironmentOverrides()`。
- i18n 唯一数据源 `Sources/Resources/<lang>.json`，改后必须重新生成 `L10nKeys.swift`。
- 代码内注释、日志一律英文；用户可见文案走 l10n。
- 未经用户允许不提交。

## 复杂度追踪

无。

## 假设

- 假设 A：`utility render` 作为普通 CLI 子命令可自建 `NSApplication` 驱动 WKWebView；`WebSearchCommand` 已证明该路径可行。
- 假设 B：渲染后的 HTML 交给 `extract_article` 能得到正文；若 trafilatura 不可用，回退 `html_to_markdown` 整页转换。
- 假设 C：RSS 失败条目数量少（通常个位数），单次 WebView 50–100MB、1–3s 的开销可接受；若实测失败条目超过 10 篇，改为只对前 N 篇渲染并记录跳过。

## 取舍

| 决策 | 代价 | 什么证据会让我改主意 |
|---|---|---|
| 渲染输出 HTML，由 gateway 统一转 Markdown | 跨进程传输体积大，上限 2 MB；比在 Swift 内转 Markdown 多一次转换 | 渲染 HTML 常在 2 MB 以上且 `extract_article` 质量明显下降 |
| read_url 内部新增 render tier，默认关闭 | 每个调用方都要显式传 `render=true` 才会用 | 其他调用方也需要自动渲染，且实测成本可接受 |
| RSS 第二轮统一传 `useProxy=true, render=true` | 对第一轮失败页会重复一次本地抓取 | read_url 增加 skip_local 后能显著省时 |
| 新日报用 markdown 代码围栏包正文 | 围栏长度要动态计算，解析更复杂 | 正文中代码围栏冲突无法可靠处理 |
| 历史/重复条目完全不进输出 | 无法从日报追溯为什么没收录 | 用户需要可追溯性 |
| 不给模型开放 render 参数 | 其他 agent 场景无法主动要求渲染 | 有真实需求且调用量可控 |

## 交付分档

| 阶段 | 范围 | 交付标准 |
|---|---|---|
| MVP | 任务 1-5 | `utility render` 可用；read_url 能走 render tier；RSS 能对失败条目触发渲染 |
| 完整版 | 任务 1-10 | 新日报格式、失败条目区、l10n、测试、死代码清理、review |
| 增强 | 后续 | 渲染结果缓存、批量复用同一 WebView、渲染质量评估 |

## 存储与迁移

| 场景 | 行为 |
|---|---|
| 首次运行（无归档文件） | 按新格式创建当天文件 |
| 有旧格式归档 | 读取时兼容旧 blockquote 格式；不批量改写历史文件 |
| 同日重跑 | 解析旧文件后合并，再按新格式重写当天文件；文章/过滤/失败三段按 URL 去重 |
| 数据文件解析失败 | 不覆盖原文件，直接报错退出，保留原归档 |
| 旧版本读到新格式 | 旧 `parseArticles` 不认识代码围栏，会把正文当普通行忽略；不会崩溃，重跑会用新版本重写。回滚命令：`git checkout -- Sources/RSS/RSSDigestRender.swift` |

## 性能与资源预算

| 项 | 上限 | 超限行为 | 验收基线 |
|---|---|---|---|
| 单次渲染 | 20 s（CLI），gateway provider 30 s | 返回 `render_timeout`，继续后续 tier/失败分类 | 本地 JS 测试页 3 s 内返回 |
| 渲染 HTML | 2,000,000 字符 | 截断并附 `truncated` 标记，正文提取仍可用 | 超限页面不崩溃 |
| RSS 每 URL 渲染次数 | 1 次 | 第二轮仍失败直接记失败条目 | 一次日报渲染调用数 ≤ 失败条目数 |
| 渲染并发 | 沿用 `rss.daily.maxConcurrency`（默认 4） | 超出排队 | 4 并发下无 WebContent 崩溃 |
| 单次 WebView 内存 | 约 50–100 MB | 进程随命令退出回收 | 连续 5 次调用无内存累积 |

## 文件结构

| 文件 | 动作 | 职责 |
|---|---|---|
| `Sources/Render/OffscreenPageRenderer.swift` | 新建 | 隐藏窗口 + WKWebView 加载、等待就绪、输出 HTML |
| `Sources/CLI/RenderCommand.swift` | 新建 | `utility render --url ...` JSON 输出 |
| `Sources/CLI/UtilityCLI.swift` | 修改 | 注册 render 子命令 |
| `Sources/MCP/PythonScriptRunner.swift` | 修改 | 两处注入 `GATEWAY_RENDER_PROVIDER` |
| `Sources/MCP/MCPClient.swift` | 修改 | `readMarkdown(render:)`；`ReadResult` 补解字段 |
| `Sources/RSS/RSSDigestService.swift` | 修改 | 两阶段抓取、失败分类、失败条目传递 |
| `Sources/RSS/RSSDigestRender.swift` | 修改 | 新格式渲染、解析、合并 |
| `Sources/Resources/zh-Hans.json` / `en.json` | 修改 | 新增失败区与 render 帮助文案 |
| `Sources/Core/L10nKeys.swift` | 生成 | 由 `scripts/gen-l10n.py` 重生成 |
| `Tests/UtilityTests/RSSDigestRenderTests.swift` | 修改 | 新格式断言与 round-trip |
| `agent-gateway/src/agent_gateway/services/read/read_service.py` | 修改 | render provider 与 tier |
| `agent-gateway/src/agent_gateway/services/mcp/server_rest.py` | 修改 | `/api/read` 接受 `render` |
| `agent-gateway/src/agent_gateway/services/mcp/server_tools.py` | 修改 | MCP handler 保持 `render=False` |
| `agent-gateway/tests/test_web_layers.py` | 修改 | render tier 单测 |
| `agent-gateway/tests/test_read_service.py` | 修改 | 失败分类断言 |

## 依赖图

```mermaid
flowchart TD
    T1[任务1 渲染组件+CLI] --> T2[任务2 宿主注入 env]
    T2 --> T3[任务3 gateway render tier]
    T3 --> T4[任务4 ReadResult 补解]
    T4 --> T5[任务5 RSS 两阶段抓取]
    T5 --> T6[任务6 日报新格式]
    T6 --> T7[任务7 l10n 与生成]
    T7 --> T8[任务8 死代码清理]
    T8 --> T9[任务9 测试与 E2E]
    T9 --> T10[任务10 review/构建/隔离验证]
```

## 任务

### 任务 1：Swift 离屏渲染组件与 CLI

**文件**

- 新建：`Sources/Render/OffscreenPageRenderer.swift`
- 新建：`Sources/CLI/RenderCommand.swift`
- 修改：`Sources/CLI/UtilityCLI.swift:13-22`
- 测试：`Tests/UtilityTests/RenderCommandTests.swift`（辅助函数级单测；真实渲染走任务 9 E2E）

**接口**

- 产出：
  ```swift
  struct RenderedPage {
      let ok: Bool
      let status: String       // ok | network_error | render_timeout | empty | invalid_url
      let requestedURL: String
      let finalURL: String
      let html: String
      let textChars: Int
      let elapsedMS: Int
      let error: String?
  }
  final class OffscreenPageRenderer {
      init(url: URL, timeout: TimeInterval, maxChars: Int,
           completion: @escaping (RenderedPage) -> Void)
      func start()
  }
  ```
- CLI 输出单行 JSON：`ok/status/requested_url/final_url/html/text_chars/elapsed_ms/error`。
- 就绪判据：`document.readyState === "complete"` 且 `document.body.innerText.length` 连续两次（间隔 500 ms）相同且大于 0；硬超时返回 `render_timeout`。
- 导航限制：只允许 `http/https`；取消 `target=_blank` 与 `window.open`；`websiteDataStore = .nonPersistent()`。
- `maxChars` 截断 HTML 时置 `status="ok"` 并在 `error` 写入 `truncated`。

**验收**

- [ ] `utility render --url <本地JS页>` 输出合法 JSON，`html` 含脚本注入后的文本
- [ ] 非 http URL 返回 `invalid_url`
- [ ] 超时页面返回 `render_timeout` 且进程退出码 1

**验证**

- 命令：`swift build && .build/debug/utility render --url http://127.0.0.1:18080/js.html`
- 期望：JSON 中 `"ok":true`，`html` 含测试页脚本写入的内容

**依赖 / 规模**：无 / M

- [ ] 步骤 1：写 `OffscreenPageRenderer`（隐藏 borderless NSWindow + WKWebView）
- [ ] 步骤 2：写 `RenderCommand` 并注册子命令
- [ ] 步骤 3：`swift build`
- [ ] 步骤 4：本地静态服务跑一次 JS 页面验证

### 任务 2：宿主注入 render provider

**文件**

- 修改：`Sources/MCP/PythonScriptRunner.swift:111-175`（baseEnvironment）
- 修改：`Sources/MCP/PythonScriptRunner.swift:337-374`（taskEnvironmentOverrides）
- 修改：`agent-gateway/scripts/check-router-config-contract.py`（若存在对应断言段）

**接口**

- 产出 env：`GATEWAY_RENDER_PROVIDER`，JSON：
  ```json
  {"command":["<binary>","render","--url","{url}","--timeout","{timeout}"],"timeout":30}
  ```
- 两处共用私有函数 `renderProvider(binary:)`，禁止各写一份字符串。

**验收**

- [ ] `baseEnvironment()` 与 `taskEnvironmentOverrides()` 产出同一 JSON
- [ ] 二进制路径不存在时不注入，gateway 侧 render tier 返回 `renderer_unavailable`

**验证**

- 命令：`swift build && strings .build/debug/utility | grep GATEWAY_RENDER_PROVIDER`
- 期望：命中常量名

**依赖 / 规模**：T1 / S

- [ ] 步骤 1：加 `renderProvider(binary:)` 并接入两处
- [ ] 步骤 2：`swift build`
- [ ] 步骤 3：`strings` 验证

### 任务 3：gateway read_url render tier

**文件**

- 修改：`agent-gateway/src/agent_gateway/services/read/read_service.py:210-375`
- 修改：`agent-gateway/src/agent_gateway/services/mcp/server_rest.py:25-56`
- 修改：`agent-gateway/src/agent_gateway/services/mcp/server_tools.py:700-719`
- 测试：`agent-gateway/tests/test_web_layers.py`

**接口**

- `read_url(url: str, max_chars: int = 0, use_proxy: bool = False, render: bool = False) -> dict`
- `_renderer_spec() -> RendererSpec | None` 读 env `GATEWAY_RENDER_PROVIDER` 与 `config_loader.value("read", {}).get("renderer")`
- `_fetch_rendered(url) -> tuple[str, str]` 执行命令，取最后一行 JSON 的 `html`，交给 `md_article.extract_article`
- `/api/read` 接受 `"render": true`；MCP 工具 handler 仍传 `render=False`

**验收**

- [ ] 本地抓取 `ok` 时不触发渲染
- [ ] local thin/失败 + `use_proxy=true` + `render=true` 时 attempts 依次出现 local/proxy/render
- [ ] 渲染返回空 HTML 记为 `render_failed`，最终 `all_tiers_failed`

**验证**

- 命令：`PYTHONPATH=src .venv/bin/python -m unittest tests.test_web_layers -v`
- 期望：新增 render 用例通过

**依赖 / 规模**：T2 / M

- [ ] 步骤 1：写 mock renderer 测试（`python -c 'print(json...)'` 作为命令）
- [ ] 步骤 2：实现 render tier 与参数
- [ ] 步骤 3：跑 `test_web_layers`

### 任务 4：ReadResult 补解

**文件**

- 修改：`Sources/MCP/MCPClient.swift:25-36`（readMarkdown 增加 `render`）
- 修改：`Sources/MCP/MCPClient.swift:113-127`（ReadResult）
- 测试：`Tests/UtilityTests/RSSDigestOutcomeTests.swift`（解码断言）

**接口**

- `readMarkdown(url:maxChars:useProxy:render:timeout:) async throws -> ReadResult`
- `ReadResult` 新增 `tier: String?`、`warnings: [String]?`、`attempts: [ReadAttempt]?`、`failureKind: String?`、`hint: String?`
- `ReadAttempt { tier, status, errorCode, reason, chars }`

**验收**

- [ ] 缺字段的旧响应仍能解码
- [ ] `thin` 响应能解出 `tier="local"`、`attempts[0].status="thin"`

**验证**

- 命令：`swift test --filter RSSDigestOutcomeTests`
- 期望：PASS

**依赖 / 规模**：T3 / S

- [ ] 步骤 1：加字段与 CodingKeys
- [ ] 步骤 2：加 JSON fixture 解码测试
- [ ] 步骤 3：`swift test`

### 任务 5：RSS 两阶段抓取与失败分类

**文件**

- 修改：`Sources/RSS/RSSDigestService.swift:141-168`（重复条目直接跳过）
- 修改：`Sources/RSS/RSSDigestService.swift:209-265`（失败传递）
- 修改：`Sources/RSS/RSSDigestService.swift:648-719`（fetchPages / 删除 probeStatus）
- 修改：`Sources/RSS/RSSDigestService.swift:562-617`（周刊历史重复跳过）
- 测试：`Tests/UtilityTests/RSSDigestOutcomeTests.swift`

**接口**

- `FetchedPages.failures: [String: FetchFailure]`
- `FetchFailure { errorCode: String; detail: String }`
- `fetchPages` 第一轮 `useProxy:false, render:false`；判定 `needsFallback` 后第二轮 `useProxy:true, render:true`
- `needsFallback` 判据：抓取失败，或 `isThin(page)`（attempts 含 `status=thin`、warnings 含 `short`/`JavaScript`、正文 < 200 字符）
- 失败类型映射：`http_404/410 → filterLinkGone`；`http_401/403/429/login_shell/blocked → filterBlocked`；`network_* → filterNetwork`；`empty_content/thin → failureJsRequired`；其余 `filterFetchFailed`

**验收**

- [ ] 第一轮成功且非 thin 的 URL 只请求一次
- [ ] 第一轮 thin 的 URL 第二轮带 `use_proxy=true, render=true`
- [ ] 第二轮失败写入失败条目，不进已过滤条目

**验证**

- 命令：`swift test --filter RSSDigestOutcomeTests`
- 期望：PASS

**依赖 / 规模**：T4 / L（拆为 5a 抓取、5b 失败分类）

- [ ] 步骤 1：改 `FetchedPages` 与 `fetchPages`
- [ ] 步骤 2：加 `isThin` 与失败分类
- [ ] 步骤 3：重复条目在 prefilter 直接跳过
- [ ] 步骤 4：`swift build && swift test`

### 任务 6：日报新格式渲染与解析

**文件**

- 修改：`Sources/RSS/RSSDigestRender.swift:172-229`（render）
- 修改：`Sources/RSS/RSSDigestRender.swift:85-170`（parseArticles / parseFiltered）
- 修改：`Sources/RSS/RSSDigestService.swift:114-120`（传入 failed）
- 修改：`Sources/RSS/RSSDigestService.swift:724-748`（合并 failed）
- 测试：`Tests/UtilityTests/RSSDigestRenderTests.swift`

**接口**

- 新增 `RSSDigestRender.Failed { title, url, titleTranslation, failure }`
- `render(day:articles:filtered:failed:fetchFailure:) -> String`
- `parseFailed(_:) -> [Failed]`
- 围栏长度：正文中最大连续反引号数 + 1，最小 3

**格式**

```
# RSS 日报 — {day}

---

## [{标题}({翻译})]({url})
> {理由}

```markdown
{正文截取}
```

---

## 已过滤条目

- [{标题}({翻译})]({url})
  > {过滤原因}

---

## 失败条目

- [{标题}({翻译})]({url})
  > {失败类型}
```

**验收**

- [ ] 新格式可 round-trip：文章理由/正文、过滤原因、失败类型都能解析回来
- [ ] 正文含 ``` 时自动使用更长围栏
- [ ] 旧 blockquote 归档仍能解析（legacy summary 保留）

**验证**

- 命令：`swift test --filter RSSDigestRenderTests`
- 期望：全部 PASS

**依赖 / 规模**：T5 / L（拆为 6a 渲染、6b 解析与合并）

- [ ] 步骤 1：实现新 `render`
- [ ] 步骤 2：实现 `parseFailed` 与旧格式兼容
- [ ] 步骤 3：补 round-trip 测试
- [ ] 步骤 4：`swift test`

### 任务 7：l10n 键与生成

**文件**

- 修改：`Sources/Resources/zh-Hans.json`、`Sources/Resources/en.json`
- 生成：`Sources/Core/L10nKeys.swift`（`scripts/gen-l10n.py`）
- 测试：`scripts/gen-l10n.py --check`、`scripts/check-l10n-contract.py`

**新增键**

- `rss.digest_failed_header`：`## 失败条目` / `## Failed items`
- `rss.failure_js_required`：`需要 JavaScript 渲染` / `Requires JavaScript rendering`
- `cli.render_abstract`、`cli.render_url_help`、`cli.render_timeout_help`、`cli.render_max_chars_help`

**验收**

- [ ] 两个语言文件键集合一致
- [ ] `L10nKeys.swift` 由脚本生成，无手改
- [ ] 检查脚本 0 告警

**验证**

- 命令：`python3 scripts/gen-l10n.py && python3 scripts/gen-l10n.py --check && python3 scripts/check-l10n-contract.py`
- 期望：退出码 0

**依赖 / 规模**：T6 / S

- [ ] 步骤 1：改两份 JSON
- [ ] 步骤 2：重新生成
- [ ] 步骤 3：跑两个检查

### 任务 8：两仓死代码/死配置/死架构清理

**文件**

- 待定：按下面候选逐项 `project_impact` 验证后决定

**候选清单**

- utility：`RSSDigestService.probeStatus` / `browserUserAgent`（T5 后无调用方，删）；`L10n.RSS.filterHistorical`（重复条目不输出后无调用方，删）
- gateway：`read_service._dominant_failure` 的未用分支；`markdown/article.py` 的 fallback 日志是否仍需要；`search/web_search.py` 的 facade 函数（`fetch_markdown` 仍被 `websearch` 调用，保留）；`search/engines.fetch()`（用 `project_impact fetch` 确认）
- 配置：`default-config.yaml` 与 `agent-gateway.yaml` 中无消费者的键；`mcp.toolDefaults` 中未登记项
- 架构：知识卡片删除后的残留引用、README/CLAUDE/AGENTS 中的过时描述

**验收**

- [ ] 每个删除项都有 `project_impact` 0 调用方证据
- [ ] `swift build` 与 gateway 测试通过
- [ ] 删除文件移入 `~/.Trash/20261211-dead-code/`

**验证**

- 命令：两仓测试命令 + `swift build`
- 期望：全过

**依赖 / 规模**：T7 / M

- [ ] 步骤 1：候选逐项 `project_impact`
- [ ] 步骤 2：确认无调用方后删除/移废纸篓
- [ ] 步骤 3：两仓构建与测试

### 任务 9：测试与隔离验证

**文件**

- 新建：`scripts/e2e-render-fetch.sh`
- 修改：`Tests/UtilityTests/RSSDigestRenderTests.swift`、`Tests/UtilityTests/RSSDigestOutcomeTests.swift`
- 修改：`agent-gateway/tests/test_web_layers.py`、`agent-gateway/tests/test_read_service.py`

**验收**

- [ ] 本地 JS 测试页经 `utility render` 返回脚本注入内容
- [ ] read_url 的 local→proxy→render 顺序有单测覆盖
- [ ] 新日报格式有 round-trip 与失败区测试
- [ ] 临时 HOME 下不触碰真实配置与归档

**验证**

- 命令：`bash scripts/e2e-render-fetch.sh && bash scripts/run-tests.sh`
- 期望：全过；e2e 退出码 0

**依赖 / 规模**：T8 / M

- [ ] 步骤 1：写本地 JS 测试页与 e2e 脚本
- [ ] 步骤 2：补两仓单测
- [ ] 步骤 3：跑全套

### 任务 10：review、构建与隔离验证

**文件**

- 不新增

**验收**

- [ ] `swift build` 通过
- [ ] `bash scripts/run-tests.sh` 通过（含 l10n 双检查）
- [ ] gateway `ruff check/format` 与 unittest 全过
- [ ] review 无阻塞项
- [ ] 隔离 HOME 启动真实二进制，跑一次 `render` 与 `rss --digest --dry-run`

**验证**

- 命令见上
- 期望：全部退出码 0

**依赖 / 规模**：T9 / M

- [ ] 步骤 1：跑 review
- [ ] 步骤 2：修阻断项
- [ ] 步骤 3：两仓构建与测试
- [ ] 步骤 4：隔离验证并记录证据级别

## 检查点

### 检查点 A（任务 1-3）

- [ ] `utility render` 对本地 JS 页输出 HTML
- [ ] read_url 能按 local→proxy→render 顺序执行
- [ ] 两仓构建通过

### 检查点 B（任务 4-7）

- [ ] RSS 能识别 thin 并触发第二轮
- [ ] 新格式日报 round-trip 通过
- [ ] l10n 检查通过

### 检查点 C（任务 8-10）

- [ ] 死代码清理有证据
- [ ] 全套测试与隔离验证通过

## 未覆盖输入类

| 输入或条件 | 期望行为 | 对应测试任务 |
|---|---|---|
| 渲染命令未配置 | read_url 跳过 render，返回原有失败 | T3 |
| 渲染 HTML 超 2 MB | 截断并标记 truncated | T1 |
| 页面登录壳 | 渲染后仍判定 shell，进失败条目 | T5 |
| 正文含 ``` 围栏 | 用更长围栏包裹 | T6 |
| 旧格式归档 | 可解析，不崩溃 | T6 |
| 同日重跑 | 三段合并去重 | T6 |

## 风险与回滚

| 风险 | 影响 | 缓解 | 回滚 |
|---|---|---|---|
| WKWebView 在 CLI 子进程无法启动 | 组件不可用 | 复用 `WebSearchCommand` 的 NSApplication + 隐藏窗口模式；任务 1 先做最小验证 | `git checkout -- Sources/CLI/UtilityCLI.swift Sources/Render Sources/CLI/RenderCommand.swift`（未提交时） |
| 渲染等待判据不可靠 | 抓到半成品或超时 | 双次文本长度稳定 + 硬超时；失败进失败条目 | 调大 `--timeout` 或回退 `read_url(render:)` 为 false |
| HTML 过大 | 跨进程传输慢/内存高 | 2 MB 截断 | 调低 `--max-chars` |
| 日报格式破坏旧归档 | 同日重跑覆盖旧格式 | 解析兼容旧格式；先备份当天文件再重写 | `cp <archive> <archive>.bak` 后恢复 |
| 两仓 env 名不一致 | render tier 静默不可用 | 两侧常量交叉断言；任务 2 验证 | 改回 env 名并重启 MCP |
| 删除误伤 | 构建失败 | 每项先 `project_impact`；文件移废纸篓 | 从废纸篓恢复 |

## 开放问题

- 无。三个设计分歧已由用户拍板：接 read_url 统一链路、不开放 MCP render 参数、重复条目完全不输出。

## 批准记录

- 状态：已批准（按 `/goal` 直接执行）
- 批准人：用户
- 批准时间：2026-12-11
