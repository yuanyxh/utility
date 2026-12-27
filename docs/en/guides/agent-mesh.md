# Workspace collaboration (Agent Mesh)

Agent Mesh lets agents in different workspaces (local or on other machines under the same gateway) collaborate through service cards and messages: sending tasks, replying with results, checking status, and starting the target workspace's agent session when needed.

## Components

- Each workspace maps to a service card (`kind=workspace`) with id, name, status, start command, and heartbeat
- Messages sit in the target service's inbox and are typed `notify`, `task`, `reply`, and `control`
- Card registration, heartbeats, message delivery, and cross-machine forwarding are handled by the `agent-gateway` `/mesh/*` API; Utility owns workspace protocol, inbox watching, and session injection
- Gate: `mcp.enabled: true` and an available gateway; when MCP is off the whole chain is silent

## Enable a workspace protocol

```bash
utility workspace enable --workspace <workspace id> --start-command '/opt/homebrew/bin/claude --continue'
utility workspace disable --workspace <workspace id>
```

- `--start-command` is optional: resolution order is workspace `protocol.startCommand` → global `workspace.agentCli` → none. With no command the workspace stays `offline` and cannot be started remotely
- Clicking a workspace locally always opens a plain shell; the start command only runs when `service_start` creates a session
- Find workspace ids in `~/.config/utility/workspaces.json`, or with `utility workspace list --json`

## Status rules

| Status | Meaning |
| --- | --- |
| `ready` | The main tmux session's foreground process name equals the first token of the start command (e.g. `claude`) |
| `offline` | Heartbeat expired, main session is a plain shell, or no start command is configured |
| `starting` | Start requested, waiting for the agent |
| `busy` / `blocked` | Reported by the agent itself |

Utility refreshes heartbeats every 30 seconds and derives `ready` / `offline` from the rules above.

## Send and inspect messages

```bash
utility workspace status
utility workspace list --json
utility workspace send --to <service id> --kind task --text 'check the new failing tests'
utility workspace inbox --service <service id> --limit 20
```

| Message kind | Behavior |
| --- | --- |
| `notify` | Shows a system notification on the target side |
| `task` | Injects a single-line prompt into the target main session, including an instruction to reply with `service_send(kind=reply)` when done |
| `reply` | Injects into the target main session without a reply instruction (avoids reply loops) |
| `control` | Start request only (written by `service_start`) |

Delivery is best-effort with no retries; failures return an error code immediately (e.g. `target_offline`), and the caller decides whether to resend or call `service_start` first.

## Remote start

- Both `utility workspace send` and the MCP `service_start` tool can write a start request to a target
- On a start request, if the main session foreground is a plain shell, the start command is injected via tmux; otherwise a new main session is created
- If the target agent is not ready, `task` / `reply` messages queue first (up to 10), deliver in order once ready, and are dropped after 15 seconds
- Text injection into an agent TUI happens in two steps: send the text, then two Enter presses, so the TUI does not treat newlines as paste content

## MCP tools

Agents can call:

| Tool | Purpose |
| --- | --- |
| `service_list` | List local and peer service cards |
| `service_register` / `service_deregister` | Register or remove a service card (local sources only) |
| `service_heartbeat` | Refresh heartbeat, optionally report `busy` / `blocked` |
| `service_probe` | Probe liveness |
| `service_send` | Send a message, optionally with `reply_to` |
| `service_inbox` | Read the inbox |
| `service_start` | Ask a startable service to start its agent |

When an agent receives a `MESH TASK` prompt, it replies as instructed via `service_send(kind="reply", reply_to=<message id>)` when done.

## Gateway configuration

Mesh settings live under `server.mesh.*` in `agent-gateway.yaml`:

| Key | Description |
| --- | --- |
| `server.mesh.enabled` | Enable Mesh |
| `server.mesh.gatewayId` | Gateway identifier; a peer's `name` must match it when forwarding |
| `server.mesh.dataDir` | Card and inbox directory; empty uses the gateway default |
| `server.mesh.token` | Cross-machine token; required when `bind` is not loopback |
| `server.mesh.advertiseUrl` | Public URL advertised to peers |
| `server.mesh.heartbeatTtlSeconds` | Heartbeat expiry, default 120 seconds |
| `server.mesh.peers` | Other gateways, each with `name`, `baseUrl`, `token` |

Cross-machine use requires setting `server.mcp.bind` to a reachable address and setting `server.mesh.token`; non-local `/mesh/*`, REST, and MCP requests all require a Bearer token.

## Typical flow

1. In workspace A, the agent calls `service_send(sender="A", recipient="<B service id>", kind="task", payload="...")`
2. If workspace B has no agent running, call `service_start`; Utility starts `claude --continue`
3. The message is injected into B's main session once ready
4. B replies with `service_send(kind="reply", reply_to=<task message id>)`; the reply lands in A's inbox and is injected into A's session

## Notes

- Cards and inboxes use a file directory; expired cards are marked `offline`, not deleted; removal only goes through `deregister` (moves to `.trash`)
- Inbox files are consumed by the receiver; files older than app startup are not re-notified
- When several Utility instances or the CLI write `workspaces.json`, a file lock and protocol-field merge prevent overwrites
- Full protocol fields and HTTP API are in `.claude/docs/architecture/agent-mesh.md`
