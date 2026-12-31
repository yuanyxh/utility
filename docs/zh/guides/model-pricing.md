# 模型计费与费用统计

模型代理会记录每次上游请求的 token 用量。本页说明如何按上游提供方与模型配置计费公式，查看按天用量与费用，以及响应尾注如何显示当天已用费用。配置入口在设置 → 模型代理 → **费用计价**，对应 `config.yaml` 的 `modelProxy.pricing`。

## 配置

```yaml
modelProxy:
  pricing:
    currencySymbol: '¥'
    models:
      - provider: your-provider
        model: your-upstream-model
        formula: "(input_tokens * 0.30 + output_tokens * 1.20) / 1000000"
```

| 配置键 | 默认值 | 说明 |
| --- | --- | --- |
| `modelProxy.pricing.currencySymbol` | `¥` | 费用后显示的币种符号，必须恰好为一个字符 |
| `modelProxy.pricing.models` | `[]` | 按提供方与模型配置的计费规则列表 |
| `modelProxy.pricing.models[].provider` | — | 上游提供方名称，对应 `modelProxy.providers[].name` |
| `modelProxy.pricing.models[].model` | — | 发往该提供方的真实模型名（别名解析后的实际模型） |
| `modelProxy.pricing.models[].formula` | — | 单次请求费用的计算公式 |

- 规则键是**提供方 + 别名解析后实际发往上游的模型名**。客户端用别名发起的请求，按实际命中的提供方与上游模型归组与计价；两个提供方使用同名模型时分别计价，别名不会被当作模型名参与计价。
- 升级提示：旧版 `models` 规则若缺少 `provider` 会被忽略（对应提供方与模型记为未计价），需要在每条规则中补充提供方名称。
- 费用使用十进制精确计算，最终展示与汇总按四舍五入保留两位小数（`half-up`）。
- 未配置公式、公式报错或结果为负数的模型记为未计价：响应尾注不显示费用，用量工具会明确标记该模型未计价，不会当作 0 元。
- 币种符号为全局设置，不做汇率换算。

## 公式语法

公式针对**单次请求**计算费用，结果单位就是配置的币种。可用变量与函数如下：

```text
变量:
  input_tokens        记录到的输入 token 数
  output_tokens       输出 token 数
  cache_read_tokens   命中缓存的输入 token 数
  cache_write_tokens  写入缓存的 token 数（不区分缓存时长）

函数:
  min(a, b)          取较小值
  max(a, b)          取较大值
  abs(x)             绝对值
  round(x)           四舍五入取整
  round(x, n)        四舍五入保留 n 位小数
  floor(x) / ceil(x) 向下 / 向上取整
  hour_in('时区')     该请求时间在指定时区的 0–23 小时
  weekday_in('时区')  该请求时间在指定时区的星期，0 表示周一

运算:
  加 减 乘 除 取余、比较、and / or / not、条件表达式
  条件表达式写法: a if 条件 else b
```

示例：按上下文长度分档，超过 12.8 万 token 时整体按较高单价计算。

```text
(input_tokens * (2.00 if input_tokens <= 128000 else 4.80) + output_tokens * 10.00) / 1000000
```

示例：按北京时间区分工作日忙时与空闲时段。

```text
((input_tokens * 2.00 + output_tokens * 8.00) / 1000000) * (1 if (weekday_in('Asia/Shanghai') < 5 and ((hour_in('Asia/Shanghai') >= 9 and hour_in('Asia/Shanghai') < 12) or (hour_in('Asia/Shanghai') >= 14 and hour_in('Asia/Shanghai') < 18))) else 0.5)
```

说明：

- 公式只能使用上表变量、函数和常量，支持算术、比较、逻辑与条件表达式；不支持赋值、下标、属性访问、循环、导入或函数定义。
- 不同接口的输入 token 口径不同：Anthropic 风格的输入计数不包含缓存读取与缓存写入；OpenAI 风格的输入计数包含缓存读取，未缓存输入需写成 `max(input_tokens - cache_read_tokens, 0)`。请按实际提供方的口径写公式。
- 时间函数使用请求时间与指定的 IANA 时区；不内置法定节假日日历。
- 引擎只按用量记录计算，无法识别请求是否走批量、优先级等特殊通道；批量折扣等倍率请按实际通道换算到公式单价中。缓存存储费（按 token·小时）、联网搜索按次费用等不在请求用量中的费用无法由公式推导，需另行统计。

## 主流模型计费公式

以下公式均以“每百万 token 价格”为写法示例，**数字仅为演示结构的示例价格，不代表当前官方价格**，请替换为官方当前单价。`1000000` 即一百万。

### 通用结构

适用于输入、输出、缓存读取、缓存写入分别定价的模型：

```text
(input_tokens * 2.00 + cache_read_tokens * 0.20 + cache_write_tokens * 2.50 + output_tokens * 10.00) / 1000000
```

### OpenAI GPT 系列

缓存读取 token 是输入 token 的子集，需先扣除缓存读取部分；普通与长上下文按示例倍率区分整个请求。

```text
((max(input_tokens - cache_read_tokens, 0) * 2.00 + cache_read_tokens * 0.20 + output_tokens * 10.00) / 1000000) * (2 if input_tokens > 272000 else 1)
```

- 上下文超过阈值时，官方可能对输入与输出使用不同倍率，请分别写进对应项。
- 批量通道通常按标准价五折，若该模型只用于批量请求，把各项单价乘 0.5。

### Anthropic Claude 系列

输入 token 不包含缓存读取与缓存写入；缓存写入 5 分钟有效期约为输入价的 1.25 倍，1 小时有效期约为 2 倍。

```text
(input_tokens * 4.00 + cache_read_tokens * 0.40 + cache_write_tokens * 5.00 + output_tokens * 20.00) / 1000000
```

- 用量记录只保留缓存写入总数，不区分 5 分钟与 1 小时；两者单价不同时请按主要使用的缓存时长填写，或使用加权单价。
- 批量接口通常为标准价五折；Fast 等加速模式按官方倍率调整单价。

### Google Gemini 系列

输入计数包含缓存读取 token，未缓存输入需扣除缓存读取；长上下文整体倍率可按条件表达式处理。

```text
((max(input_tokens - cache_read_tokens, 0) * 2.00 + cache_read_tokens * 0.20 + cache_write_tokens * 2.00 + output_tokens * 10.00) / 1000000) * (2 if input_tokens > 200000 else 1)
```

- 提示词缓存存储费按 token·小时计费，无法从请求用量推导，未计入本公式。
- 联网搜索等工具按次计费，未计入本公式。

### DeepSeek

缓存命中输入、未命中输入与输出分别定价；北京时间工作日 9:00–12:00、14:00–18:00 为忙时，其余时段按空闲价，示例以忙时价与空闲五折表示。

```text
((cache_read_tokens * 0.04 + max(input_tokens - cache_read_tokens, 0) * 2.00 + output_tokens * 8.00) / 1000000) * (1 if (weekday_in('Asia/Shanghai') < 5 and ((hour_in('Asia/Shanghai') >= 9 and hour_in('Asia/Shanghai') < 12) or (hour_in('Asia/Shanghai') >= 14 and hour_in('Asia/Shanghai') < 18))) else 0.5)
```

- 公式按“输入计数包含缓存读取”的接口口径书写；若实际用量接口把缓存命中单独计且输入计数不含缓存，将 max(input_tokens - cache_read_tokens, 0) 改为 input_tokens。
- 不内置法定节假日日历，节假日工作时段会按忙时计算。

### 阿里通义千问（百炼）

按单次请求输入长度整单落档计价；示例分 ≤128K、≤256K、>256K 三档，同时演示缓存命中为输入一折、显式缓存写入为输入 1.25 倍。

```text
((input_tokens * (2.00 if input_tokens <= 128000 else (2.40 if input_tokens <= 256000 else 4.80))) + (cache_read_tokens * (0.20 if input_tokens <= 128000 else (0.24 if input_tokens <= 256000 else 0.48))) + (cache_write_tokens * (2.50 if input_tokens <= 128000 else (3.00 if input_tokens <= 256000 else 6.00))) + (output_tokens * (8.00 if input_tokens <= 128000 else (14.40 if input_tokens <= 256000 else 48.00)))) / 1000000
```

- 批量调用通常为实时推理五折，且与缓存折扣不能同时生效，请按实际计费口径选择单价。
- 错峰折扣按账单时段生效，可用 hour_in 写条件表达式；官方若有额外节假日规则，需要自行调整。

### 字节豆包（火山方舟）

示例为 2.0 系列按输入长度整单分档、缓存命中为输入价的两成；2.1 系列不分档时去掉条件表达式即可。

```text
((max(input_tokens - cache_read_tokens, 0) * (3.20 if input_tokens <= 32000 else (4.80 if input_tokens <= 128000 else 9.60))) + (cache_read_tokens * 1.20) + (output_tokens * 16.00)) / 1000000
```

- 显式缓存按 token·小时收取存储费，无法从请求用量推导，未计入本公式。
- 批量推理通常为在线价五折。

### 月之暗面 Kimi

示例按缓存读取约为输入一折、5 分钟缓存写入按输入价；1 小时缓存写入约为输入价两倍。

```text
(input_tokens * 13.00 + cache_write_tokens * 13.00 + cache_read_tokens * 1.30 + output_tokens * 68.00) / 1000000
```

- 用量记录不区分缓存写入时长；使用 1 小时缓存时，将缓存写入项单价改为输入价的两倍。
- 批量推理通常按六折计价。

### 智谱 GLM

```text
(input_tokens * 8.00 + cache_read_tokens * 2.00 + cache_write_tokens * 8.00 + output_tokens * 28.00) / 1000000
```

- 官方若按 32K 等长度分档，用条件表达式套在对应项上。
- 没有缓存写入费用的模型把 cache_write_tokens 一项删除或写 0。

### MiniMax

示例为输入、缓存读取与输出分别定价；上下文超过 512K 时部分模型整体翻倍。

```text
((max(input_tokens - cache_read_tokens, 0) * 2.10 + cache_read_tokens * 0.42 + output_tokens * 8.40) / 1000000) * (2 if input_tokens > 512000 else 1)
```

- 优先级通道等倍率按官方规则乘到单价上；若该模型只走优先级通道，把各项单价乘对应倍率。

## 按天与回溯区间用量与费用查询

MCP 提供 `usage_cost` 工具，返回所选日期及其可选回溯天数内按提供方与上游模型归组的用量与计算费用：

| 参数 | 默认值 | 说明 |
| --- | --- | --- |
| `date` | 所选时区的今天 | 截止日期，格式 `YYYY-MM-DD` |
| `timezone` | 当前系统时区 | 用于划分日期边界的 IANA 时区名，例如 `Asia/Shanghai` |
| `days` | `0` | 从截止日期往前回溯的天数；`0` 只查询截止日期当天，`1` 查询前一天到截止日期（含首尾，共 2 个自然日）；必须为非负整数 |

返回结果的费用为保留两位小数的字符串，按模型列出用量与费用；没有配置公式的模型标记为未计价且不显示费用，也不计入已计价合计。示例结构：

```json
{
  "days": 0,
  "date": "2026-12-27",
  "startDate": "2026-12-27",
  "endDate": "2026-12-27",
  "timezone": "Asia/Shanghai",
  "currencySymbol": "¥",
  "pricingValid": true,
  "totals": {
    "cost": "33.51",
    "requests": 12,
    "input_tokens": 120000,
    "output_tokens": 4500,
    "cache_read_tokens": 30000,
    "cache_write_tokens": 0,
    "unpriced_requests": 0
  },
  "models": [
    {
      "provider": "your-provider",
      "model": "your-upstream-model",
      "priced": true,
      "cost": "33.51",
      "requests": 12,
      "input_tokens": 120000,
      "output_tokens": 4500,
      "cache_read_tokens": 30000,
      "cache_write_tokens": 0
    }
  ]
}
```

- 时区决定日界线，例如 UTC 时间 16:30 的记录在 `Asia/Shanghai` 归属次日。
- `days` 为 0 时 `startDate` 与 `endDate` 相同；大于 0 时 `startDate` 为截止日期往前数 `days` 天，结果覆盖 `startDate` 到 `endDate` 的全部自然日，例如 `days=29` 覆盖近 30 天。
- 查询受当前账户可读范围限制；无法解析日期、时区，或 `days` 为负数/非整数时返回明确错误。
- 用量为空或尚未产生记录时返回零用量结构，不报错。

## 响应尾注费用

开启响应注记（`modelProxy.responseAnnotationEnabled`）后，代理会在最终文本回复末尾的摘要行追加当前模型的当天费用，例如：

```text
deepseek-flash - 已使用 33.51¥
```

整行示例：

```text
deepseek-flash - 已使用 33.51¥ | 上下文 1.2 万 | 已执行: Bash 过滤
```

- 费用取**系统当前时区当天**、当前上游真实模型已经记录的用量；正在返回的这一轮尚未记录，不计入本次尾注，完成后的下一轮才会体现。
- 当前模型未配置公式、公式无效或当天尚无已记录用量时，不追加费用段。
- 费用按当前提供方与模型分组；尾注首段的模型名使用客户端请求中实际命中的原始模型名（别名或模型名，且请求模型未被策略改写），未命中回退到默认提供方或请求模型被策略改写时显示实际发往上游的模型名。
- 工具调用轮、错误响应、`/raw`、分类器请求以及单个 JSON 对象回复仍然不追加尾注；模型复述的带费用尾注也会在后续请求中被剥离。
