# 定时任务

定时任务可以按 Cron 自动运行，也可以只从菜单栏手动触发。任务定义在 `config.yaml` 的 `tasks` 数组，或在设置 → 定时任务中添加与编辑。

## 任务字段

| 字段 | 说明 |
| --- | --- |
| `name` | 任务名，需唯一且非空 |
| `trigger` | 5 段 Cron 表达式：分 时 日 月 周，例如 `0 10 * * *` |
| `exec` | 执行内容，见下方执行类型 |
| `enabled` | 是否启用，默认 `true`；关闭后仍可从菜单手动运行 |
| `mode` | `cron`（默认，按 Cron 运行并补跑错过的触发）或 `manual`（只能手动运行） |

Cron 使用系统本地时区。应用启动或从睡眠唤醒后会检查并在需要时补跑错过的 `cron` 任务。

## 执行类型

`exec` 可以写成对象 `{type, command}`，也可以写成字符串由系统推断。

| 类型 | 实际执行方式 |
| --- | --- |
| `sh` | `/bin/bash -c <command>` |
| `js` | `/usr/bin/osascript -l JavaScript -e <command>` |
| `py` | `/usr/bin/env python3 -c <command>` |
| `shortcuts` | `/usr/bin/shortcuts run <command>`（`command` 填快捷指令名称） |

字符串写法推断规则：

- 以 `.sh` 结尾或包含换行：`sh`
- 以 `.js` 结尾或包含 `Application(`：`js`
- 以 `.py` 结尾或包含 `def `、`import `：`py`
- 其他单行字符串：`shortcuts`（快捷指令名称）

推荐在涉及路径或复杂命令时显式写 `{type, command}`。

## 示例

每天 18:00 运行脚本：

```yaml
tasks:
  - name: daily-report
    trigger: '0 18 * * *'
    exec:
      type: sh
      command: /Users/example/scripts/daily-report.sh
    enabled: true
    mode: cron
```

工作日 09:00 运行快捷指令：

```yaml
tasks:
  - name: morning-shortcut
    trigger: '0 9 * * 1-5'
    exec:
      type: shortcuts
      command: Morning Setup
    enabled: true
    mode: cron
```

只手动运行的清理任务：

```yaml
tasks:
  - name: cleanup-temp
    trigger: ''
    exec:
      type: sh
      command: rm -rf /tmp/example-*
    enabled: true
    mode: manual
```

## 手动运行

菜单栏 →「任务」子菜单列出全部启用的任务（包括内置任务）：

- 点击任务名开始运行
- 运行中再次点击同一任务会终止其进程
- 运行结束后弹出成功或失败通知；失败时通知中显示错误摘要

## 内置任务

内置任务不在 `tasks` 中配置，由对应功能开关管理：

| 任务名 | 触发条件 | 行为 |
| --- | --- | --- |
| `mcp-summary` | `mcp.enabled` 且 `mcp.summaryEnabled` | 每天 `mcp.summaryHour` 执行记忆总结，日志见 `~/.cache/utility/summarize.log` |
| `rss-daily` | `rss.daily.enabled` | 按 `rss.daily.cron` 执行 `utility rss --digest --fetch`；`cron` 为空时只能手动 |

## 环境与路径注意事项

- 任务进程继承启动 Utility 的 GUI 环境，`PATH` 不包含 Homebrew 等目录；命令中依赖外部可执行文件时请写**完整路径**（例如 `/opt/homebrew/bin/claude`）或在脚本开头自行设置 `PATH`
- `sh` 任务不继承 MCP 服务与代理进程的私有环境变量；需要访问模型服务时通过配置或命令行参数显式指定
- 任务执行状态持久化在 `~/.config/utility/data.sqlite`，用于补跑判断与菜单状态展示

## 排查

| 现象 | 处理 |
| --- | --- |
| 任务没有自动触发 | 确认 `enabled: true`、`mode: cron`、Cron 表达式为 5 段，且应用正在运行 |
| 任务报 command not found | 把命令改为完整路径，或在脚本中导出 PATH |
| 同一时刻重复触发 | 检查是否同时存在同名的用户任务与内置任务 |
