# 模型代理

模型代理（Token Proxy）是一个本地反向代理，位于 Agent 客户端与上游模型服务之间。它负责模型路由、协议转换、用量记录与 token 治理，并可在转发时对请求与响应做可控改写。

## 启用与接入

1. 在设置 → 模型代理（或 `config.yaml`）中开启代理，在 设置 → 模型代理 → 上游 AI 服务 填写上游提供方，并在 设置 → 安全分类器 填写 `classifierModel`：

```yaml
modelProxy:
  enabled: true
  port: 0                          # 0 = 自动选择空闲端口
  classifierModel: 'your-classifier-model'
  providers:
    - name: example
      url: 'https://api.example.com/anthropic'
      apiFormat: anthropic
      apiKey: 'sk-provider-key'
      models:
        - your-model
      aliases:
        example/your-model: your-model
```

2. 保存后从菜单栏「模型代理」确认状态为「运行中」。端口为 `0` 时，实际端口记录在 `~/.config/utility/runtime/proxy.json`：

```bash
cat ~/.config/utility/runtime/proxy.json
```

3. 将客户端的 base URL 指向代理。以 Anthropic 协议客户端为例：

```bash
export ANTHROPIC_BASE_URL=http://127.0.0.1:8613/open/v1
```

`/v1` 是协议原生入口；`/open` 是兼容别名；`/raw` 是透明入口（见下文）。

4. 验证存活与用量：

```bash
curl http://127.0.0.1:8613/health
curl 'http://127.0.0.1:8613/usage/summary?days=7'
```

`/health` 返回 `{"status":"ok"}`；`/usage/summary` 返回 token 与请求统计。菜单栏「模型代理」也会显示今日输入/输出 token 与请求数。

## 模型路由

请求按 `body.model` 决定去往哪个提供方：

1. 命中某个提供方的 `aliases`（别名 → 真实模型名）→ 使用该提供方，并把上游模型改写为真实模型
2. 未命中但精确匹配某个提供方的 `models` → 使用该提供方，上游模型名保持原值
3. 都未匹配 → 回退到 `providers[0]`，上游模型使用其 `models[0]`

别名优先于模型名：别名与某个 `models` 条目同名时按别名路由。

开启 `modelProxy.strictRouting` 后取消第 3 步回退：经请求策略覆盖后实际用于路由的模型未命中任何提供方的 `aliases` 或 `models` 时直接返回 400 错误，请求不会发往任何上游；本地分类器直接裁决返回的请求不受限制。别名与模型命中仍按上述顺序路由。

`apiKey` 为空时透传客户端自带的密钥；否则按提供方协议替换（Anthropic 用 `x-api-key`，OpenAI 用 `Authorization: Bearer`）。

菜单栏「模型代理」子菜单可以点击某个提供方将其切换为默认（移到 `providers[0]`），代理会自动重启。

## 协议转换与入口

- 客户端协议与提供方 `apiFormat` 不一致时自动双向转换请求与响应（含 SSE 流）；上游 HTTP ≥400 原样透传不参与转换，OpenAI 上游因工具调用与推理强度参数不兼容而拒绝时，单次重试并将推理强度降为 none
- 跨协议转换时，工具结果中的非文本内容（如延迟加载工具引用）降级为文本说明，图片按目标协议映射，生成上限与思考配置按目标协议字段转换，目标协议无等价能力的内容在转换中省略；消息块按原顺序输出、工具调用紧跟配对的工具结果以保持上游缓存前缀稳定，消息列表中的 `system` 角色按目标协议映射而不丢弃，发往 Responses 上游的请求携带会话级稳定缓存键（`/raw` 与跳过改写的请求除外，客户端已提供缓存键时保留原值）
- 支持 `responses`（OpenAI Responses API）协议：路径在 `v1/responses` 与 `v1/messages`、`v1/chat/completions` 间互转，文本、图片、工具调用/结果、思考内容与流式事件按协议互转，停止序列等无等价字段省略
- 请求路径按提供方协议映射：`v1/messages` ↔ `v1/chat/completions`，`v1/completions` → `v1/messages`；`v1/messages/count_tokens` 无 OpenAI 等价路径，原样转发
- 协议判据优先取入口路径（`/v1/messages*` 为 Anthropic，`/v1/chat/completions`、`/v1/completions` 为 OpenAI），路径不表明协议时再根据请求体判断
- `/v1/*`、`/open/*`、`/raw/*` 共用同一处理器。`/raw` 只跳过内容改写，路由、协议转换、记录与 profile 照常
- `GET /v1/models`（或 `/open/v1/models`）返回提供方配置的全部模型；响应格式按请求头协议选择（Anthropic 或 OpenAI）

## 内容治理

下列能力按配置开启，均可从设置 → 模型代理及其子页调整：

| 能力 | 配置键 | 默认 | 行为 |
| --- | --- | --- | --- |
| 规则注入 | 备注目录 `MCP/System_Prompts.md` | 文件存在即生效 | 把规则文本注入每一条真实用户消息 |
| 重复工具结果去重 | `modelProxy.toolOutputDedup` | 开启 | 同一会话中内容逐字节相同的工具结果，第二份起替换为短提示，保留第一份 |
| Shell 输出瘦身 | `modelProxy.outputFilter.enabled` | 开启 | 仅对 shell 类工具（`input` 含字符串 `command`）生效：超长输出保留头尾并插入截断标记，JSON 无损压缩；`maxBytes`、`bypassTools`、`shellTools`、`rules` 可细调 |
| 响应注记 | `modelProxy.responseAnnotationEnabled` | 开启 | 在最终文本回复末尾追加一行改写摘要与模型名（直通与协议转换的 Anthropic、OpenAI、Responses 响应均支持），例如 `your-model \| 上下文 120K \| 已执行: shell 过滤 / 短提示`；无改写时显示「无改写」；配置模型计价后在首段模型名后追加当天费用，例如 `deepseek-flash - 已使用 33.51¥`，详见[模型计费](model-pricing.md) |
| 上下文提示 | `modelProxy.contextWarnTokens` | 关闭 | 注记行同时显示从上游 usage 读取的上下文 token 数，超过该值时追加「建议新开会话」 |

内容改写的约束：

- 响应注记只追加在**最终文本回复**，工具调用轮、错误响应、`/raw` 与分类器请求不追加；回复本身是单个 JSON 对象时也不追加，避免破坏结构化输出
- 注记行会在后续请求中从 assistant 消息剥离（含 Responses `input` 历史），避免模型复述导致重复
- Shell 输出瘦身的命令规则默认空，按需在 `modelProxy.outputFilter.rules` 中声明：

```yaml
modelProxy:
  outputFilter:
    rules:
      - command: npm
        subcommand: install
        maxBytes: 2000
        dropLines:
          - '^npm warn'
        keepLines: []
```

## 安全分类器请求

安全分类请求由 `modelProxy.classifierAdapters` 中的适配器识别，默认内置 Claude Code 适配项。请求需同时满足适配器的客户端匹配（`clients` 中任一 `userAgentContains` 命中且 `headerPresent` 全部存在）与请求形态（`request`：默认非流式、无工具、消息数不超过 2）：

- 命中适配器的请求跳过全部内容改写（规则注入、工具输出瘦身、去重、注记剥离与响应注记），只保留协议转换与记录
- 先在本地按共享规则判定：明确安全的只读动作直接返回放行，明确危险的动作直接返回拦截与分类，两者都不请求上游、不消耗 token；其余动作把请求改写为精简提示词后交给上游模型（适配器 `request.rewritePrompt: false` 时跳过精简改写，直接发送原始请求），模型覆盖为 `modelProxy.classifierModel`（启用代理时必填，留空拒绝启动）
- 本地规则或插件出错时原样转发请求，不改变原有行为
- 按适配器 `request` 配置关闭思考、设置采样温度并调整 `max_tokens` 下限；按 `extract` 配置从转录中提取待审动作；按 `response` 配置解析、修复裁决并在需要时重试一次；Anthropic 原生 `thinking` 块与单个 `text` 块并存时从 `text` 块解析裁决，思考内高于阈值的 severity 仍视为不可修复；仍无法得到有效裁决时按保守策略返回拦截裁决；拦截分类缺失或不符合规则时回退默认拦截分类
- 本地响应格式由适配器 `apiFormat`（`anthropic` 或 `openai`）决定

所有适配器共享 `~/.config/utility/classifier/` 下的通用层规则，可覆盖或扩展内置规则并自动热加载；目录结构、判定条件与适配器字段见[安全分类器规则](local-classifier.md)。可在 设置 → 安全分类器 → 适配器 中启停内置项或新增自定义适配器。

## 用量与日志

- 用量记录在 `~/.config/utility/token_usage.sqlite`，按请求记录模型、路由原因、输入/输出 token、工具名、输出预览与错误
- 代理日志位于 `~/.cache/utility/token_proxy-token-proxy-local.log`，服务日志位于 `~/.cache/utility/server-token-proxy-local.log`
- `GET /usage/summary?days=7` 与 `GET /usage/tools?days=7` 提供只读统计
- MCP 工具 `usage_cost` 按天或回溯区间返回各提供方与上游模型的用量与计算费用（默认今天与系统当前时区，`days` 从截止日期往前回溯，`0` 为当天），配置方法见[模型计费](model-pricing.md)

## 已知限制

- Claude Code 会对 `/v1/models` 的发现结果按 `claude` / `anthropic` 前缀过滤，第三方模型可能不在 `/model` 选择器中列出；切换第三方模型时直接输入 `/model <模型名>`
- 费用只按用户配置的提供方与模型计价公式计算；未配置公式的模型不显示费用，按天费用与公式见[模型计费](model-pricing.md)
- 修改 `modelProxy.*` 后需要从菜单栏重启模型代理

## 排查

| 现象 | 原因与处理 |
| --- | --- |
| 菜单显示「未启用」 | 确认 `modelProxy.enabled: true` 与 `providers` 非空 |
| 客户端连接被拒（`ECONNREFUSED`） | 确认代理运行中，且客户端 base URL 使用了正确端口（`runtime/proxy.json`） |
| 启动失败提示缺少分类器模型 | 填写 `modelProxy.classifierModel` 后保存 |
| 分类器请求被拦截 | 确认 `classifierModel` 是能遵守结构化裁决输出的模型 |
| 响应结尾没有注记 | `/raw`、分类器请求、工具调用轮与单个 JSON 对象回复不会追加注记 |
