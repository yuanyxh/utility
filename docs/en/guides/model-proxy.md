# Model proxy

The model proxy (Token Proxy) is a local reverse proxy between an agent client and upstream model services. It handles model routing, protocol conversion, usage recording, token governance, and controlled request/response rewrites.

## Enable and connect

1. In Settings → Model Proxy (or `config.yaml`), enable the proxy, add providers under Settings → Model Proxy → Upstream AI Services, and set `classifierModel` under Settings → Safety Classifier:

```yaml
modelProxy:
  enabled: true
  port: 0                          # 0 = pick a free port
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

2. Save and confirm Running in the menu bar → Model Proxy. When `port` is `0`, the actual port is recorded in `~/.config/utility/runtime/proxy.json`:

```bash
cat ~/.config/utility/runtime/proxy.json
```

3. Point your client's base URL at the proxy. For an Anthropic-protocol client:

```bash
export ANTHROPIC_BASE_URL=http://127.0.0.1:8613/open/v1
```

`/v1` is the native protocol entry; `/open` is a compatibility alias; `/raw` is a transparent entry (see below).

4. Verify health and usage:

```bash
curl http://127.0.0.1:8613/health
curl 'http://127.0.0.1:8613/usage/summary?days=7'
```

`/health` returns `{"status":"ok"}`; `/usage/summary` returns token and request statistics. The Model Proxy menu also shows today's input/output tokens and request counts.

## Model routing

Routing uses `body.model`:

1. Match a provider's `aliases` (alias → real model) → that provider, upstream model rewritten to the real model
2. Otherwise exact match against a provider's `models` → that provider, upstream model unchanged
3. Otherwise fall back to `providers[0]` with its `models[0]`

Aliases take precedence over model names: when an alias equals a `models` entry, routing uses the alias.

When `modelProxy.strictRouting` is enabled, step 3 no longer applies: the model actually routed after request-policy overrides matching no provider `aliases` or `models` returns a 400 error and is not sent to any upstream; requests answered directly by the local classifier short-circuit are unaffected. Alias and model matches still route in the order above.

An empty `apiKey` passes through the client key; otherwise the key is substituted per protocol (Anthropic uses `x-api-key`, OpenAI uses `Authorization: Bearer`).

In the menu bar → Model Proxy submenu, click a provider to make it the default (moves it to `providers[0]`); the proxy restarts automatically.

## Protocol conversion and entry points

- When the client protocol differs from the provider's `apiFormat`, requests and responses (including SSE streams) are converted in both directions.

  - Upstream HTTP >=400 is passed through unchanged.
  - An OpenAI upstream rejecting function tools combined with a non-none reasoning strength is retried once with the reasoning strength set to none.
- Across protocols, non-text tool result content (such as deferred tool references) is degraded to explanatory text and images map to the target protocol.

  Output limits and thinking settings map to target protocol fields; capabilities without a target equivalent are omitted.

  Message blocks are emitted in their original order and each tool call is immediately followed by its paired tool result to keep the upstream cache prefix stable; `system` role messages inside the message list map to the target protocol instead of being dropped; Responses requests carry a session-stable cache key unless rewrites are skipped or the client already supplies one.
- Supports the `responses` (OpenAI Responses API) protocol: paths map between `v1/responses` and `v1/messages`/`v1/chat/completions`.

  Text, images, tool calls/results, reasoning content, and streaming events are converted both ways; fields without an equivalent (such as stop sequences) are omitted.
- Request paths map by provider protocol: `v1/messages` ↔ `v1/chat/completions`, `v1/completions` → `v1/messages`; `v1/messages/count_tokens` has no OpenAI equivalent and is forwarded unchanged
- Protocol detection prefers the entry path (`/v1/messages*` is Anthropic; `/v1/chat/completions` and `/v1/completions` are OpenAI) and falls back to body heuristics when the path is ambiguous
- `/v1/*`, `/open/*`, and `/raw/*` share one handler. `/raw` skips content rewrites only; routing, protocol conversion, recording, and profiles still apply
- `GET /v1/models` (or `/open/v1/models`) returns all configured provider models; the response schema follows the request protocol headers (Anthropic or OpenAI)

## Content governance

All capabilities are toggleable in Settings → Model Proxy and its subpages:

| Capability | Key | Default | Behavior |
| --- | --- | --- | --- |
| Rule injection | Notes file `MCP/System_Prompts.md` | Active when the file exists | Injects the rule text into every real user message |
| Duplicate tool output dedup | `modelProxy.toolOutputDedup` | On | Byte-identical tool results in a session are replaced from the second copy onward with a short notice; the first is kept |
| Shell output slimming | `modelProxy.outputFilter.enabled` | On | Applies only to shell-like tools (`input` has a string `command`): trims long output head/tail with a marker and losslessly compresses JSON; tune with `maxBytes`, `bypassTools`, `shellTools`, `rules` |
| Response annotation | `modelProxy.responseAnnotationEnabled` | On | Appends one line with rewrite summary and model name to final text replies for direct and protocol-converted Anthropic, OpenAI, and Responses responses, e.g. `your-model \| context 120K \| applied: shell filter / short notice`; shows "no rewrites" when nothing changed; appends today's cost after the model name in the first segment when the model has pricing configured, e.g. `deepseek-flash - 33.51¥ used today`; see [Model pricing](model-pricing.md) |
| Context warning | `modelProxy.contextWarnTokens` | Off | The annotation includes upstream usage context tokens; past this value it appends a suggestion to start a new session |

Rewrite constraints:

- Annotations are appended only to **final text replies**; tool-call turns, errors, `/raw`, and classifier requests skip them; replies that are a single JSON object skip them too so structured output stays valid
- Annotation lines are stripped from assistant messages in later requests (including Responses `input` history) so the model does not echo them
- Shell filter command rules are empty by default; declare them under `modelProxy.outputFilter.rules`:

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

## Safety classifier requests

Safety-classifier requests are identified by adapters in `modelProxy.classifierAdapters`, with a built-in Claude Code adapter by default.

A request must match the adapter's client matchers (`clients`: any `userAgentContains` and all `headerPresent`) and request shape (`request`: non-streaming, no tools, at most two messages by default):

- Matched requests skip all content rewrites (rule injection, output slimming, dedup, note stripping, response annotation); only protocol conversion and recording remain
- Shared local rules are evaluated first: clearly safe read-only actions return an allow verdict locally and clearly dangerous actions return a block verdict with a category, with no upstream request and no token usage.

  Everything else is rewritten into a compact prompt for the upstream model with `modelProxy.classifierModel` (required when the proxy is enabled; empty refuses to start). If the adapter sets `request.rewritePrompt: false`, the client's original request is sent instead.
- If local rules or plugins fail, the original request is forwarded unchanged
- The adapter `request` settings control thinking, sampling temperature, the `max_tokens` floor, and shape checks; `extract` controls action extraction from the transcript; `response` controls verdict parsing, repair, and the one-time retry.

  When an Anthropic reply includes native `thinking` blocks alongside a single `text` block, the verdict is parsed from the `text` block while a severity above threshold inside thinking stays unrepairable.

  When no valid verdict can be obtained, the gateway falls back to a blocking verdict and replaces missing or invalid block categories with the default block category.
- The local response format follows the adapter `apiFormat` (`anthropic` or `openai`)

All adapters share generic rules under `~/.config/utility/classifier/`, which can override or extend the built-in rules and reload automatically.

Enable or disable built-in adapters and add custom ones under Settings → Safety Classifier → Adapters. See [Safety classifier rules](local-classifier.md) for the directory layout, conditions, and adapter fields.

## Usage and logs

- Usage is stored in `~/.config/utility/token_usage.sqlite`, recording model, route reason, input/output tokens, tool name, output preview, and errors
- Proxy logs: `~/.cache/utility/token_proxy-token-proxy-local.log`; service logs: `~/.cache/utility/server-token-proxy-local.log`
- `GET /usage/summary?days=7` and `GET /usage/tools?days=7` provide read-only stats
- The `usage_cost` MCP tool returns daily or lookback-range usage and computed cost per provider and upstream model. Defaults to today and the current system timezone; `days` counts back from the end date, with `0` meaning that day only.

  See [Model pricing](model-pricing.md) for configuration.

## Known limitations

- Claude Code filters `/v1/models` discovery results by `claude` / `anthropic` prefixes, so third-party models may not appear in the `/model` picker; switch by typing `/model <name>` directly
- Cost is computed only from user-configured per-provider-and-model pricing formulas; models without a formula show no cost, and daily cost and formulas are documented in [Model pricing](model-pricing.md)
- Changing `modelProxy.*` requires restarting the model proxy from the menu bar

## Troubleshooting

| Symptom | Cause and fix |
| --- | --- |
| Menu shows Disabled | Ensure `modelProxy.enabled: true` and `providers` is not empty |
| Client gets `ECONNREFUSED` | Confirm the proxy is running and the client base URL uses the right port (`runtime/proxy.json`) |
| Startup fails due to missing classifier model | Set `modelProxy.classifierModel` and save |
| Classifier requests are blocked | Use a `classifierModel` that reliably follows structured verdict output |
| No annotation at the end of a reply | `/raw`, classifier requests, tool-call turns, and single JSON object replies do not get one |
