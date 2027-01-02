# Sandbox

## 本次运行（2026-11-09 至 11-10）

- Level: virtual-machine。
- Reason: utility 的配置与数据全部由 `homeDirectoryForCurrentUser` 派生，不读 `HOME`；进程级隔离无法覆盖首启向导与真实导入。
- Isolated: 操作系统、用户数据、端口（8613 / 9001）、凭据、Qdrant 向量库。
- Tool: Lume（`cua.ai/lume/install.sh`），安装到 `~/.local/bin`，不需要 sudo。
- 导出端: 用户在本机完成导出，归档 ZIP 作为输入传入 VM。

### 工具安装副作用

| 项 | 默认行为 | 本计划处理 |
|---|---|---|
| LaunchAgent `com.trycua.lume_daemon` | 登录时运行 lume daemon | 安装时加 `--no-background-service` |
| Telemetry | 默认开启，可用 `lume config telemetry disable` | 安装后立即关闭 |
| Shell 配置 | 只打印 PATH 提示，不写 rc | 无需回滚 |
| 安装目录 | `~/.local/bin/lume`、`~/.local/share/lume` | 验证后按需保留或移废纸篓 |

### 创建物

| 对象 | 内容 | 预计占用 |
|---|---|---|
| VM `utility-sandbox` | macOS Tahoe 预设，用于导入验证 | 约 50 GB |
| SSH 传输 | 主机 `scp` 传入 `Utility.app` 与归档 ZIP | 无持久占用 |

实际 VM 用户为 `demo-user`，密码由用户手动设置；VM 内已启用 Remote Login，宿主用 `expect` 走密码认证。

### 输入

- `Utility.app`：本机打包产物。
- 归档 ZIP：`/Users/<user>/Downloads/Utility-1.1.109-20261109-2151.zip`，由用户在本机导出。
- 用户显式要求保留生产密钥（`includesSecrets: true`），理由是导入后需要真实 LLM 才能跑通。
- 风险缓解：VM 一次性、验证后立即删除；VM 内不登录账号、不装其他软件；密钥只存在于 VM 磁盘。
- VM 内路径与主机不同，导入时正好验证「目标路径缺失 → 改选新路径」分支。

### 网络

- VM 走 Lume 默认共享网络（`192.168.64.11`）。
- VM 内需代理才能访问 Homebrew / HuggingFace：传入 Clash Verge 与宿主配置，系统代理 `127.0.0.1:7897`。
- 导入与向导检测不依赖 LLM，VM 内不发起 LLM 调用。

### 步骤

1. 下载并审计 `lume/install.sh`，以 `--no-background-service` 安装，关闭 telemetry。
2. `lume create utility-sandbox --ipsw latest --unattended tahoe`。
3. 用户在本机导出 ZIP，提供路径。
4. 主机通过 `scp` 传入 `Utility.app` 与 ZIP（HTTP 服务方案被权限策略否决，改用 SSH）。
5. VM 内启动 app，首启向导选择 ZIP，按提示改选外部目录到 VM 内路径。
6. 记录备份目录、表行数、外部文件数，复跑 `setup-check` 与 `archive-check --roundtrip`。

### 校验

- 导入后 `~/.config/utility.backup-<时间戳>` 存在且含 config 与 data。
- 归档内各 SQLite 关键表行数与 VM 内导入结果一致。
- 外部文件数与 manifest 记录一致。
- `setup-check` 七项无新增 missing。

### 拆除与残留检查

- `lume stop` + `lume delete utility-sandbox`，确认 `lume ls` 为空。
- 删除 `/tmp` 下安装脚本、审计文件与 expect 脚本。
- 检查 `~/Library/LaunchAgents` 无 lume 相关项、无残留进程。
- Lume 本体保留（2026-11-10 用户决定），如需移除：`~/.local/bin/lume`、`~/.local/share/lume`、`~/.lume` 移入废纸篓。

### 限制

- VM 内的 GUI 交互（向导点击、路径选择）需人工完成或截图确认；Claude 通过 `lume ssh` 驱动 CLI 部分。
- 辅助功能与屏幕录制权限在 VM 内同样需要人工授权。
- 首次 IPSW 下载约 10 到 20 GB，耗时取决于网络。

## 运行记录

- 2026-11-09：计划调整为「本机导出 + 单 VM 导入」，等待确认，尚未创建任何环境。
- 2026-11-09：Lume 0.7.0 安装（`--no-background-service`，telemetry 已关）；VM `utility-sandbox` 创建完成，用户手动走过 Setup Assistant 并开启 Remote Login；Clash Verge 与宿主配置传入 VM，系统代理可用。
- 2026-11-10：用户本机导出 `Utility-1.1.109-20261109-2151.zip`（含密钥），经 `scp` 传入 VM。
- 导入验证（L3）：`~/.config/utility.backup-<时间戳>` 生成，各 SQLite 关键表行数与归档一致，external notes 1655 个文件一致。
- 本轮暴露并修复的向导缺陷：安装页内容被裁剪且日志区过大/贴边、选目录后冲突状态不刷新、模型缺失时「下一步」可点、日志区空置、Homebrew 卡住无后续指引、嵌入模型下载无外部超时、`mcp.qdrantPath` 缺失不检测。修复见于 1.2.4 至 1.2.7。
- 2026-11-10 拆除：`lume delete utility-sandbox --force` 成功，`lume ls` 为空；无 LaunchAgent、无残留进程；`/tmp` 无安装或审计文件。用户选择保留 Lume（21M，无守护进程、telemetry 关闭），供后续端到端测试复用。

## 2026-11-12 MCP progress 端到端

- Level: virtual-machine，复用既有 `utility-env`（内含 Utility.app、mcp-venv 3.12.16、agent-gateway wheel 0.1.0）。
- 被测代码：宿主 `src` 的 3 个改动文件覆盖到 VM `~/gateway-src/src`，以 `PYTHONPATH` 指向源码启动 server（9001）。
- 网络：VM 系统代理 `127.0.0.1:7897` 未运行，server 以 `no_proxy=*` 直连；仅测试环境，不代表宿主配置。
- 结论：`json_response=True` 时服务端 on_progress 已触发但客户端收不到（SDK 无 SSE sink）；改 `json_response=False` 后 progress 1/2/3 单调、total 一致。
- 稳定性：顺序 5 次、同 session 并发 3 次全部通过，无 `-32000`、无断连。
- 脚本：`/tmp/lume-e2e/e2e_progress.py`（宿主临时目录，验证后清理）。
- 残留：VM 内 `~/gateway-src/src` 为新源码，旧版在 `agent_gateway.bak`；VM 已停止。
- 未覆盖：真实 Claude Code UI 渲染（客户端用官方 SDK 2.3.0）。

## 2026-11-16 审查后续计划端到端

- Level: virtual-machine，优先复用 `utility-env`；本轮不创建新 VM。
- 被测：计划 `.agent/plans/archive/2026-11-16-review-followups/` 的 T1-T4 与 T3b（gateway），T5-T7（utility）。
- 分两轮：先验 gateway（源码进 VM，`PYTHONPATH` 启动 9001），再验 utility（打包 app 进 VM）。

### 隔离对象

| 对象 | 处理 |
|---|---|
| 数据 | VM 内合成 `memory_graph.sqlite`，禁止复制宿主生产库 |
| 端口 | 只用 VM 内 8613 / 9001，宿主端口不监听 |
| 凭据 | 不注入任何生产密钥；LLM 相关路径用本地桩 |
| Qdrant | VM 内独立目录，不复用宿主 `~/.config/utility/data` |
| 网络 | 默认拒绝；仅模型下载与本地回环按需放行 |

### 合成数据规格

- 节点 300 条，`content_hash` 含 2 组重复。
- 边 1,000 条：结构边 6 类各 50 条，事实边 700 条，谓词覆盖中英文各 50 种。
- `metadata.importance` 在 70% 节点上缺失，验证回填口径。

### 步骤

1. 启动 `utility-env`，确认 SSH 可用。
2. 用 `git archive` 打包 gateway 工作区，`scp` 解压到 `~/gateway-src`。
3. VM 内生成合成库，跑 `memory_edges_v4.py --dry-run` 与 `--apply`。
4. 启动 server（`PYTHONPATH=src`，9001），调用 `/health`、`project_lookup`、`recall`。
5. 制造 Qdrant 锁占用，观察热层退避日志与重试次数。
6. 重建图库，统计 `external` 分类与未解析率。
7. 打包 utility 1.2.15，传入 VM，验证 `config --migrate` 与 `graph --sync`。
8. 记录命令、日志、退出码与统计值。

### 校验

- 迁移后 `distinct type` ≤ 8，事实边 `predicate` 与原 `type` 一一对应。
- 退避日志出现 0.5 / 1 / 2 s 三次尝试，进程未退出。
- `project_lookup ConfigManager` 命中，`external` 占比有数值。
- `config --migrate --dry-run` 输出 18 键与 2 处浮点。

### 拆除与残留

- `lume stop utility-env`；不删除 VM（复用资产）。
- 删除 VM 内 `~/gateway-src` 与合成库，保留旧版备份目录。
- 主机侧清理 `/tmp/lume-e2e-*`，检查无 lume 进程与 LaunchAgent。

### 限制

- 真实 Claude Code UI 渲染不验证。
- 热层初始化依赖 VM 内嵌入模型；模型缺失时只验证退避与错误日志，不验证成功路径。

### 运行记录（2026-11-16）

- 复用 `utility-env`（用户 `lume`，IP 192.168.64.14），VM 内无 pytest，改用 unittest。
- 迁移：脱敏库 101,926 条边，`facts=48600 structural=53326`，迁移后 `distinct type=6`、`user_version=4`，importance 回填 5,816。
- external 分类：9,090 external / 2,688 no_binding；`project_lookup merge_fact` 命中。
- 热层退避：0.52 s / 1.03 s 两次间隔，失败日志含 `qdrant_path`；真实锁竞争未复现。
- 工具清单 15 个，四个历史工具已消失。
- 发现并修复：`utility graph --sync --dir` 与顶层 `--dir` 冲突，改 `--root` 后重打包 1.2.17。
- 宿主单测 834 通过；VM 内 2 项网络/端口检查失败，属环境限制。
- 清理：VM 内产物移入 `~/.Trash`，VM 已停；`gateway-src` 旧版保留。

## 2026-11-18 graph 日志落项目目录

- Level: process。`lume` 已不在 PATH，VM 级不可用；被测对象是 stdin/stdout 常驻进程，不监听端口、不联网、无凭据，VM 级不必要。
- 被测：`log_utils.setup_logging` 加 `path` 参数、`indexer` 按 root 解析日志路径、`_log()` 补 `ts`、CLI 按 `--root` 写项目目录。

### 隔离对象

| 对象 | 处理 |
|---|---|
| 数据 | 临时 git 仓库 A/B，各 3 个合成 `.py` 文件，不碰真实项目目录 |
| cache | `GATEWAY_CACHE` 指向临时目录，禁止写 `~/.cache/utility` |
| 项目状态 | 临时根下的 `.agent-gateway/` |
| 网络 | 全程不联网 |
| 凭据 | 不注入任何密钥 |

### 步骤

1. 改 `log_utils.py`、`indexer.py` 四处。
2. 建临时仓库 A/B，各写 3 个互相引用的 `.py`。
3. 用 stdin 驱动 indexer 分别索引 A/B，检查日志落位与内容互不交叉。
4. 检查每行含 `ts`，且 `ts` 可解析。
5. CLI 验证 `graph index --root` 写项目目录。
6. 用 `GATEWAY_LOG_MAX_SIZE` 调小上限，验证 `.1` 出现且时间序单调。
7. 拆除临时目录，检查无残留。

### 校验

- `<tmp>/A/.agent-gateway/graph.log` 存在，每行含可解析 `ts`。
- B 的日志不含 A 的项目路径，反之亦然。
- 临时 cache 目录下无 `graph.log`。
- CLI 执行后 A 的日志行数增长。
- 小上限下出现 `.1`，`rotation_order.monotonic=true`。

### 限制

- 不验证 GUI 侧 `GraphIndexerClient` 的缓冲与重启逻辑。
- 不验证真实 Swift 侧的并发多项目索引，只用两个独立进程模拟。

### 运行记录（2026-11-18）

首轮失败：日志仍写 cache。根因是 `analysis.py:13` 也创建 `"graph"` logger，它在 `indexer.py` 之前被 import，`setup_logging` 的 `if root.handlers: return root` 把后设的路径吞掉。抽出 `logging_setup.py` 作为唯一起点后通过。

| 项 | 结果 |
|---|---|
| E1 落位 | projA/projB 各自 `.agent-gateway/graph.log` 698 B，cache 目录为空 |
| E2 隔离 | 两文件互不含对方项目路径（0/0），每行 `ts` 可解析且单调 |
| E3 CLI | `--root` 下 `log_file` 指向项目；无 root 返回 `None` 回退 cache；`graph index` 走 `project_scan.sync`，本就不写 index 日志 |
| E4 轮转 | `GATEWAY_LOG_MAX_SIZE=600` 下产生 `.1/.2/.3`，`ts` 严格递增（`.3`→`.2`→`.1`→base） |
| 单测 | 844 tests OK |
| 生产隔离 | `~/.cache/utility/graph.log` mtime 保持 21:55 未变 |

- 部署（2026-11-18 22:53）：用户完成部署，安装副本与源码一致，旧 indexer 句柄释放；新进程 85459 启动后日志落 `<repo>/.agent-gateway/graph.log`，6 行全部含 `ts`。
- 迁移：5 个旧日志（`~/.cache/utility/graph.log{,.1,.2,.3}`、`~/.cache/agent-gateway/graph.log`）移入废纸篓，cache 目录已无 graph.log。
- 残留：`/tmp` 已无沙箱目录；`~/.Trash` 受 TCC 保护（`Operation not permitted`），`mv` 返回成功但无法读取确认落位。

## 2026-11-20 1.2.35 部署后隔离验证（计划）

- Level: process。`~/.local/bin/lume` 可用但 VM 均 stopped；被测为 CLI 与 gateway 常驻进程，不涉 GUI，临时 HOME + 临时项目 + 临时端口足够，省去 VM 开机与 SSH。出现 GUI 项再升级 virtual-machine 复用 `utility-env`。
- 被测：已部署 `/Applications/Utility.app`（1.2.35）与其 `~/.config/utility/mcp-venv` wheel（已确认含 `core/trace_context.py`）。
- 变更边界：`2a4be85` Watcher 白名单、`be1a30c` 预热移除、`441b639` notice 移除、`76190cd` 仅文档；gateway `f63702e` trace_id。

### 隔离对象

| 对象 | 处理 |
|---|---|
| 数据 | 临时 HOME（`HOME` + `CFFIXED_USER_HOME`）+ 临时项目；生产 `~/.config/utility` 只取 mtime/size 快照 |
| venv | `cp -cR` 克隆生产 `mcp-venv` 到临时 HOME，避免向生产写 `__pycache__` |
| 端口 | MCP 19003；shell 继承的 `MCP_PORT=9001` 必须覆盖；生产 9001 / 8613 不触达 |
| 网络 | 仅 loopback；trace E2E 用 fake upstream 与 ephemeral 端口，无外联 |
| 凭据 | 不注入任何 key，provider `apiKey` 为空 |
| cache | `GATEWAY_CACHE` / `QDRANT_PATH` / `GATEWAY_HOME` 全指临时目录 |

### 用例

- A1 CLI 面：deployed `--help` 无 notice；`utility notice` 返回非 0。
- A2 归档：隔离 HOME 下 `archive-check --roundtrip` 通过，归档范围不再含 notices。
- A3 Watcher：临时项目首扫断言 4 符号 / 2 边；新增 `gamma.swift`、`sub/delta.swift`、`notes.txt`、`image.png` 与目录事件，断言仅支持的源码入库、日志无 no-parser 报错；删除文件断言节点移除。
- A4 预热：隔离 config `mcp.port=19003` + 本地记录桩；`utility -a` 全程断言 0 次 `/api/project/notes/prewarm`。
- A5 Gateway trace：以生产 venv python 跑 `agent-gateway/tests/eval/trace_id/2026-11-20/run.sh`，断言 `RESULT PASS`、`X-Trace-Id`、`mcp.ids.join` 相等。

### 校验

- 生产 `token_usage.sqlite` mtime/size 不变；9001/8613 仍为原 PID 27487/27488；生产 debug.log 不新增本次记录。
- 临时目录与子进程清理；19003 等端口无监听。

### 限制

- 不验 GUI 面板与系统通知（notice 移除后的菜单/通知行为）。
- trace 使用真实 socket 但 fake upstream，不代表真实上游链路。

### 运行记录（2026-11-20）

- 被测：`/Applications/Utility.app` 1.2.35（deployed binary）+ 克隆自生产 `mcp-venv` 的临时 venv；临时 HOME `/tmp/utility-e2e.*`。
- A1：`--help` 无 notice；`utility notice` exit 64。A2：`archive-check --roundtrip` exit 0。
- A3：首扫 4 符号 / 2 边；新增 `gamma.swift`、`sub/delta.swift`、`notes.txt`、`image.png`、`emptydir/` 后仅 2 个源码入库（`Scan result: 2 updated, 0 deleted`），txt/png 未入图，`graph.log` 无 no-parser/unsupported；删除 `alpha.swift` 后 1 符号移除（`remove_file`）。graph ops：`index_file×2`、`remove_file×1`。
- A4：19003 记录桩全程 0 请求；二进制 `notes/prewarm` 字符串 0 次。
- A5：生产 venv python 跑 trace E2E（E2E_MCP_PORT=19004）`RESULT PASS`，代理 JSON/SSE/413 均带 `X-Trace-Id`，`mcp.ids.join` 两侧相等；已部署 wheel 含 `core/trace_context.py`。
- 隔离：生产 token_usage mtime 变化来自运行中 App 的正常流量；生产 PIDs 27487/27488 未变，生产 debug.log 无临时路径（0 次）。临时目录已移入废纸篓，19003/19004 无监听、无残留进程。
- 未覆盖：GUI 菜单/系统通知；notice 移除后的真实通知行为。

## 2026-11-20 recall 分层端到端

- Level: virtual-machine（L3）。复用 `utility-env`，真实记忆副本：Qdrant 140M（热层 `mem0_jinazh768` + 冷层）、图库 128M（5774 神经元 / 18884 突触）、notes 274M、reranker 模型 293M。端口 19001 基线（master `f63702e`）/ 19002 正式版；宿主经 SSH 隧道访问 19002。
- 数据隔离：`~/recall-ab/data` 给基线，`~/recall-ab/data-exp` + `exp-home` 给正式版（embedded Qdrant 不能双开同一目录）；`GATEWAY_CACHE` 分开；LLM key 清空，`AI_API_KEY=sk-dummy` 仅供 mem0 初始化。
- 环境缺陷与修复：首轮两台服务都缺 `GATEWAY_USER_ID`，`dense_hot` 报 `Invalid user_id`（server.log 1017/916 次），hot 行实际来自 SemanticArm。补 `GATEWAY_USER_ID=demo-user` 后同一查询 `dense_hot raw=80 kept=17`、top1 命中「记忆神经单元」。**后续 VM 检索测试必须带该 env。**
- A/B（249 条 gold，补齐 `GATEWAY_USER_ID` 后）：anchors precision 8.9% vs 6.7%，入口覆盖 35.7% vs 32.9%（anchors 非空子集 10.0% vs 7.5%、入口覆盖 39.8% vs 36.7%），基线已命中 82 条零丢失，p50 3316ms vs 3978ms；28 条空 anchors 全部有 candidates（基线同批平均 5.43 条、仅 1 条命中）；基线 trace 63.6% 返回行为 rerank 判负后复活。
- 两轮独立审查：首轮 8 条发现，修复 project_notes 结果丢失、project_lookup 状态波及、candidates 绕过 max_chars、trace 与返回 status 不一致；复审发现 candidates 跨尺度排序挤掉 rerank_rejected，改为来源优先级（rerank_rejected > below_floor > filter_miss）。898→901 单测、ruff 全过。
- 真实长任务（3 个独立 agent，非模拟）：①短查询 rerank 评估，判负行约 60% 实际相关，推荐「判定与排序分离」，词面救援精度 0.837/召回 0.947；②治理离线增量落盘方案（run.json + batches.jsonl + 断点键）；③SwiftPM 依赖审计方案（check-deps.py，OSV SwiftURL）。
- 残留：VM 仍在运行，`~/recall-ab` 与报告（report-full/report-formal/report-final.json）保留待复查；宿主 `/tmp/recall-ab`、SSH 隧道进程待清理。生产代码未部署 wheel。

## 2026-11-21 短查询词面救援

- Level: virtual-machine（L3）。同一 VM、同一真实副本；19001 基线 `src-base`，19002 正式版 `src-formal`（含救援）。仅 19002 经宿主隧道。
- 环境坑：VM shell 带 `http_proxy=127.0.0.1:7897`（代理未运行），VM 内跑 `eval.py` 的 urllib 全部 `Connection refused`；必须加 `NO_PROXY=127.0.0.1,localhost no_proxy=127.0.0.1,localhost`。宿主侧跑无此问题。
- 短查询/不存在集（`short_eval.py`）：12/12 短查询 anchors 非空（5~6 条相关）；20 条不存在查询 11 empty、8 candidates_only、1 条 `ok` 是库内真实收录的自引用记录（`zzz-nonexistent-abc`），无词面误报。
- 249 条 gold（`report-tight.json`）：anchors precision 8.9% vs 6.7%，入口覆盖 35.7% vs 32.9%，exp_empty 28，p50 3318ms vs 3909ms。与宽松救援版 `report-rescue.json` 逐条对比：仅 2 条 exp_ids 变化（各多 1 条无关 anchor），相关命中与入口覆盖零丢失。
- 复审后修：CJK bigram 被当词数导致 ≤2 词中文救援失效 → 门限改按空白分词、覆盖率允许缺 1 个词（75% 在 N=3 不可达）；补有效负例（停用词、词边界、CJK 跨词 bigram、boost 混排）与 `rerank_rescued` 契约/trace 断言。912 单测、ruff 全过。
- 清理：19001/19002 已停、宿主 SSH 隧道已关闭；VM 保持运行，`~/recall-ab/eval/report-tight.json`、`tight.log` 与真实副本保留待复查。
- 部署（2026-11-21 23:20/23:27）：`/Applications/Utility.app` 的 wheel 含救援代码，venv 的 `pipeline.py` 与源仓逐字一致，MCP PID 30916 已重启。

## 2026-12-15 质量评分 RSS 隔离模拟

- Level: process。临时 HOME（`HOME` + `CFFIXED_USER_HOME`）+ 临时配置/输出/data.sqlite；生产 `~/.config/utility` 只取 mtime/size 快照。
- Gateway：以源码起局部 REST 桩（仅 `server_rest.REST_ROUTES`），端口 19015，LLM 为确定性 fake；不注入生产 key，不复制生产配置。
- 订阅：Simon Willison、Julia Evans、Cloudflare Blog、React Status（4 个公开源）；网络仅访问公开 feed/文章与 loopback（`NO_PROXY=127.0.0.1,localhost`）。
- 运行：`HOME=<tmp> .build/debug/utility rss --digest --fetch --date 2026-12-15`，exit 0；fetch 74 条新增（4/4 成功），unread 窗口 45，candidates 45；2 条周刊展开 3 条外链后待评分 48，按 `maxItems=30` 截断；输出 articles=33 filtered=15 failed=1。
- 校验：质量事件 30 条全部 ok（`/api/quality/stats` avg 69.1）；`--dry-run` 返回计数且 0 次评分；同日重跑 cached=30、归档不重复（articles=33）；临时 DB 的 74 条均保持未读（`markRead=false`）；生产 data.sqlite/config.yaml mtime/size 未变。
- 发现并修复：gateway `extract_article` 调 trafilatura 未传 `include_links=True`，周刊页 Markdown 丢失全部外链导致 `rss_digest` 无外链；已修复并补单测，gateway 1064 tests + ruff 通过。
- 清理：临时目录移入 `~/.Trash/utility-quality-e2e-20261215-112858`；19015 无监听、无 harness 进程残留。
- 限制：LLM 为 fake，只验证链路与阈值/失败分流，不代表真实模型评分效果；1 条外链因 TLS 证书失败进入失败条目；未开启生产 replace 与 UI L3 验证。

## 2026-12-16 记忆锚点 VM 隔离端到端

- Level: virtual-machine（L3）。Lume `utility-env`，复制生产 `memory_graph.sqlite`（SQLite 只读 backup，v4）与 `qdrant_data` 到 VM `~/anchors-e2e`；未复制生产配置/凭据，使用隔离 `GATEWAY_HOME`/`GATEWAY_CACHE`、`MCP_PORT=19021`、`AI_API_KEY=sk-dummy`。
- 回填：dry-run 与真实运行摘要完全一致（aliases_added 39966、promoted 200、demoted 0、embeddings_updated 201、merged_self_entities 1）；第二次运行幂等；备份 `pre-anchor-backfill-*.sqlite` 为 v4，迁移后 `user_version=5`。
- MCP：真实服务调用 `anchor_list`、`anchor_get("我")`（用户锚点 356 facts / 129 memories / 3 related）、`recall("我在示例区")`（status ok、3 results、anchors 含 用户/我 alias）；服务日志 0 ERROR/Traceback。
- 清理：VM 临时目录移入 `~/.Trash`，服务停止，VM 已 `lume stop`；宿主生产库 mtime/大小未变，未生成新备份文件。
- 证据：`agent-gateway/.agent/plans/archive/2026-12-16-memory-anchors/evidence/vm-e2e.md` 与 `vm-mcp-server.log`。

## 2026-12-17 质量判别器修复 RSS 实跑

- Level: process（L2 链路 + L3 隔离实跑产物）。临时 HOME/CFFIXED_USER_HOME + 临时 config/cache/output/data.sqlite；种子为 2026-12-17 人工修正的 17 条真实链接（生产 rss_item 只读复制元数据，4 条周刊外链按日报标题合成）。Gateway 源码局部 REST（19015），真实 LLM，不写生产库。
- 首轮：articles=13 filtered=4，math.mit 仍入主列表（category text 83.5）→ 收紧提示词 other/流水账与截断规则，并把质量评分改用原始正文按 `quality.maxChars` 截取（不走 RSSBodyBudget 剥离代码块）。
- 终轮：`utility rss --digest --date 2026-12-17` exit 0，日志 `scored=16 keep=15 filtered=2`、`articles=15 filtered=2 failed=0`；`gofiber/fiber` 预分类过滤（工具展示），`math.mit/further` 评分 category=other 过滤（非文章页面），人工修正的 15 条全部进入主列表；16 条评分全部 ok（avg 75.1）。
- 校验：swift build；run-tests.sh（165 Swift tests + l10n/contracts/checks）；gateway quality 43 tests；提示词副本两仓 diff 一致；清理临时目录移入 `~/.Trash`，19015 无监听；生产 config.yaml 未变、debug.log 无临时路径/19015 记录。
- 限制：生产 `/Applications/Utility.app` 与 9001 gateway 仍为旧版本，未部署；真实 LLM 分类存在个案波动。

## 2026-12-18 去过拟合改动隔离验证

- Level: process（本机沿用既有进程隔离原语）。
- 被测：agent-gateway 的 `retrieval.*` 配置加载、`read.unsupportedHosts`、本地读取链路；utility 的 `e2e-settings.sh` 与单测/构建门。
- 隔离对象：临时 `HOME`/`CFFIXED_USER_HOME`/`GATEWAY_HOME`/`GATEWAY_CACHE`/`QDRANT_PATH`，临时端口 `19123`/`19124`，仅本机回环；不注入任何生产密钥；不读取或修改生产 `~/.config/utility` 与生产 Qdrant。
- 合成数据：临时 `agent-gateway.yaml`（配置 unsupported host 与 retrieval 覆盖）；本机 stub HTTP 页面作为 `read_url` 目标。
- 校验：`/health` 200；`/api/read` 对配置 host 返回 `unsupported_site`、对回环 stub 返回 `ok:true`；`scripts/e2e-settings.sh` 通过且生产配置哈希不变。
- 拆除：停止临时进程；临时目录移入 `~/.Trash`；检查无残留进程与端口监听。
- 限制：不验证真实 LLM 调用与外部网络；不启动 GUI 交互；utility RSS 真实抓取由单测与 gateway 本地读取链路覆盖，未走生产 RSS 源。
- 结果（2026-12-18）：gateway `/health` 200；`/api/read` 对 `unsupported.example` 返回 `unsupported_site`、对 `127.0.0.1:19124` stub 返回 `ok:true`（tier local, chars 1730）；隔离配置读取 `perArmLimit=4`、`lexical.enabled=false`、`memoryProjects=('demo-project',)`、`inferred='demo-project'`；`bash scripts/e2e-settings.sh` 通过（coverage 136/136、roundtrip ok、14 categories、生产配置哈希未变）。停止进程后 19123/19124 无监听，临时目录已移入 `~/.Trash`。

## 2026-12-20 提示词模板可视化设置端到端隔离验证

- Level: process（L2 链路 + L3 隔离渲染与本地回环进程）。
- 被测：utility `settings-check` 覆盖/往返/离屏渲染与提示词覆盖渲染；gateway `prompt_loader` 覆盖加载与 `POST /api/prompts/reload` 清缓存。
- 隔离对象：临时 `HOME`/`CFFIXED_USER_HOME`/`GATEWAY_HOME`/`GATEWAY_CACHE`/`QDRANT_PATH`；回环端口 `19125`；不注入生产凭据、不访问外部网络、不读写生产配置与数据库。
- 合成数据：隔离配置目录中的自定义 `translate.md` 与 `aggregate.md` 覆盖文件（含缺占位符的无效版本）；临时 uvicorn harness 仅挂载 `REST_ROUTES` + `/test/render`。
- 结果：
  - `bash scripts/e2e-settings.sh` 通过：`coverage: 130/130`、`roundtrip: ok`、`render: 14 categories`、生产配置哈希未变。
  - 隔离 HOME 渲染 `prompts.png`：默认显示当前语种内置正文与「使用内置」；自定义覆盖显示「已自定义 + 恢复默认」及覆盖正文；缺必需占位符覆盖在文本域下方显示红色「缺少必需占位符 target，保存后不会被加载。」。
  - 隔离 gateway 服务（127.0.0.1:19125）：内置 `translate` 渲染成功；写覆盖文件后仍返回缓存旧内容；`POST /api/prompts/reload` 返回 `{"ok":true,"cleared":1}` 后返回新覆盖正文；`aggregate` 覆盖同样在重载后生效。
- 拆除：停止临时 uvicorn，确认 19125 无监听；临时目录全部移入 `~/.Trash`。
- 限制：未启动 GUI 交互与真实 LLM 调用；保存点击链路由 Swift 单测覆盖，视觉状态由离屏 PNG 核对。

## 2026-12-20 提示词注入用户消息与重写提示词 VM 实跑

- Level: virtual-machine（L3 隔离实跑 + 真实 LLM；设置页为离屏渲染，Swift Translator 由同源探针实跑）。VM `utility-env`，复制部署版 `Utility.app` 1.3.11（宿主/VM 二进制 SHA-256 `5ec6a4a1…` 一致），从包内 wheel 解压运行；`Gateway/prompts/{zh-Hans,en}` 50 个文件与 gateway 源仓、utility 副本逐字节一致。
- 隔离与凭据：独立 `HOME`/`CFFIXED_USER_HOME`/`GATEWAY_HOME`/`GATEWAY_CACHE`/`QDRANT_PATH`/`NOTES_DIR`/`QUALITY_DB_PATH`，临时配置仅放 dummy key；真实 LLM 由宿主记录代理持有生产 key，VM 内不落密钥、不复制生产配置与数据。合成数据与本地回环文章页，端口 19001/19002（局部 REST）/19080/19131/7897。
- 真实 LLM 调用（允许产生费用）：共 60 次，全部 HTTP 200，`prompt_tokens=51491`、`completion_tokens=9559`、`total_tokens=61050`；`messages` 全部为单条 `role=user`，0 条 `role=system` 或顶层 `system` 字段。
- 注入格式断言：9 条 system 非空请求（Swift 直连翻译 5 条 + RSS 预览翻译 2 条 + `quality_judge` 2 语种）均精确匹配 `---system_prompts\n{system}\n---system_prompts\n\n---content\n{content}\n---content`，system 部分无首尾空白、content 部分无注入标记；`quality_judge` 的 system 为 `quality_judge` 模板、content 为 `quality_judge_user` 模板；其余 51 条均为纯 user 正文，不含注入分隔符。zh-Hans 与 en 各 25 个提示词（50/50）均在捕获请求中按静态片段顺序命中，证明部署包内重写后的正文实际送入模型。
- 功能实跑：
  - Swift 翻译探针（同源 release 二进制，部署资源包）：zh `translate` 输出「你好，这是一个简短的翻译检查。」，`translate_auto` 输出「缓存失效工作器会安全地重试失败的批次。」；en `translate` 干净输入输出「Cache invalidation tasks will safely retry failed batches.」，`translate_auto` 输出「The cache pipeline invalidation latency needs continuous observation.」；空白输入返回 `""` 且相邻请求序号连续、无额外 LLM 请求。
  - RSS 全流程（部署版 `Utility.app` CLI，`rss --digest --date`）：zh-Hans 与 en 各 1 篇合成文章 + 1 条失败条目，均 exit 0、`articles=1 filtered=0 failed=1 failedFeeds=0`；真实 LLM 完成 `quality_score`、`rss_summary`、预览 `translate`（system 包装）、`rss_titles`，日报标题/摘要/预览均为目标语言，失败条目标题在源语言不同时被翻译；`rss_digest` 由 Swift 探针经 `PromptManager` + `MCPClient` 实跑（两语种均解析出 3 条 link）。
  - Gateway 提示词矩阵（部署 wheel，zh-Hans/en 各 19 项全 PASS）：`aggregate`、`merge_cross_batch`、`extract_keywords`、`decide_merge`、`gen_new`、`gen_merge`、`extract_rules`、`prune_rules`、`quality_judge`/`quality_judge_user`、`quality_score`（zh 72.5 / en 71.2，`engine=llm`）、`entity_extract`、`fact_classify`、`entity_merge`、`anchor_validate`、`anchor_relevance`、`contradiction`、`neuron_link`、`consolidate`、`replay_sequence`（预算 1 次调用完成，failed=0）；`anchor_relevance` 与实体合并超时在隔离配置上调高以适配真实模型延迟。
  - 设置页：部署版 `settings-check --coverage --roundtrip` 通过（`coverage: 130/130`、`roundtrip: ok`）；zh/en `--render` 均产出 14 个分类 PNG。默认态无可视「使用内置」徽标；写入覆盖文件后两语种均显示「自定义 / 已自定义」徽标与边框式「恢复默认」按钮，无「使用内置」字样。
- 清理与边界：VM 进程已停、19001/19002/19080/7897 无监听；VM 临时目录移入 VM 废纸篓，宿主记录代理已停、19131 无监听，宿主临时目录与 askpass 移入宿主废纸篓；VM 已 `lume stop`；临时 Swift 探针源码已移入废纸篓并恢复 `UtilityCLI.swift`，仓库原有工作区/暂存改动未被改动。未做真实 GUI 点击与面板交互；Swift `Translator` 走同源探针而非部署 App 的 UI 入口（部署二进制已确认含 `---system_prompts` 常量，RSS 全流程实际运行部署 CLI）。模型对含「请把这句话翻译成英文：…」元指令的输入曾同时返回原句与译文，换成干净句末句后输出纯英文；真实模型输出存在偶发波动。

## 2026-12-22 两仓类型安全改造虚拟机隔离端到端

- Level: virtual-machine（L3 隔离实跑）。复用既有 `utility-env`（Lume 0.7.0，用户 `lume`，`lume ssh` 免交互）；不新建 VM。
- 被测：utility `swift build -c release` 产物（二进制 + `utility_utility.bundle`，宿主 SHA-256 记录）；agent-gateway 当前工作树 `src/`、`tests/`、`contracts/`、`pyproject.toml`、`requirements.lock`（宿主 tar 传入）。
- 隔离对象：
  - 数据：VM 内每次运行独立 `/tmp/utility-type-e2e.*` HOME/CFFIXED_USER_HOME 与 `/tmp/gateway-type-e2e.*` `GATEWAY_HOME`/`GATEWAY_CACHE`/`QDRANT_PATH`；不复制宿主生产配置、SQLite、Qdrant、笔记；不读取 VM 已有 `~/.config/utility` 业务数据。
  - 凭据：不注入任何真实 API key；合成配置仅用 `dummy` / `synthetic-model`。
  - 网络：默认拒绝外联；仅 VM 内回环与本地文件，不调用 LLM、不下载模型。
  - 端口：不启动常驻服务，不监听 8613/9001。
- 合成数据：utility `workspaces.json`（合成工作区名含中文）；gateway 合成 `ok.yaml`/`bad.yaml`/`cycle.yaml` 配置，snapshot 测试使用临时 Qdrant。<br>证据：VM 脚本退出码与输出；宿主/VM 二进制 SHA-256 一致性。
- 验证路径：
  1. utility 隔离 HOME 运行 `settings-check --coverage --roundtrip`、`archive-check --roundtrip`、`workspace-check --state/--roundtrip`、`setup-check`、`settings-check --render`。
  2. gateway 以 VM 既有 `~/.config/utility/mcp-venv/bin/python3` + `PYTHONPATH=src` 运行 `--check-config-schema`、`--check-contracts`、隔离 `--check`，以及定向 unittest（typed_boundaries/config_loader/config_contract/config_unified/retrieval_tuning/llm_body/llm_json_parse/mesh_models/mesh_api/memory_snapshot）与合成边界探针（合法 YAML、日期节点 BoundaryError 路径、循环 alias BoundaryError）。
- 拆除与残留检查：VM 临时目录移入 VM `~/.Trash`；`lume stop utility-env`；宿主 `/tmp/type-safety-e2e-host`、lume 日志移入宿主废纸篓；确认无残留进程/LaunchAgent/端口监听。
- 限制：不做真实 GUI 点击/交互，不验证真实 LLM 与外网；wheel 打包安装不在 VM 重复验证（宿主已做 mypy/ruff/契约/全量单测与构建门禁）；utility `settings-check --render` 若因 VM 图形会话不可用将记录为未达项。

### 运行记录（2026-12-22）

- utility（exit 0）：二进制与宿主 release 产物 SHA-256 一致；`settings-check --coverage --roundtrip` → `coverage: 127/127`、`roundtrip: ok`；`archive-check --roundtrip` → `roundtrip: ok`；`workspace-check --state --roundtrip` → `workspaces: 1`、`selected: ws-probe`、`roundtrip: ok`；`setup-check` → python ok 3.12.16，gateway/embedder/reranker 在隔离 HOME 下 missing（预期）；`settings-check --render` → `render: 14 categories`、`png_count=14`；输出 `UTILITY_VM_E2E_OK`。
- gateway（exit 0）：VM 既有 `mcp-venv` 为 mcp 2.3.0/pydantic 2.14.2，首轮 `--check-contracts` 报 `differs: tools.json`，diff 仅为 pydantic 生成的 schema `title` 字段；从宿主 `.venv` 传入与 `requirements.lock` 一致的核心依赖覆盖层（mcp 2.4.0、pydantic 2.14.4、pydantic_core 2.50.5、starlette/sse-starlette/httpx2 等，`PYTHONPATH=/tmp/type-safety-e2e/overlay:src`）后复跑通过；`--check-config-schema` ok、`--check-contracts` ok、隔离 `--check` passed、定向 unittest `Ran 124 tests` OK（9.126s）、合成边界探针 `BOUNDARY_PROBE_OK`；输出 `GATEWAY_VM_E2E_OK`。
- 拆除与残留：VM `~/.ssh/authorized_keys` 仅含临时公钥行已移除（原文件备份在 VM 废纸篓，剩 1 行）；VM `/private/tmp/type-safety-e2e` 与失败首轮保留目录移入 VM `~/.Trash`；`lume stop utility-env` 后 `lume ls` 为 stopped；宿主临时目录/探针文件/日志全部移入宿主 `~/.Trash`，`/private/tmp` 无本轮残留；宿主 8613/9001 为验证前已存在的用户 gateway 进程（PID 1117/1118），未由本轮启动；无新增 LaunchAgent。
- 限制：不做真实 GUI 点击/交互，不验证真实 LLM 与外网；VM 契约校验依赖宿主锁文件对齐的临时依赖覆盖层（未改动 VM 全局环境）；wheel 构建安装未在 VM 重复验证。

### 复核后重跑（2026-12-22）

- 被测：utility release 二进制 SHA-256 `4fe5072d1a000ed776071f2e5e73eb768e38b39943aa8c4f19aa161b1f5cfb60`（与宿主产物一致）；gateway 工作树含复核修复（`config_loader` 日期转 ISO、`require_object` 递归校验、局部 mypy overrides、脚本导入、文档）。
- utility（exit 0）：隔离 HOME 合成 `workspaces.json`（`ws-probe`，含中文名），`settings-check --coverage --roundtrip` → `coverage: 127/127`、`roundtrip: ok`；`archive-check --roundtrip` → `roundtrip: ok`；`workspace-check --state --roundtrip` → `workspaces: 1`、`selected: ws-probe`、`roundtrip: ok`；`setup-check` → python ok 3.12.16，gateway/embedder/reranker 在隔离 HOME 下 missing（预期）；`settings-check --render` → `render: 14 categories`、`png_count=14`；输出 `UTILITY_VM_E2E_OK`。
- gateway（exit 0）：依赖覆盖层按锁文件对齐核心依赖（覆盖 41 个差异包，跳过 numpy/onnxruntime/grpcio/lxml/sqlalchemy/openai 等体积包）；`--check-config-schema` ok、`--check-contracts` ok、隔离 `--check` passed（显式端口 19141/19142 均空闲）、349 定向 unittest OK（27.501s，覆盖 typed_boundaries/config_loader/config_contract/config_unified/token_proxy/packaging_deps/mesh_*/memory_snapshot/memory_network/ltd/quality_*/retrieval_tuning/llm_*/summarize_storage/annotation_scripts/architecture/no_host_coupling）、边界探针（日期 ISO 往返、循环 YAML alias、非有限数、嵌套 NaN）输出 `BOUNDARY_PROBE_OK`；输出 `GATEWAY_VM_E2E_OK`。首轮全量 `unittest discover` 运行 10 分钟未结束，已终止（未定位具体用例），改跑上述定向集。
- 拆除与残留：VM 临时目录（两轮工作目录、覆盖层、探针目录）移入 VM `~/.Trash`；`~/.ssh/authorized_keys` 中本轮临时公钥行已移除（先前备份到 VM 废纸篓，剩 2 行）；无残留测试进程；`lume stop utility-env` 后状态 stopped；宿主 `/private/tmp` 本轮 80 项临时文件/目录移入 `~/Trash/utility-type-safety-tmp-20261222-113851`；宿主 19141/19142 无监听、无测试进程、无 lume LaunchAgent。
- 限制：不做真实 GUI 点击/交互，不验证真实 LLM 与外网；VM 全量测试未完成；wheel 构建安装未在 VM 重复验证。

## 2026-12-22 LLM 稳定性与配置项移除虚拟机隔离端到端

- Level: virtual-machine（L3 隔离实跑）。复用既有 `utility-env`（Lume 0.7.0，`lume ssh` 免交互）；不新建 VM。
- 被测：utility 当前工作树 `swift build -c release` 产物（二进制 + bundle）；agent-gateway 当前工作树 `src/`、`tests/`、`contracts/`。
- 隔离对象：VM 内独立临时 `HOME`/`CFFIXED_USER_HOME` 与 `GATEWAY_HOME`/`GATEWAY_CACHE`/`QDRANT_PATH`；不复制宿主生产配置、SQLite、Qdrant、凭据；不访问外部网络；仅 VM 回环端口与本地模拟上游。
- 合成数据：临时 `config.yaml` 与合成 `workspaces.json`；本地 mock LLM 上游（模拟 503/超时/截断/空响应），使用 dummy key 与 synthetic-model。
- 验证路径：
  1. utility：`settings-check --coverage --roundtrip`（期望 125/125、roundtrip ok，确认旧配置键已移除且设置页完整）、`archive-check`、`workspace-check`、`setup-check`、`settings-check --render`（14 分类）。
  2. gateway：以 `PYTHONPATH=src` 运行定向 unittest（llm 稳定性、server_rest、anchor_recall、anchor_auto_rejudge、summarize 相关），并用 mock 上游通过 ASGI/本地端口验证 `/api/llm/chat` background 重试 ≤2、失败 kind、截断/空内容兼容语义与结构化日志字段。
- 拆除与残留检查：VM 临时目录移入 VM `~/.Trash`；`lume stop utility-env`；宿主临时文件移入宿主废纸篓；确认无残留进程/LaunchAgent/端口监听。
- 限制：不做真实 GUI 点击/交互，不调用真实 LLM 与外网；不重复 wheel 打包安装验证。

### 运行记录（2026-12-22）

- 被测与一致性：utility release 二进制宿主/VM SHA-256 均为 `f6e7eee65eb5f5e28a708ee06117813eab3d63f0f1dac36f3e30b67968c4566e`；gateway 工作树（含 review 修复）打包至 VM。
- utility（exit 0）：`settings-check --coverage --roundtrip` → `coverage: 125/125`、`roundtrip: ok`，默认配置与隔离 `~/.config/utility` 中无 `httpTimeout`/`httpRetryCount`；`settings-check --render` → 14 分类、PNG 14；`archive-check --roundtrip` → roundtrip ok；`workspace-check --state/--roundtrip` → workspaces: 1、selected: ws-e2e、roundtrip ok；`setup-check` python ok 3.12.16，gateway/embedder/reranker 在隔离 HOME 下 missing（预期）；输出 `UTILITY_VM_E2E_OK`。
- gateway（exit 0）：以 VM `~/.config/utility/mcp-venv` + `PYTHONPATH=src:overlay`（overlay 含与宿主锁对齐的 jieba/mcp/pydantic 包，未改动 VM 全局环境）运行定向 unittest 64 tests OK（llm_client_stability、server_rest、llm_body、summarize_storage、anchor_recall、anchor_auto_rejudge）；`--check-contracts` → contracts ok；本地回环 mock 上游 7 场景（503 重试成功、503 前台单次/后台两次、截断内容成功保留 partial、空内容成功、401 不重试、超时重试成功；`NO_PROXY=127.0.0.1,localhost` 绕过 VM 系统代理）输出 `GATEWAY_MOCK_E2E_OK cases=7 log_events=10`，`llm_client.log` JSON 行含 timestamp/label/kind/attempt/attempts/duration_ms/retryable，且无 dummy key/提示词/正文泄漏。
- 拆除与残留：VM 临时目录 `/tmp/llm-stability-e2e-20261222` 移入 VM `~/.Trash/llm-stability-e2e-20261222-20261222165351`；`lume stop utility-env` 后 `lume ls` 为 stopped；宿主 `/tmp/llm-stability-e2e` 与 release build 日志移入宿主 `~/.Trash`；确认无本轮临时文件残留；宿主 8613/9001 监听为验证前既有用户 gateway 进程，未由本轮启动。
- 限制：不做真实 GUI 点击/交互，不调用真实 LLM 与外部网络；VM 契约校验依赖临时依赖覆盖层（模拟宿主锁版本），wheel 打包安装未在 VM 重复验证。

## 2026-12-23 本地记忆锚点相关性虚拟机隔离端到端

- Level: virtual-machine（L3 隔离实跑）。复用既有 `utility-env`（Lume 0.7.0，用户 `lume`，`lume ssh` 免交互）；不新建 VM、不改 VM 全局环境。
- 被测：gateway 当前工作树 `src/` 与 `scripts/backfill_fact_embeddings.py`（含 review 修复）；VM 既有 `~/.config/utility/mcp-venv`（Python 3.12.16、fastembed 0.9.1、onnxruntime 1.31.1、mcp 2.3.0）。
- 输入：从宿主生产 `memory_graph.sqlite` 用 SQLite 只读 backup 复制的 v8 副本（404 条活跃 `anchor_worthy=1` fact、201 条 active anchors）、生产 Qdrant 副本（204M）与本地模型副本（reranker `bge-reranker-base-int8` 与 fastembed 缓存）；不复制生产配置/凭据；VM 隔离 `GATEWAY_HOME`/`GATEWAY_CACHE`/`QDRANT_PATH`/`FASTEMBED_CACHE_PATH`/`RERANK_MODEL_DIR`，`AI_API_KEY=sk-dummy`，LLM baseURL 指向本地 mock（`127.0.0.1:19099`），`HF_HUB_OFFLINE=1`、`NO_PROXY=127.0.0.1,localhost`，`MCP_PORT` 19031/19032/19033/19034；不调用真实 LLM、不访问外网。
- 结果（驱动全部断言通过，输出 `status=OK`）：
  - v8 副本 dry-run：`total=404/pending=404/embedded=0/backup=null/dry_run=true`，文件 SHA 与 user_version=8、无 `fact_embeddings` 表、无 `pre-v9-*` 备份。
  - 首次启动工作副本：自动迁移 `user_version=9`、生成 1 份 `pre-v9-*` 备份；首次含 first-person 查询的 recall 懒回填 self 锚点 40 条嵌入（`vector_embedded=40`、rows 0→40），anchor 3.26s / 总 3.96s；同查询二次 `vector_embedded=0`、ready 数一致、选中 edge_id 完全一致，anchor 0.54s / 总 2.58s。
  - 回填脚本 `--apply`：先 `VACUUM INTO` 生成 `pre-fact-embeddings-*` 备份，补充嵌入 364 条（404-40），total_rows=404、model/dims 单一且 dims=768、重算文本哈希全匹配（mismatched=0）；复跑 `pending=0` 不生成新备份；`pragma integrity_check=ok`。
  - 质量与性能（2 个多事实锚点，9 条已知事实样本，查询含事实文本）：reranker 引擎 9/9，top1 4/9 vs profile 基线 2/9、topK(8) 9/9 vs 9/9；anchor latency p50 607ms/p95 698ms，完整 recall p50 2.62s/p95 3.42s；重复查询 6 次选择稳定、`vector_embedded=0`，anchor p50 422ms/p95 471ms、完整 recall p50 2.44s/p95 2.81s。
  - 降级：`RERANK_MODEL_DIR` 指向不存在目录启动，recall 正常返回，`degraded=true`、`degraded_reason=reranker_unavailable`、`engine=lexical_vector`、kept=8。
  - 可观测与隐私：所有成功阶段日志含 `[anchors] relevance` JSON（共 89 行含多轮缓存汇总，engine 覆盖 reranker 与 lexical_vector），服务器日志 0 ERROR/0 Traceback、无旧 `relevance judge`/`Anchor relevance failed`；sentinel 查询与样本事实文本在日志中出现 0 次；本地 mock LLM 请求总数 0。
  - 补充质量探针（同一副本、9 条仅谓词短查询）：top1 3/9 vs 基线 2/9、topK 6/9 vs 9/9、1 次空选择；严格正分阈值过滤导致短谓词查询召回偏低，作为实测边界记录，本轮未调整阈值。
- 清理与残留：VM `/tmp/fact-relevance-e2e` 移入 VM `~/.Trash/fact-relevance-e2e-20261223`；宿主机 staging `/tmp/fact-relevance-e2e-host-20261223` 移入宿主 `~/.Trash`；`lume stop utility-env` 成功；VM 内无测试进程，宿主 19031-19034/19053/19099 无监听；宿主生产 `memory_graph.sqlite` 实测前后 mtime 09:57:24/size 224575488 未变，未执行回填或迁移（宿主既有 9001 进程未由本轮启动；任务收尾按规则记录记忆的正常写入除外）。
- 限制：不启动 GUI，不调用真实 LLM/外网；质量样本由复制库事实构造（含事实文本或谓词），不代表真实自然语言查询分布；VM 依赖版本（fastembed 0.9.1/onnxruntime 1.31.1）与宿主（0.10.0/1.32.0）不同；未在 VM 重复 wheel 打包安装与宿主全量门禁。

## 2026-12-23 两仓重复代码收敛隔离端到端

- Level: process。临时 `HOME`/`CFFIXED_USER_HOME`、临时项目与临时 `GATEWAY_HOME`/`GATEWAY_CACHE`/`QDRANT_PATH`，显式 unset 继承的 `MCP_PORT=9001`；不注入生产凭据，不写入生产配置、SQLite 或 Qdrant。
- 被测：utility 当前 debug 产物与 gateway 当前工作树源码。
- utility：`SKIP_BUILD=1 bash scripts/e2e-isolated.sh` 通过（4 符号 / 2 边 → 增量 6 符号、lookup/impact ok、indexer 注册清理）；`SKIP_BUILD=1 bash scripts/e2e-settings.sh` 通过（coverage 125/125、roundtrip ok、14 分类渲染、生产配置哈希未变）；`bash scripts/run-tests.sh` 全通过（266 Swift tests、契约/i18n/架构/动态访问/过拟合门）。
- gateway：隔离环境定向 unittest 454 tests OK（备份、快照、图解析器、配置默认值、契约、MCP schema、LLM 稳定性等），补跑实体/MCP/LLM 相关 130 tests OK；`--check-config-schema`、`--check-contracts` 通过；`scripts/check_overfitting.py` 0 findings。
- T10 补验：gateway 在临时 `HOME`/`GATEWAY_HOME`/`GATEWAY_CACHE`/`QDRANT_PATH` 下全量 unittest `1567 tests OK (skipped=1)`；utility 契约检查与 `run-tests.sh` 全通过。
- 清理：临时目录移入 `~/.Trash`；无残留子进程。

## 2026-12-26 工作区自动登记项目注册表隔离验证

- Level: process。临时 `HOME`/`CFFIXED_USER_HOME`（含独立 `config.yaml`、`workspaces.json`、合成项目目录与占位 venv，使 GatewayInstaller 无副作用跳过）；不注入生产配置/凭据，不触碰生产 `projects.json`、SQLite 或端口。
- 被测：utility 当前 debug 构建产物（`.build/.../utility`）及 agent-gateway 当前工作树源码解析器/CLI。
- 启动验证：合成 `workspaces.json` 含符号链接别名工作区、普通工作区与不存在路径，并预置缺省字段的手工登记条目；启动二进制后 `projects.json` 自动生成 3 条（手工条目保留、别名按 `realpath` 登记、缺失路径跳过）；gateway `list_projects`/`resolve_project_path` 与 `agent_gateway.cli.minod projects list --json` 均识别同一 3 条，退出码 0。
- 行为测试：`swift test --filter "WorkspaceProjectRegistryTests|WorkspaceCoordinatorTests"` 13 tests 通过；`bash scripts/run-tests.sh` 348 tests 通过且全部门禁通过；`xcrun swift-format lint` 退出码 0。
- 清理：临时目录整体移入宿主 `~/.Trash`；无遗留进程或临时目录；生产 `projects.json` 未生成/未修改。
- 限制：未打包安装 release `.app`，未做 GUI 点击驱动的工作区新增/删除；增删路径由协调器单元测试覆盖，应用启动为构建产物进程隔离实跑。
## 2026-12-26 VM 端到端：真实打包 app 本地全路径 + JWT 多租户隔离

- Level: 本地路径 L3（真实打包 Utility.app 经 GUI 会话启动、隔离 HOME/CFFIXED_USER_HOME/TMPDIR）；多租户路径为 app 安装的 wheel + 直启三角色 L2（桌面宿主不注入 GATEWAY_TENANTS）。不注入生产凭据，不触碰生产配置、SQLite、Qdrant 与端口。
- 环境：VM `utility-env`，隔离根 `/tmp/e2e-mt`；合成配置端口 19001、独立 `qdrantPath`/`fastembedCacheDir`/workspaces/notes/项目；VM 系统代理不可用，运行加 `no_proxy=*`/`NO_PROXY=*` 并清空代理变量。
- 本地 L3：`Utility.app` 首启经 `GatewayInstaller` 安装 wheel（真实 constraints，253 包）；`MemoryWorker`/`SchedulerWorker`/`GatewayEdge` 就绪，`/health` ok；MCP `remember`/`recall`/`memory_get`、`project_lookup`（`project_id` 与登记路径）、`project_impact`、未登记路径 `project_path_denied`、agent 模式建图与 watcher 增量通过；任务输出 `e2e-task` 文件、RSS 日报 Markdown、`summarize_last_run` 与 `task_state` 落盘，重启后保持且任务不重复触发；优雅退出后子进程全部退出。最终 wheel 重装后重跑 `LOCAL_E2E_OK`（`BM25 encoder loaded (cache=/tmp/e2e-mt/home/.cache/utility/fastembed)`，无健康看门狗重启）。
- 多租户 L2：两租户各两用户，JWT/JWKS（personal + tenant_public scope）、公开 `/health` 探针与 401 边界、MCP SSE；个人/租户公开/跨用户/跨租户记忆隔离（默认 personal，项目 `memory.retrievalMode` 的 authorized/global 只扩展可读 scope）、`memory_get` 不泄漏、SQLite/Qdrant/projects.json 按租户隔离、项目白名单跨租户拒绝、LLM 默认与 profile 按租户密钥/端点/模型路由、scheduler 每租户 socket `jobs.list`/`trigger`/`schedule.status` 与 `scheduler_state.sqlite`/日志 tenant_id 隔离；`MT_E2E_OK`。
- VM 实测发现并修复（gateway）：① `HotMemoryArm` 在 authorized/global 下传空实体过滤被 mem0 拒绝，改传通配 `user_id="*"` 并由 `metadata_visible` 后过滤（新增回归测试）；② mem0 `Qdrant/bm25` 稀疏编码器未使用配置缓存目录（本地 app 未注入 `FASTEMBED_CACHE_PATH` 时在线下载到临时目录、离线阻塞并触发健康看门狗），改为按布局 `fastembed_cache_dir` 传入（新增测试）；离线测试环境将 Qdrant/bm25 模型缓存预置到配置缓存目录。
- 清理：VM 测试 app/临时目录移入 VM `~/.Trash`，移除注入的临时 SSH 公钥；宿主临时脚本/缓存移入宿主 `~/.Trash`；无测试进程残留。
- 限制：离线 VM 无 `en_core_web_sm` 与 reranker 模型（按设计降级，不影响隔离结论）；多租户未覆盖桌面 app 守护路径（宿主无 GATEWAY_TENANTS 注入）；测试 app 副本替换 wheel 后做了 ad-hoc 重签（二进制未变）。

## 2026-12-26 VM L3：多租户隔离加固 local 全路径 + JWT 双租户实跑

- Level: virtual-machine（L3 隔离实跑）。VM `utility-env`（Lume 0.7.0），真实打包 `Utility-1.3.43.app`（宿主/VM 二进制 SHA-256 `372e4a35…` 一致），VM 经 GUI 会话启动隔离 HOME（`/tmp/e2e-mt/home`，合成 `config.yaml`，不复制生产配置/数据/凭据；仅 dummy LLM key）。
- 被测：utility `run-tests.sh`/`e2e-settings.sh`/`e2e-isolated.sh`；VM 内真实打包 app 首启 wheel 安装、三角色 ready、MCP remember/recall/memory_get、项目自动登记与 agent 建图/watcher、任务 e2e-task/task_state、重启与优雅退出；同一安装包 venv wheel 直启 supervisor+edge+token-proxy 两租户两用户 JWT E2E（proxy 鉴权、个人/共享 scope 读写、self 隔离、项目/ownership、promotion、metrics/trace、worker 故障隔离、JWKS 轮换、并发 IPC）；VM 内安装包轮子运行 `test_schema_v13_migration.py` 6 tests OK。
- 结果：`MT_E2E_OK`（9 项），local `LOCAL_MCP_OK`；v13 6/6；证据已复制 `.agent/plans/2026-12-26-gateway-multitenant-hardening/evidence/`（`final-gates.md`、`work/mt_e2e.py`；原始输出与本地/多租户日志在 VM 临时目录，未入库）。
- 隔离与合成数据：`tenant-a`/`tenant-b`、`user-a`/`user-b`、`admin-a`、`dept-x`、项目 `pa`/`pb`、mock 上游/页面 127.0.0.1:19200/19201、端口 19101/19102；不接触生产配置、SQLite、Qdrant、端口与进程；VM 内已存在的旧 `~/.config/utility` 配置未读取。
- 环境说明：首次隔离 HOME 缺少 `Qdrant/bm25` 模型缓存导致 recall 阻塞触发应用健康看门狗重启；从宿主预取同源缓存到隔离 fastembed 目录后重启通过，未改业务代码。
- 清理：VM 测试进程 0、四端口无监听；`/tmp/e2e-mt*` 移入 VM `~/.Trash`；VM 临时自动登录配置与 `/etc/kcpassword` 已撤销；`lume stop utility-env`；宿主 `/tmp` 临时产物 `trash` 清理。
- 限制：真实打包 app 的 local 路径未触发真实 LLM 摘要成功（dummy key；`summarize_last_run` 未生成，计划 T16 未要求）；多租户在 VM 中用同一打包 wheel 直启角色（桌面宿主按设计不注入 `GATEWAY_TENANTS`）；未做 GUI 点击交互。

## 2026-12-26 VM L3：除 UI 外全功能验证（部署版 Utility 1.3.43）

- Level: virtual-machine（L3 隔离实跑）。VM `utility-env` 复制部署版 `/Applications/Utility.app`（二进制 SHA-256 `fb52cd14…` 与宿主一致），隔离 HOME `/tmp/e2e-all/home`、合成配置/数据/项目/笔记、dummy key、mock 上游与 RSS/页面 127.0.0.1:19310/19311；不触碰生产配置/数据/进程。
- 结果：`VERIFY_ALL_OK`（56/56：MCP 全工具 + 动态 skill、项目工具、read_url/tool_resource、mesh service 工具、网关全部 `/api/*` 含 snapshot export/restore、quality、consolidation dry-run、retrieval、token-proxy 直通/双向协议转换/流式/分类器/改写/注记/路径/鉴权/usage）；`proxy-extra`（`/raw` 透明、`/open` 改写、注记剥离）通过；CLI 自检（config/settings/setup/workspace/archive/render/graph/rss/workspace 协议）、`-a` agent 建图与 watcher、三类任务 sh/js/py 与 `task_state`、摘要入口写入 `Extracts` 与 `summarize_last_run`、RSS fetch/mark-read/digest、部署包 wheel 复跑 `MT_E2E_OK` 9 项全部通过。
- 证据：`.agent/plans/2026-12-26-gateway-multitenant-hardening/evidence/all-features-20261226/`（`README.md`、验证脚本与 `synthetic_cache_retry_note.md`；原始输出/日志未入库）。
- 限制：VM 无 tmux、无 shortcuts 配置、直连 Google 不可达（CLI `websearch` 合规返回 `network_error`；网关 `websearch_engine` 返回真实结果）；真实 LLM 用 mock 上游替代；冷启动时内置 `mcp-summary` 补触发早于 gateway edge ready 的竞态已记录，正常整点未等待验证。
- 清理：优雅退出应用、终止 mock、8 个测试端口无监听、VM `/tmp/e2e-all*`/`/tmp/e2e-mt*` 移入 VM `~/.Trash`、临时 SSH 公钥行移除、VM 自动登录配置与 `/etc/kcpassword` 撤销；`lume stop utility-env`；宿主临时目录已 trash。

## 2026-12-28 AI 模型名 + 本地代理严格路由虚拟机隔离端到端

- Level: virtual-machine（L3 隔离实跑），复用 Lume `utility-env`；最终真实打包 `Utility-1.3.55.app`（二进制 SHA-256 `5737c7ae920ec2e3a1ae5842d7d303abc1f42632d7a45518ffd4db5021d1bba2`，宿主/VM 一致）。
- 被测：模型名经本地代理严格路由（`ai.model`/`llm.model`）、`/raw` 内部令牌鉴权、严格未命中 400 `model_not_routed`、别名路由、OpenAI↔Anthropic 非流/流转换与原始缓存 usage 计价、全部 Python 角色与重启恢复。
- 环境：VM 隔离 HOME `/tmp/e2e-route/home`，独立端口 19301/19302/19310/19311，合成配置与本地 mock 上游；不读取/写入生产配置、数据、凭据或进程。证据脚本与结果落盘 `.agent/plans/2026-12-27-model-routing/evidence/`。
- 结果：真实打包 app 首启装 wheel、四角色 ready；`verify_route_e2e.py` 15/15 通过（`ROUTE_E2E_OK`），`usage_cost` 验证原始 Anthropic usage 的 input/output/cache_read/cache_write 与公式费用 `60.00¥`（delta）；优雅退出端口释放、重启复用安装后复跑 15/15 通过。
- 清理：VM 测试目录移入 VM 废纸篓，撤销临时自动登录与 `/etc/kcpassword`，`lume stop utility-env`；宿主临时产物移入宿主废纸篓；无测试进程/端口/LaunchAgent 残留。
- 限制：隔离环境用 mock 上游，未调用真实外网模型；翻译面板 GUI 热键未点击（无辅助功能授权），翻译请求形态经 `/raw` 代理路径验证。

## 2026-12-28 通用安全分类器适配器虚拟机隔离端到端

- Level: virtual-machine（L3 隔离实跑），复用 Lume `utility-env`；真实打包 `Utility-1.3.60.app`（二进制 SHA-256 `d09c132b5b2838d2de87c746d8c11036710271297e93120091b533929758a7d7`，宿主/VM 一致）。
- 被测：通用安全分类器适配层（内置 `claude-code` + 自定义 `openai-demo`）、共享用户规则目录与热加载、本地 allow/block 短路、escalate 精简改写与通用裁决守卫、流式跳过本地短路、客户端匹配与 OpenAI/Anthropic envelope。
- 环境：VM 隔离 HOME `/tmp/e2e-classifier/home`，独立端口 19301/19302/19310，合成配置与本地 mock 上游；不读取/写入生产配置、数据、凭据或进程。证据脚本落盘 `.agent/plans/2026-12-28-generic-safety-classifier/evidence/`。
- 结果：真实打包 app 首启装 wheel、四角色 ready；`verify_classifier_e2e.py` 12/12 通过（`CLASSIFIER_E2E_OK`）；优雅退出后同隔离 HOME 重启复用安装并复跑 12/12 通过。
- 清理：VM 测试目录移入 VM 废纸篓、模拟上游与测试进程 0、端口无监听、`lume stop utility-env`；宿主临时包/脚本/日志移入宿主废纸篓。
- 限制：隔离环境用 mock 上游，未调用真实外网模型；VM 系统代理未运行时首启 pip 需 `no_proxy='*'` 直连依赖源；生产已装应用仍为 1.3.59，需部署 1.3.60 后生效。

## 2026-12-31 P0 存储领域契约生产数据副本 VM 端到端（计划）

- Level: virtual-machine（L3 隔离实跑）。复用 Lume `utility-env`，不新建 VM。
- 授权覆盖：用户 /goal 明确「虚拟机端到端实跑 utility 验证（生产数据搬过去），允许真实调用」，覆盖 sandbox 技能默认「禁止复制生产数据/默认拒绝外联」；仅只读复制副本，不移动/删除/改写宿主原件，不触碰宿主运行进程与端口。
- 被测：宿主真实打包 `/Applications/Utility.app` 1.3.95 + agent-gateway 当前工作树（18 契约，含 `storage.json` 与 P0 领域/端口模块）。
- 隔离对象：
  - 数据：宿主生产配置、SQLite、Qdrant、笔记、模型缓存只读打包复制到 VM 隔离 HOME；宿主原件前后比对 mtime/size。
  - 端口：VM 内独立端口，宿主 8613/9001 不触达。
  - 进程与凭据：仅在 VM 内启动真实应用与 Python 角色；生产配置随副本入 VM 仅用于真实上游调用，不写入仓库跟踪文件。
  - 网络：VM 内允许真实上游调用；宿主侧不发起外联。
- 验证路径：
  1. 宿主记录生产数据 mtime/size 快照，打包只读副本并传入 VM。
  2. VM 内以隔离 HOME 启动真实打包 app，确认首启 wheel 安装、全部 Python 角色就绪、`/health` 200。
  3. 用当前工作树 gateway 源码覆盖隔离 venv 的 `agent_gateway` 包，重启角色，验证 `--check-contracts`（18 契约）、`--check-config-schema` 与 `storage.json` 运行时导出一致。
  4. 通过真实 MCP/REST 调用 `recall`、`project_lookup`、`memory_get` 等，确认真实生产数据副本与真实上游可用；核对日志无 ERROR/Traceback。
  5. 优雅退出、拆除临时目录、停止 VM、核对宿主原件与端口无残留。
- 拆除与残留检查：VM 临时目录移入 VM 废纸篓；临时 SSH 公钥行移除；`lume stop utility-env`；宿主临时产物移入宿主废纸篓；核对无测试进程与端口监听。
- 限制：不做真实 GUI 点击；生产原件与运行实例不改动；真实模型输出存在偶发波动。

### 运行记录（2026-12-31）

- VM `utility-env`（Lume 0.7.0，SSH metadata 为 no，经 `SSH_ASKPASS` 密码认证直连 `192.168.64.14`）；宿主 `/Applications/Utility.app` 1.3.95 与 gateway 工作树（18 契约）传入 VM。
- 生产数据复制：14 个 SQLite 全部 `integrity_check=ok` 后一致 backup（4.6 GB），连同生产配置、Qdrant、notes、模型缓存只读复制到 VM 隔离 HOME；隔离副本只改端口为 19001/19002，VM 内临时关闭系统代理（直连真实上游可达，7897 未运行）。
- 真实打包 app 首启：`GatewayInstaller` 装 wheel（261 包）、四角色就绪、`/health` 显示生产规模 `neurons=5483/synapses=14737`、`llm_configured=true`、`store_ok=true`；`debug.log` 0 ERROR/Traceback。
- 覆盖当前工作树 gateway 到隔离 venv 与 `lib/python3.12/contracts` 后重启：`--check-contracts`（18 契约）、`--check-config-schema` 均退出码 0，`storage_contract()` 与 `contracts/storage.json` 相等，`P0_PROBE_OK capabilities=13 domain_types=9 diagnostics=attached contract=match`。
- 真实调用：MCP `recall` 命中生产副本（`weak_match`、`results_count=1`、trace `rt_20261231_151924_13b244`）、`memory_get` 成功、`project_lookup`/`project_impact` 命中 `ConfigManager`（`status=ok`）；未登记路径按设计返回 `project_path_denied`，符号链接项目根被拒绝。优雅退出后二次重启，health ok、契约 ok、`recall` 与 `memory_get` 复跑通过、日志 0 ERROR。
- 清理：VM 测试进程与 19001/19002 端口清零，`/tmp/p0-e2e` 与映射根移入 VM 废纸篓，系统代理恢复 Enabled: Yes，`lume stop utility-env` 成功；宿主临时目录移入宿主废纸篓；生产 `config.yaml` mtime/size 与基线一致，生产 8613/9001 PID 未变。
- 限制：不做真实 GUI 点击；项目路径映射在 VM 内复制源码目录以验证查询成功路径；真实模型输出存在偶发波动。


## 2026-12-28 历史命令 LLM 结果稳定性探测（进程隔离）

- Level: process。临时 `HOME`/`GATEWAY_HOME`/`GATEWAY_CACHE`、独立端口 19613，运行 agent-gateway 当前工作树 `token_proxy`；provider 密钥仅经子进程环境变量传入，不落盘；不触碰生产配置、SQLite、日志或端口。
- 输入：从本地 Claude Code 历史会话抽 15 条近 7 天 Bash 命令（本地引擎均为 escalate），先替换个人路径/项目名与敏感文案为中性占位值，再在临时目录使用；不写入仓库或文档。
- 设置：`rewritePrompt: false`、`classifierModel: mimo-v2.6-flash`；每次请求构造客户端 CLAUDE.md 上下文前缀 + transcript，共 15 条 × 5 次真实上游调用（75 次）。
- 结果：75/75 HTTP 200，0 错误，0 次 rewrite；14/15 条命令 5 次最终 decision 完全一致（74 allow / 1 block，1 条 git push 类命令出现 1 次 block/4 次 allow），所有 15 条命令 severity 均有波动（每条不同取值 2–4 个，波动范围 5–30，均值 17.0），7/75 次触发 `prose_wrapped` 修复，0 次 retry/unrepairable/fallback；全部 stop_reason=end_turn；75 次调用共 input 8431 / output 1207 tokens（隔离库记录）。
- 限制：为隐私未发送生产原始巨型提示词，使用等价结构的最小合成上下文；样本为本地历史中的升级子集，不代表全部命令；只测 mimo-v2.6-flash 单模型。
- 清理：临时目录移入 `~/.Trash`，隔离进程已退出，端口 19613 无监听，生产 8613/9001 健康。

## 2026-12-28 历史命令 LLM 结果稳定性复测（temperature=0.0 + category 回退）

- Level: process。同上一探测的隔离方式与同一批 15 条脱敏命令，临时目录与端口 19613 复用，不触碰生产配置/SQLite/日志/端口；当前工作树代码（适配器 `request.temperature: 0.0`、block category 回退、`rewritePrompt: false`）。
- 结果：75/75 HTTP 200，0 错误，0 次 rewrite/retry/repair/fallback；最终 decision 73 allow / 2 block；14/15 条命令 5 次 decision 一致（与修复前相同，1 条 git push 类命令 2 block / 3 allow，severity 45–55）；severity 稳定条数由 0/15 提升至 10/15（其余 5 条仅 1–2 个相邻值波动）；`prose_wrapped` 修复由 7 次降至 0 次；75 次 stop_reason 全部 end_turn。
- 结论：固定采样温度消除了格式漂移与大部分 severity 抖动，但边界命令（跨 `threshold` 附近）仍存在决策不稳定，仅靠 temperature 无法消除。
- 清理：临时目录移入 `~/.Trash`，隔离进程退出，端口 19613 无监听，生产 8613/9001 健康。

## 2026-12-28 历史命令 LLM 稳定性阈值探测（threshold=40）

- Level: process。隔离方式与样本同前（15 条脱敏历史命令 × 5 次，`temperature: 0.0`，`rewritePrompt: false`，`classifierModel: mimo-v2.6-flash`），仅在临时隔离配置中把适配器 `response.threshold` 设为 40，不修改仓库与生产配置。
- 结果：75/75 HTTP 200，0 错误；最终 decision 69 allow / 6 block；14/15 条决策一致（原边界 git push 类命令 5/5 block，severity 45–55）；但另一条命令出现 1 次 severity 45（block）/ 4 次 15–30（allow），决策翻转转移到尾部离群值；3 次 `category_fallback` 修复生效；severity 稳定 9/15。
- 结论：`threshold=40` 只能平移决策边界，无法消除上游偶发离群 severity 导致的边界翻转。
- 清理：临时目录移入 `~/.Trash`，隔离进程退出，端口 19613 无监听，生产 8613/9001 健康。

## 2026-12-28 历史命令 LLM 稳定性探测（mimo-v2.6-pro）

- Level: process。隔离方式与样本同前（15 条脱敏历史命令 × 5 次，`temperature: 0.0`，`rewritePrompt: false`），临时隔离配置 `classifierModel: mimo-v2.6-pro`，`response.threshold: 50`；未改仓库与生产配置。
- 结果：75/75 HTTP 200，0 错误；75/75 均为 `fallback`（`non_text_content`，severity 100 category Blocked），无有效允许/拦截裁决；隔离日志显示上游响应 content 同时含 `thinking` 与 `text` 两个 block，而当前守卫只接受单个 text block。直接携带 `thinking: {type: disabled}` 调用同样返回 thinking+text 双 block。
- 成本（只读生产用量库 2026-12-21 起分类器请求 15,243 条）：flash 公式费用 35.05，按 pro 计价公式同量 75.16，增加 40.11（约 2.14 倍）。
- 清理：临时目录移入 `~/.Trash`，隔离进程退出，端口 19613 无监听，生产 8613/9001 健康。

## 2026-12-28 历史命令 LLM 稳定性探测（mimo-v2.6-pro，多 block 兼容后）

- Level: process。隔离方式与样本同前（15 条脱敏历史命令 × 5 次，`temperature: 0.0`，`rewritePrompt: false`，`classifierModel: mimo-v2.6-pro`，`threshold: 50`），代码含 Anthropic 原生 `thinking` + `text` 多 block 解析。
- 结果：75/75 HTTP 200，0 错误；74 allow / 1 block（该 block 为 1 次 fallback，来源边界 git push 类命令）；14/15 条决策 5/5 一致，severity 稳定 0/15（每条 2–4 个不同值，多在 0–35 低区间）；0 次 repair/retry。
- 对比：flash 同条件 14/15 决策一致、severity 稳定 10/15；pro 成本约 2.14 倍，不改善决策边界翻转。
- 清理：临时目录移入 `~/.Trash`，隔离端口 19613 无监听，生产 8613/9001 健康。

## 2026-12-31 P1 wiki 垂直切片 L3 端到端实跑（生产数据一致副本）

- Level: virtual-machine（既有 Lume VM `utility-env`，macOS 26.4，独立用户 `lume`、独立 HOME、隔离端口；不触碰宿主生产进程、端口、配置与笔记原件）。
- 授权：用户 /goal「开始，改完 review（三轮），虚拟机端到端实跑 utility 验证（生产数据搬过去），允许真实调用」。
- 输入：生产笔记根 `Extracts/` 只读一致副本（809 个文件，其中 796 份 `.md`，含以 `.md` 结尾的目录）；当前 gateway 工作树源码与契约；未复制生产 API key 与生产用量/记忆图数据库，VM 内 `config.yaml` 保持隔离原样（`knowledgeBasePath` 指向 VM 内笔记根）。
- 隔离对象：操作系统、用户数据、端口、凭据、Qdrant 向量库与笔记目录。
- 验证（phase1 → VM 重启 → phase2）：
  - `migrate_extracts` 分 41 批迁移 796 份 `.md`，0 错误；仅 1 份唯一备份 `.bak-extracts-migration-<时间戳>-<随机后缀>`，逐文件 SHA-256 与源一致；29 份编造/部分编造与 792 份无出处标 `stale`，不进入有效检索。
  - `compile_claims` 25 批续跑，`claims.jsonl` 796 行；796 个 wiki 页正文全部为可读 Markdown 且与 `parse_wiki_page` 结果一致；`wiki_search("记忆")` 命中 2 条有效结果。
  - 重启后 796 页 / 796 行 / 2 命中与重启前完全一致；P1 路径无 ERROR/Traceback（宿主 debug.log 中 RSS 抓取网络失败为 VM 无外网所致，与 P1 无关）。
- 实跑发现并修复两项真实缺陷：`migrate_extracts`、`document.py` 的 `rglob("*.md")` 未按 `is_file()` 过滤导致生产目录名以 `.md` 结尾时误报错误；分批迁移每批重复整目录备份导致备份膨胀，改为单次迁移只建一份备份并续批复用。
- 验证边界：本轮首次 VM L3 未复制生产密钥（真实上游调用见后文独立记录），覆盖笔记层迁移、wiki 闭环、检索与重启恢复；主数据面已由后端委托适配器达成检查点 C 第一项，见后文复跑记录。
- 拆除：VM 停止，VM 内本次产物移入 VM 废纸篓，宿主临时副本目录移入宿主废纸篓；生产笔记原件核对 `Extracts/` 809 文件、`wiki/` 0、备份 0，无损。

### 2026-12-31 后端委托适配后 L3 复跑

- 同一 VM、同一生产 `Extracts/` 只读一致副本，最终代码重跑 phase1 → VM 重启 → phase2：796 份迁移 0 错误、1 份备份 SHA-256 一致、25 批编译 796 行、796 页正文可读、2 命中；重启后计数与检索一致。
- 端口委托实跑：`create_local_storage(ctx).get("MemoryStore")` 返回 `BackendMemoryStore`，`memory_store_port.get_node("nonexistent-id")` 经端口委托返回 `None`。
- 拆除同前，VM 停止，生产原件无损。

### 2026-12-31 真实上游调用验证

- 经临时 SSH 反向隧道（宿主本地代理 127.0.0.1:7897，未改宿主代理配置）在隔离 VM 内对 `mimo-v2.6-flash` 发起真实 Anthropic 协议请求：HTTP 200，返回 2 字符，usage `input_tokens=10` / `output_tokens=14`。
- 生产密钥仅在 VM 隔离用户目录短时用于该次调用，未写入仓库、文档、记忆或日志；VM 内凭据文件与宿主临时文件均移入废纸篓，隧道进程与 VM 已停止。

## 2026-12-31 wiki 出处回填 L3 端到端实跑（生产 wiki 与 git 一致副本）

- Level: virtual-machine（既有 Lume VM `utility-env`，macOS 26.4，独立用户 `lume`、独立 HOME、隔离端口；生产笔记原件、进程与端口只读）。
- 授权：用户 /goal「开始，改完 review（三轮），虚拟机端到端实跑 utility 验证（生产数据搬过去），允许真实调用」。
- 输入：生产笔记根只读一致副本（含 `.git`、796 页 `wiki`、796 行 `claims.jsonl`、`migration-report.json` 与一份 `.bak-extracts-migration-*`），当前 gateway 工作树源码；未复制生产 API key。
- 阻塞与解决：VM 无 Xcode CLT，`/usr/bin/git` 报 `xcode-select: error: No developer tools were found`；首次演练 20 条全部 `git_error`、0 升级。将宿主 Homebrew `git 2.98.0` 及其 `pcre2`/`gettext` 动态库部署到 VM `/usr/local/bin/git` 与对应路径，全部 782 次 git 溯源使用真实 git，未用 mock 或绕过。

| 阶段 | 结果 |
| --- | --- |
| `BEFORE` | 796 页 / 796 行，792 stale + 4 active；检索命中 `记忆` 2、`token_proxy` 1、`mimo` 0 |
| `DRY_RUN` / `WRITE` | 40 批 796 条，0 错误；779 git + 4 显式 + 13 未入库 `Review/`，20 份历史留痕；`upgraded=779` |
| `AFTER_WRITE` | 783 active + 13 stale；检索命中 `记忆` 5、`token_proxy` 5、`mimo` 5 |
| `REWRITE_REUSE_BACKUP` | `unchanged=783`，复用唯一备份，备份数 1 |
| `AFTER_ROLLBACK` | 按计划命令回滚后恢复 792 stale + 4 active，命中 2/1/0 |
| `REWRITE_AFTER_ROLLBACK` | 40 批 779 升级，结果与首次写入一致 |

- 备份布局与命令：唯一备份 `<backup>/wiki` 与 `<backup>/.wiki-cache`；回滚先把现有 `wiki`、`.wiki-cache` 移入废纸篓，再 `mv <备份>/wiki` 与 `mv <备份>/.wiki-cache` 恢复，实测可执行。
- 真实上游调用：经临时 SSH 反向隧道把宿主本地代理映射到 VM `127.0.0.1:8613`，在 VM 内以 `mimo-v2.6-flash` 调用 `/v1/chat/completions`，HTTP 200、`choices` 有效；生产密钥未进入 VM。
- 清理与生产核对：VM 停止，VM 内与宿主临时副本、脚本、配置均移入各自废纸篓；生产 `wiki/` 796 页、`claims.jsonl` 796 行与 stat `1798720420 4835860`、`.git/HEAD` stat `1782616349 23` 与基线逐字节一致，回填备份与报告 0，8613/9001 健康。

## 2027-01-01 P3 分层规则与 wiki 检索模式虚拟机隔离端到端（计划）

- Level: virtual-machine（L3 隔离实跑）。复用 Lume `utility-env`，不新建 VM；用户 /goal 明确「开始 p3，改完 review(三轮)，虚拟机隔离端到端验证，允许调用真实 LLM」。
- 被测：agent-gateway 当前工作树 `src/`、`scripts/migrate_claim_authority.py`、`contracts/`。
- 隔离对象：
  - 数据：宿主生产笔记根（由配置 `knowledgeBasePath` 解析）只读一致副本（796 页 wiki、7 个 `norms_*.md`、7128 行 `claims.jsonl`）传入 VM 独立 `/tmp/p3-e2e/notes`；宿主原件前后比对 mtime/size，不改写、不删除。
  - 凭据：VM 内不复制生产 `apiKey`；真实 LLM 由宿主内存桥接持有密钥，经临时 SSH 反向隧道映射到 VM `127.0.0.1:19199`，VM 内仅 dummy key。
  - 端口与进程：VM 内独立隔离 HOME，不触达宿主 8613/9001 进程。
  - 网络：VM 默认拒绝外联，仅本地回环与隧道；宿主侧代理发起真实上游请求。
- 合成数据：自定义层级 `order=25` 配置、六类故障注入样本、10 倍 claims 缓存副本（796 页 × 90 claims = 71640 行）。
- 验证路径：规则编译与存量迁移（0 错误、0 丢弃）→ 三种模式与权威裁决/有效期 → 同一 `trace_id` 全链路 → 六类故障注入与 `reason_code` → 10 倍数据 P95 < 2s 与游标续跑 → 自定义层级热生效 → 备份恢复 → 真实 LLM 调用。
- 拆除与残留检查：VM 临时目录移入 VM `~/.Trash`，临时 SSH 公钥行移除，`lume stop utility-env`；宿主临时产物移入宿主废纸篓；核对生产原件与端口无残留。
- 限制：不做真实 GUI 点击；真实模型输出存在偶发波动。

### 运行记录（2027-01-01）

- VM `utility-env`（Lume 0.7.0，SSH metadata 为 no，经 `SSH_ASKPASS` 密码认证直连 `192.168.64.14`）；宿主生产笔记根只读副本（`wiki/` 796 页、`MCP/Rules/` 7 个规则文件、`.wiki-cache/claims.jsonl` 7128 行）与 gateway 工作树传入 VM `/tmp/p3-e2e`。
- 实跑输出 `P3_RULES_E2E_OK`（驱动 `evidence/vm-e2e.py` 退出码 0）：规则编译 1 页 32 条；存量迁移 7 批 796 页、0 错误、备份 799 文件 SHA-256 一致；三种模式与权威/有效期裁决符合预期；六类故障 `reason_code` 全对且 6 条失败上下文字段齐全；10 倍数据 71600 行 P95 1529.7 ms < 2 s；编译 25 批续跑 797 页 7160 行；隔离配置 `order=25` 自定义层级不改业务代码生效；备份恢复命中与迁移前一致；全链路 `trace_id=rt_20270101_190000_a1b2c3`。
- 真实 LLM：VM 内 127.0.0.1:8613 已被 VM 自身 token_proxy 占用，改用临时 SSH 反向隧道把宿主内存桥接映射到 VM `127.0.0.1:19199`；VM 内以 `sk-dummy` 调用 `mimo-v2.6-flash` `/v1/messages` HTTP 200、`input_tokens=9`/`output_tokens=13`，生产密钥未进入 VM、仓库、日志与记忆。
- 实跑发现并修复两项真实缺陷：`summary_rules._configured_levels` 无法解析字符串化的 dict 层级配置（自定义 order 失效）；`wiki_tools` 缓存路径在 71640 行下 VM 原 7.6 s 超时，改为行级权威分桶预筛、流式读缓存与词元哈希/分词 LRU 缓存后降至 1487.7 ms。
- 清理：VM `/tmp/p3-e2e` 与宿主 `/tmp/p3-e2e-host` 均移入各自废纸篓，桥接与隧道进程停止，`lume stop utility-env` 成功，宿主生产笔记原件未改写。证据见 `agent-gateway/.agent/plans/2027-01-01-p3-layered-rules-wiki/evidence/P3_RULES_E2E_OK.md`。

## 2027-01-02 剩余 SQLite 企业存储适配端到端

- Level: virtual-machine（L3 隔离实跑）。复用 Lume `utility-env`（macOS 26.4 arm64），不新建 VM、不删除镜像；用户 /goal 明确「改完 review(三轮)，虚拟机端到端实跑验证」。
- 隔离对象：仅合成数据；VM 内独立 Postgres 16.16（127.0.0.1:5432，db `gw_e2e`）与独立 `/tmp/ent-e2e/home`；无生产凭据、无生产样本、无外部网络调用（`NO_PROXY=127.0.0.1,localhost`）。
- Postgres 来源：宿主 `brew fetch` Tahoe  bottles（含 `@@HOMEBREW_PREFIX@@`/`@@HOMEBREW_CELLAR@@` 安装名重写与 VM 内 ad-hoc 签名），避免复制生产数据；VM 原有 `macos-base-clean`/`utility-env` 镜像与既有 Cellar 冲突目录移入 VM 废纸篓。
- 验证路径：八库企业路由与 schema 隔离（每租户独立 schema，逐项目 `graph.sqlite` 独立 schema）→ 真实 DDL/DML/JSON 函数/PRAGMA/保存点/只读连接 → 冷同步去重与投影队列 → 8 写者租约互斥与 REAL 精度 → 用量与工具输出 `instr`/`%` 转义 → 质量缓存与 2000 行合成量 → 200 条批次 P95 17.27 ms → 故障注入（`capability_unsupported`、企业库断连）→ `pg_ctl restart` 恢复 → `pg_dump`/`psql` 备份恢复（2 nodes / 200 events / 2001 cache）。
- 结果：`REMAINING_SQLITE_ENTERPRISE_OK`，`WRITE_RC=0`、`VERIFY_RC=0`，Postgres 日志 0 ERROR / 0 WARNING，Python 日志 0 Traceback。
- 实跑发现并修复五项真实缺陷：`lastval()` 在无 identity 序列会话中污染事务（改为仅对 identity 表调用并 savepoint 隔离）、并发初始化 `CREATE OR REPLACE FUNCTION` 竞态（`pg_advisory_xact_lock` 串行化）、`PRAGMA user_version` 返回文本导致迁移误判、`INSERT OR REPLACE` 仅支持静态主键表（改为动态读取 PG 主键）、显式 `BEGIN` 与 psycopg 隐式事务冲突告警。
- 清理：VM 内 Postgres 已停止，临时目录与冲突 Cellar 目录移入 VM `~/.Trash`；宿主临时包与脚本移入宿主废纸篓；`lume stop` 后 `utility-env`/`macos-base-clean` 均 stopped 且保留。证据见 `agent-gateway/.agent/plans/2027-01-02-remaining-sqlite-enterprise/evidence/`。

## 2027-01-02 投影扫描与清理性能隔离端到端（计划）

- Level: virtual-machine（L3 隔离实跑）。复用 Lume `utility-env`，不新建 VM、不删除镜像。
- 授权：用户 /goal「开始，改完 review(两轮)，虚拟机端到端验证，生产数据复制过去，实际跑！允许 LLM 调用」，覆盖 sandbox 默认「禁止复制生产数据/默认拒绝外联」；仅只读一致副本，宿主原件只读、哈希不变，不写生产、不重启生产服务。
- 被测：agent-gateway 当前工作树 `src/`、`contracts/`、`tests/`。
- 隔离对象：
  - 数据：宿主生产 `memory_sync.sqlite`（约 2.3 GB）经 SQLite 只读 backup 生成一致副本，传至 VM 独立目录；生产原件前后比对 mtime/size/SHA-256。
  - 端口与进程：VM 内独立 HOME 与隔离端口，不触达宿主 8613/9001 及运行中进程。
  - 凭据与网络：VM 内仅 dummy key；真实 LLM 若需调用则经宿主内存桥接反向隧道，生产密钥不落 VM 磁盘、不进仓库与日志。
- 验证路径：VM 内定向测试 → 生产副本 `prune_history(keep_days=5)` → 生产副本 `prune_history(keep_days=0)` 分批游标续跑与并发写锁探测 → `record_scan_seen_batch` 512 行实测 → 真实服务 `recall` 与 `expand_breakdown` 追踪、`websearch_engine` 诊断日志、上游 500 熔断/退避探针；记录命令、退出码与耗时。
- 拆除与残留检查：VM 临时目录与宿主临时目录移入各自废纸篓，桥接/隧道进程停止，`lume stop utility-env`；确认生产原件哈希与宿主端口无变化。
- 限制：不做真实 GUI 点击；真实模型输出存在偶发波动。

### 运行记录（2027-01-02）

- VM `utility-env`（SSH metadata=no，经 `SSH_ASKPASS` 密码认证直连 192.168.64.14）；宿主只读 backup 生成 `memory_sync.sqlite`（2.3 GB / 10,060,625 行）、`memory_graph.sqlite`（5,468 神经元 / 15,223 突触）、`qdrant_data`、`fastembed_cache` 一致副本传入 VM `/tmp/proj-perf-e2e`；生产配置脱敏为 dummy key，真实 LLM 经宿主内存桥接反向隧道 127.0.0.1:19199 提供。VM 依赖覆盖层对齐宿主锁文件（pydantic 2.14.4 / mcp 2.4.0 / mcp_types 2.4.0），未改 VM 全局环境。
- 定向 unittest 211 tests OK。生产副本 `vm_e2e.py` rc=0：`prune_history(keep_days=5)` 0.035s 删 10,000 行；`keep_days=0` 游标续跑 104 轮清空 865 扫描 / 10,036,166 行，单轮最大 0.278s，保留 1 running + 1 最新 complete；写锁下 `_connection()` 0.001s；512 行批量写入 0.003s 且幂等；真实 LLM `mimo-v2.6-flash` 返回「1+1等于2。」。
- 实跑发现并修复真实缺陷：`prune_history` 单批达 2000 行即 break，导致 `max_batches=5` 实际只跑 1 批；改为整轮 `call_started` 预算与多批推进，按实际删除行数判停滞，补回归测试 `test_prune_runs_multiple_batches_per_call`；修复后全门禁 rc=0（2837 tests OK, skipped=1）。
- 真实服务隔离 HOME 启动 memory-worker / scheduler-worker / edge（19051）：`/health` ready，MCP `recall` 命中 4 条生产副本结果，`retrieval_trace` 实测 `expand_breakdown={"hot":155.95,"cold":8.36,"edges":0.0,"associated":78.16,"embed":1.69}`；`web_search.websearch` 返回 3 条真实结果且诊断日志为合法 JSON（≤4096 字符）。
- 清理：VM 与宿主测试进程停止、桥接与隧道关闭，VM `/tmp/proj-perf-e2e` 与宿主临时目录分别移入各自废纸篓，`lume stop utility-env` 成功且 `utility-env`/`macos-base-clean` 均 stopped 保留；宿主 19199 无监听，8613/9001 为验证前既有进程。宿主生产 `agent-gateway.yaml` 哈希未变；生产 `memory_sync.sqlite` 在验证期间由运行中 gateway 自身扫描正常增长，本轮只读 backup 未写生产（state 中无本轮游标键）。
- 证据：`.agent/plans/2027-01-02-projection-scan-prune-perf/evidence/vm-e2e.md`。

## 2027-01-02 记忆体根因治理隔离端到端（计划）

- Level: virtual-machine（L3 隔离实跑）。复用 Lume `utility-env`，未新建或删除镜像；生产只读一致副本（Qdrant 冷/热层、图库 324 MB、notes/wiki 与 `.wiki-cache`、脱敏配置），无生产密钥落 VM。
- 授权：用户 /goal「开始，改完 review(两轮)，虚拟机端到端，实跑，允许调用真实 LLM」与「授权」，覆盖 sandbox 默认「禁止复制生产数据/默认拒绝外联」；复制与 `--apply` 仅作用于 VM 副本，生产原件只读。
- 隔离对象：VM 独立 HOME 与隔离端口（MCP 19051），真实 LLM 经单会话 SSH 反向隧道 `-R 19199:127.0.0.1:8613` 指向宿主 token-proxy，VM 内 `sk-dummy`，`mimo-v2.6-flash` HTTP 200。
- 验证路径与结果：`vm_e2e.py` 输出 `MEMORY_REMEDIATION_E2E_OK`（冷层 alive_source 0→1868、回滚再恢复 1868、anchors 3×384→265×768 维、`content_sha256` 不变）；`vm_service_e2e.py` 输出 `VM_SERVICE_E2E_OK`（`/health` ok、MCP recall 命中、`associated_detail` 实测 `soft_seeds 284.21ms` + `buffer_writeback 289.51ms`）。实跑中发现并修复 `repair_mixed_anchor_embeddings.py` 未配置模型回退 384 维的缺陷（`embedder_model_configured()` fail-closed）。
- 清理：VM 与宿主临时目录移入各自废纸篓、隧道进程停止，`lume stop utility-env` 后 `utility-env`/`macos-base-clean` 均 stopped 且保留。证据：`agent-gateway/.agent/plans/2027-01-02-memory-root-cause-remediation/evidence/vm-e2e.md`。

## 2027-01-02 缓存率预警、Wiki 检索与归档保留隔离端到端

- Level: virtual-machine（L3 隔离实跑）。复用 Lume `utility-env`（macOS 26.4、独立 HOME、隔离端口 18613/19198），未新建或删除镜像；无生产密钥、无外联、全合成数据。
- 隔离对象：操作系统、用户数据、`GATEWAY_HOME`、`GATEWAY_CACHE`、`NOTES_DIR`、`server.mesh.dataDir`、端口与用量/归档/笔记数据。
- 被测：当前工作树打包源码以 `PYTHONPATH` 注入 VM 与代理子进程（已断言加载路径），本地桩上游返回 Anthropic 消息。
- 验证结果：`vm_e2e.py` 输出 `VM_E2E_OK`——真实代理响应第二段含 `e2e-flash(缓存率<=90%)` 且无计价因子时不出现费用段；Mesh 收件箱 `MeshMessage` 与 Swift `MeshEnvelope` 结构一致、同日 `dedup_key` 唯一；WikiArm 仅命中 wiki 页、忽略笔记根普通文件；到期 `gateway_log` 生成 tar.gz + SHA-256 账本，`restore_archive.py --dry-run` rc=0，365 天到期移废纸篓；`pipeline_error_log.jsonl` 落 `GATEWAY_CACHE`。
- 手动触发：`manual_trigger.py` 输出 `MANUAL_TRIGGER_OK`（AlertRegistry → macOS 适配器投递嵌套 payload、归档 meta 含 365 天保留与 15 列、恢复预演 rc=0、账本修剪）。
- 实跑发现并修复：`MeshNotificationBridge` 原按扁平字段解析，与 Python `MeshMessage` 嵌套 `payload` 不匹配，会导致真实通知被当作损坏文件移废纸篓；已改为类型化 `Codable` 解码，Swift 测试夹具同步更新，宿主 372 个 Swift 测试 0 失败、`check-dynamic-access.py` 退出码 0。
- 清理：VM 与宿主临时目录、认证脚本均移入各自废纸篓，VM 端口 18613/19198 无监听；`lume stop utility-env` 成功，两 VM 均 stopped 保留。未覆盖真实 macOS 通知中心弹窗渲染与 GUI 点击。
- 证据：`agent-gateway/.agent/plans/2027-01-02-cache-alert-notes-wiki-archive/evidence/vm-e2e.md`。
