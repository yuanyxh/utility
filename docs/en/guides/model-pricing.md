# Model Pricing and Cost Reporting

The model proxy records token usage for every upstream request. This page explains how to configure pricing formulas per upstream provider and model, inspect daily usage and cost, and how the response note shows today's cost.

Configure it under Settings → Model Proxy → **Cost Pricing**, which maps to `modelProxy.pricing` in `config.yaml`.

## Configuration

```yaml
modelProxy:
  pricing:
    currencySymbol: '¥'
    models:
      - provider: your-provider
        model: your-upstream-model
        formula: "(input_tokens * 0.30 + output_tokens * 1.20) / 1000000"
```

| Key | Default | Description |
| --- | --- | --- |
| `modelProxy.pricing.currencySymbol` | `¥` | Currency symbol shown after costs; must be exactly one character |
| `modelProxy.pricing.models` | `[]` | Per-provider-and-model pricing rule list |
| `modelProxy.pricing.models[].provider` | — | Upstream provider name matching `modelProxy.providers[].name` |
| `modelProxy.pricing.models[].model` | — | Actual model name sent to that provider after alias resolution |
| `modelProxy.pricing.models[].formula` | — | Formula that computes the cost of one request |

- The rule key is the **provider plus the actual model sent upstream after alias resolution**. Requests made with a client alias are grouped and priced by the provider and upstream model actually hit; providers sharing the same model name are priced separately; aliases are not used as pricing keys.
- Upgrade note: rules in `models` without `provider` are ignored (the matching provider and model are reported as unpriced); add the provider name to each rule.
- Costs use exact decimal arithmetic; final display and totals are rounded half-up to two decimal places.
- Models without a formula, with a failing formula, or with a negative result are marked unpriced: the response note omits the cost, and the usage tool marks the model as unpriced rather than showing zero.
- The currency symbol is global; there is no currency conversion.

## Formula Syntax

A formula computes the cost of **one request** in the configured currency. Available variables and functions:

```text
Variables:
  input_tokens        recorded input token count
  output_tokens       output token count
  cache_read_tokens   input tokens read from cache
  cache_write_tokens  tokens written to cache (cache durations are not split)

Functions:
  min(a, b)          smaller value
  max(a, b)          larger value
  abs(x)             absolute value
  round(x)           round to the nearest integer
  round(x, n)        round to n decimal places
  floor(x) / ceil(x) floor / ceiling
  hour_in('zone')    request hour (0–23) in the given timezone
  weekday_in('zone') request weekday in the given timezone, 0 = Monday

Operators:
  + - * / %, comparisons, and / or / not, conditional expression
  Conditional form: a if condition else b
```

Example: tier by context length and apply the higher rate to the whole request above 128,000 tokens.

```text
(input_tokens * (2.00 if input_tokens <= 128000 else 4.80) + output_tokens * 10.00) / 1000000
```

Example: weekday peak and off-peak hours in Asia/Shanghai.

```text
((input_tokens * 2.00 + output_tokens * 8.00) / 1000000) * (1 if (weekday_in('Asia/Shanghai') < 5 and ((hour_in('Asia/Shanghai') >= 9 and hour_in('Asia/Shanghai') < 12) or (hour_in('Asia/Shanghai') >= 14 and hour_in('Asia/Shanghai') < 18))) else 0.5)
```

Notes:

- Formulas may use only the variables, functions, and constants above, with arithmetic, comparisons, logic, and conditional expressions; assignment, indexing, attribute access, loops, imports, and function definitions are not supported.
- Input token semantics differ by API: Anthropic-style input excludes cache reads and cache writes; OpenAI-style input includes cache reads, so uncached input is `max(input_tokens - cache_read_tokens, 0)`. Write the formula to match the actual provider semantics.
- Time functions use the request timestamp and the given IANA timezone; there is no built-in public holiday calendar.
- The engine only computes from recorded usage and cannot tell whether a request used a batch or priority channel; fold batch discounts and similar multipliers into the formula rates for the channel in use.

  Costs not present in request usage, such as cache storage per token-hour or per-call web search fees, cannot be derived by the formula and must be tracked separately.

## Mainstream Model Pricing Formulas

The formulas below use "price per million tokens" examples. **The numbers illustrate structure only and are not current official prices**; replace them with official current rates. `1000000` means one million.

### General Structure

For models that price input, output, cache read, and cache write separately:

```text
(input_tokens * 2.00 + cache_read_tokens * 0.20 + cache_write_tokens * 2.50 + output_tokens * 10.00) / 1000000
```

### OpenAI GPT Series

Cached read tokens are a subset of input tokens, so subtract them first; the example applies a whole-request multiplier for regular versus long context.

```text
((max(input_tokens - cache_read_tokens, 0) * 2.00 + cache_read_tokens * 0.20 + output_tokens * 10.00) / 1000000) * (2 if input_tokens > 272000 else 1)
```

- Above the context threshold, official pricing may use different input and output multipliers; put each into its corresponding term.
- The batch channel is usually half of standard price; if the model is only used for batch requests, multiply each rate by 0.5.

### Anthropic Claude Series

Input tokens exclude cache reads and cache writes; a 5-minute cache write costs about 1.25 times input, and a 1-hour cache write about 2 times.

```text
(input_tokens * 4.00 + cache_read_tokens * 0.40 + cache_write_tokens * 5.00 + output_tokens * 20.00) / 1000000
```

- Usage records keep only the total cache write count and do not split 5-minute and 1-hour durations; when the rates differ, use the duration you mainly use or a weighted rate.
- Batch requests are usually half of standard price; Fast and similar modes adjust rates by the official multiplier.

### Google Gemini Series

Input counts include cached read tokens, so subtract them for uncached input; apply whole-context multipliers with a conditional expression.

```text
((max(input_tokens - cache_read_tokens, 0) * 2.00 + cache_read_tokens * 0.20 + cache_write_tokens * 2.00 + output_tokens * 10.00) / 1000000) * (2 if input_tokens > 200000 else 1)
```

- Prompt cache storage is billed per token-hour and cannot be derived from request usage; it is not included here.
- Per-call tool fees such as web grounding are not included here.

### DeepSeek

Cached hit input, missed input, and output are priced separately. Weekday 9:00–12:00 and 14:00–18:00 in Asia/Shanghai are peak hours; the example applies peak rates and half-price off-peak rates.

```text
((cache_read_tokens * 0.04 + max(input_tokens - cache_read_tokens, 0) * 2.00 + output_tokens * 8.00) / 1000000) * (1 if (weekday_in('Asia/Shanghai') < 5 and ((hour_in('Asia/Shanghai') >= 9 and hour_in('Asia/Shanghai') < 12) or (hour_in('Asia/Shanghai') >= 14 and hour_in('Asia/Shanghai') < 18))) else 0.5)
```

- The formula assumes an API where input counts include cache reads; if the actual usage API reports cache hits separately and input excludes them, replace max(input_tokens - cache_read_tokens, 0) with input_tokens.
- There is no built-in public holiday calendar, so weekday holiday hours are calculated at peak rates.

### Alibaba Qwen (Model Studio)

The whole request is priced by the input-length tier; the example has ≤128K, ≤256K, and >256K tiers, with cache reads at one tenth of input and explicit cache writes at 1.25 times input.

```text
((input_tokens * (2.00 if input_tokens <= 128000 else (2.40 if input_tokens <= 256000 else 4.80))) + (cache_read_tokens * (0.20 if input_tokens <= 128000 else (0.24 if input_tokens <= 256000 else 0.48))) + (cache_write_tokens * (2.50 if input_tokens <= 128000 else (3.00 if input_tokens <= 256000 else 6.00))) + (output_tokens * (8.00 if input_tokens <= 128000 else (14.40 if input_tokens <= 256000 else 48.00)))) / 1000000
```

- Batch calls are usually half of real-time price and do not stack with cache discounts; choose rates according to the actual billing rule.
- Off-peak discounts follow the billing period and can be written with hour_in; adjust manually if official rules have extra holiday rules.

### ByteDance Doubao (Volcano Ark)

The example uses whole-request input-length tiers for the 2.0 series and a cache hit rate of one fifth of input; drop the conditional expression for 2.1 series without tiers.

```text
((max(input_tokens - cache_read_tokens, 0) * (3.20 if input_tokens <= 32000 else (4.80 if input_tokens <= 128000 else 9.60))) + (cache_read_tokens * 1.20) + (output_tokens * 16.00)) / 1000000
```

- Explicit cache storage is billed per token-hour and cannot be derived from request usage; it is not included here.
- Batch inference is usually half of online price.

### Moonshot Kimi

The example uses cache reads at about one tenth of input and 5-minute cache writes at input price; 1-hour cache writes are about twice input.

```text
(input_tokens * 13.00 + cache_write_tokens * 13.00 + cache_read_tokens * 1.30 + output_tokens * 68.00) / 1000000
```

- Usage records do not split cache write durations; when using 1-hour caching, set the cache write rate to twice input.
- Batch inference is usually billed at 60% of standard price.

### Zhipu GLM

```text
(input_tokens * 8.00 + cache_read_tokens * 2.00 + cache_write_tokens * 8.00 + output_tokens * 28.00) / 1000000
```

- If official pricing uses 32K or other length tiers, wrap the corresponding terms in conditional expressions.
- For models without a cache write fee, remove the cache_write_tokens term or set it to 0.

### MiniMax

The example prices input, cache read, and output separately; some models double rates above a 512K context.

```text
((max(input_tokens - cache_read_tokens, 0) * 2.10 + cache_read_tokens * 0.42 + output_tokens * 8.40) / 1000000) * (2 if input_tokens > 512000 else 1)
```

- Multiply rates by official channel multipliers such as priority; if the model only uses the priority channel, multiply each rate accordingly.

## Daily and Lookback Usage and Cost Query

The MCP server provides the `usage_cost` tool, which returns usage and computed cost for the selected end date and an optional lookback range, grouped by provider and upstream model:

| Argument | Default | Description |
| --- | --- | --- |
| `date` | Today in the selected timezone | End date in `YYYY-MM-DD` format |
| `timezone` | Current system timezone | IANA timezone name used for day boundaries, e.g. `Asia/Shanghai` |
| `days` | `0` | Number of days to count back from the end date; `0` queries only the end date, `1` queries the previous day through the end date inclusive (2 calendar days); must be a non-negative integer |

Costs in the result are strings rounded to two decimals, with usage listed per model; models without a formula are marked unpriced and excluded from the priced total. Example structure:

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

- The timezone determines the day boundary; for example, a record at 16:30 UTC belongs to the next day in `Asia/Shanghai`.
- With `days` at 0, `startDate` equals `endDate`; with a larger value, `startDate` is the end date minus `days` days and the result covers every calendar day from `startDate` through `endDate`, e.g. `days=29` covers the last 30 days.
- Queries are limited to the current account's readable scope; invalid dates, timezones, or a negative/non-integer `days` return a clear error.
- Empty usage or missing records return a zero-usage structure without an error.

## Response Note Cost

When response annotation (`modelProxy.responseAnnotationEnabled`) is enabled, the proxy displays the current model's cost for today after the model name in the summary line appended to final text replies, for example:

```text
deepseek-flash - 33.51¥ used today
```

Full line example:

```text
deepseek-flash - 33.51¥ used today | 12K context | applied: bash filter
```

- The cost covers **today in the system timezone** for usage already recorded for the actual upstream model; the response currently being returned has not been recorded yet and is excluded from this note, appearing on the next turn.
- The cost segment is omitted when the current model has no formula, an invalid formula, or no recorded usage today.
- Cost is grouped by the current provider and model; the model name in the note uses the originally requested model that matched (alias or model name, with no policy rewrite), falling back to the actual upstream model name when the request fell back to the default provider or the request model was rewritten by a policy.
- Tool-call turns, error responses, `/raw`, classifier requests, and single JSON object replies still receive no note; echoes of notes with a cost segment are stripped from later requests.
