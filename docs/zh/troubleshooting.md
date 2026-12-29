# 故障排查

本文按现象列出常见原因与处理方式。排查前建议先查看日志（位置见[文件与日志](reference/files-and-logs.md)）：

```bash
tail -n 100 ~/.cache/utility/debug.log
tail -n 100 ~/.cache/utility/server-gateway-edge-local.log
tail -n 100 ~/.cache/utility/server-memory-worker-local.log
```

## 安装与首次启动

| 现象 | 可能原因 | 处理 |
| --- | --- | --- |
| 应用启动即崩溃，提示 `unable to find bundle named utility_utility` | 打包时资源 bundle 缺失 | 使用 `package-utility.sh` 重新打包；确认 `swift build --show-bin-path` 下存在 `utility_utility.bundle` |
| 初始化向导提示缺少依赖 | 未安装 Homebrew / Python 3.12+ / tmux | 按向导安装；Homebrew 会在终端中执行官方脚本，完成后点击「重新检测」 |
| 首次启动后 MCP 不可用 | wheel 安装失败 | 查看菜单栏 MCP 状态与 `~/.cache/utility/debug.log`；移走损坏的 `~/.config/utility/mcp-venv` 后重启应用重试 |
| 模型下载失败 | 网络不可达或代理未生效 | 在设置中开启系统代理后重试初始化向导，或手动准备模型缓存目录 |

## 热键、权限与面板

| 现象 | 可能原因 | 处理 |
| --- | --- | --- |
| 热键无反应 | 缺少辅助功能权限、组合键冲突或刚修改未重启 | 授予辅助功能权限；换一个组合键；修改热键后重启应用 |
| OCR 能框选但没有结果 | 缺少屏幕录制权限 | 系统设置 → 隐私与安全性 → 屏幕录制 → 勾选 Utility → 重启应用 |
| 翻译面板提示「未设置模型」 | 未配置 `ai.model` | 在设置 → 通用 → AI 模型接口中填写模型名称并保存 |
| 翻译面板提示「请先启用模型代理」 | 模型代理未启用 | 启用模型代理并配置可匹配该模型的提供方 |
| 快捷键 `option+space` 不能呼出终端 | 与输入法或空格键冲突 | 在设置 → 终端中更换热键并重启应用 |
| 热键配置后提示解析失败 | 键名不受支持或格式错误 | 使用 `cmd`/`option`/`shift`/`ctrl` 加字母或常用符号，例如 `option+t` |

## 终端工作区

| 现象 | 可能原因 | 处理 |
| --- | --- | --- |
| 终端窗口显示缺少 tmux | 未安装 tmux | `brew install tmux` 后重新打开终端窗口 |
| 终端无响应或无历史会话 | tmux 会话异常 | 在终端中运行 `tmux -L utility ls` 查看会话；必要时关闭对应会话后重建 |
| 终端窗口失焦后立即弹回 | 应用处于常规模式并设置了自动恢复 | 常规模式不会自动弹回；若为纯菜单栏模式，该行为用于避免被其他窗口遮挡 |
| 输入时窗口意外收起 | 全局热键 `option+space` 与输入法组合冲突 | 更换热键后重启 |

## MCP 与 AI 能力

| 现象 | 可能原因 | 处理 |
| --- | --- | --- |
| 菜单栏显示 MCP「降级」或「崩溃」 | 某个角色异常退出 | 从菜单栏「MCP 服务 → 重启服务」；查看 `server-memory-worker-local.log`、`server-scheduler-worker-local.log`、`server-gateway-edge-local.log` |
| 服务存活但请求超时 | 旧进程占用端口或进程卡住 | 重启服务；用 `lsof -nP -iTCP -sTCP:LISTEN` 查看监听端口及占用进程 |
| 客户端无法连接 MCP | 端口 / 地址错误或客户端配置了错误路径 | 读取 `~/.config/utility/runtime/gateway-edge.json` 中的 `port`，使用 `http://127.0.0.1:<port>/mcp` |
| 文档要求重启 MCP 后仍不生效 | 只保存了配置，未重启服务 | 菜单栏 → MCP 服务 → 重启服务 |
| 记忆检索结果明显变差 | 更换了嵌入模型但旧向量与质心未重建 | 换回原模型，或备份后按 gateway 仓脚本重建向量与质心 |
| 想关闭召回重排 | — | 设置环境变量 `RECALL_RERANK=0` 后重启 MCP 服务 |

## 模型代理

| 现象 | 可能原因 | 处理 |
| --- | --- | --- |
| 菜单显示代理「未启用」 | 未开启或 `providers` 为空 | 设置 `modelProxy.enabled: true` 并至少配置一个提供方 |
| 菜单显示「崩溃」或启动失败 | 未配置 `classifierModel` | 启用代理时必须在设置中填写分类器模型 |
| 客户端报连接被拒 | 代理未运行或端口错误 | 确认运行中；读取 `~/.config/utility/runtime/proxy.json` 的 `port` 更新客户端 base URL |
| 上游返回 4xx/5xx | 提供方地址、密钥或协议格式不匹配 | 核对 `url`、`apiFormat`、`apiKey` 与 `models`；查看 `token_proxy-token-proxy-local.log` |
| 第三方模型不在选择器中 | Claude Code 会过滤 `/v1/models` 结果 | 直接使用 `/model <模型名>` 指定 |
| 回复末尾没有注记 | `/raw`、分类器请求、工具调用轮或单个 JSON 对象回复 | 属预期行为；检查 `responseAnnotationEnabled` 是否为 `true` |

## RSS 与定时任务

| 现象 | 可能原因 | 处理 |
| --- | --- | --- |
| 定时任务没有触发 | 任务未启用、模式为手动或 Cron 表达式错误 | 检查 `enabled`、`mode` 与 5 段 Cron；确认应用运行中 |
| 任务报 `command not found` | GUI 进程继承的 PATH 不含 Homebrew 等目录 | 在命令或脚本中使用完整路径，或在脚本中设置 PATH |
| RSS 没有生成日报 | 未配置订阅源或开关关闭 | 设置 `rss.daily.enabled: true` 并添加 `rss.feeds`；运行 `utility rss --digest --fetch` 查看错误 |
| RSS 条目大量被过滤 | 质量分数未达阈值 | 查看日报中分组原因；调整 `rss.daily.quality.threshold` 或 `filterTypes` |
| 全部订阅抓取失败 | 网络或订阅源不可用 | 检查网络与代理；命令退出码为 1 时标准错误会输出原因 |
| 部分订阅抓取失败 | 个别订阅源暂时不可用 | 日报仍会生成并在标题下方提示块标注失败数；命令退出码 1、任务记失败并通知，查看 `~/.cache/utility/rss_daily.log` |

## 数据与迁移

| 现象 | 可能原因 | 处理 |
| --- | --- | --- |
| 导入被拒绝，提示快照缺失或不完整 | 导出时未包含记忆快照或快照校验失败 | 在源设备重新导出，勾选记忆范围并确保导出完成 |
| 导入被拒绝，提示嵌入模型不一致 | 目标机器配置的嵌入模型与快照不同 | 切换为目标一致模型，或重新导出快照 |
| 导入后外部目录找不到 | 目标路径不存在 | 导入时改选目录（`--remap notes=...`）或在向导中选择目标 |
| 导出被中止 | 超过体积、文件数或时间限制 | 缩小范围（例如取消 `usage`）后重试 |
| 设置保存后 YAML 注释丢失 | 设置窗口会整份重写配置 | 需要保留注释时直接编辑 `config.yaml` 并用「打开配置」的校验保存 |

## 日志与诊断命令

```bash
cat ~/.config/utility/runtime/gateway-edge.json
cat ~/.config/utility/runtime/proxy.json
curl http://127.0.0.1:9001/health
curl http://127.0.0.1:8613/health
lsof -nP -iTCP -sTCP:LISTEN | head
"$(swift build --show-bin-path)/utility" setup-check
```

如果问题需要进一步定位，可以在 `~/Library/Logs/Utility/` 与 `~/.cache/utility/` 中收集对应角色的日志，并附上复现步骤与配置中的相关片段（不要包含 API 密钥）。
