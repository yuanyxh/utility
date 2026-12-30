# 终端工作区

终端工作区由左侧工作区列表、主终端和多端子终端区域组成。所有会话交由 tmux 在私有 socket 上管理，退出应用后会话继续运行，再次打开时会自动重新附着。

## 前置条件

安装 tmux：

```bash
brew install tmux
```

未安装 tmux 时，打开终端窗口会显示空状态提示并发送一次系统通知。

## 显示与隐藏

- 按 `option+space`（`terminal.hotkey`）显示或隐藏终端窗口
- 也可以从菜单栏选择「终端」打开
- 默认启动时自动打开（`app.showTerminalOnLaunch: true`）
- 启动应用时若 `app.hideDockIcon: true`，终端窗口关闭后会隐藏 Dock 图标并切换为纯菜单栏形态；窗口打开时仍保留 Dock 图标与 `Cmd+Tab`

## 工作区

工作区是终端会话的分组，每个工作区有独立的工作目录。

| 操作 | 方式 |
| --- | --- |
| 切换工作区 | 点击左侧工作区列表 |
| 新建工作区 | 列表底部的「新建工作区」，可一次选择多个目录 |
| 重命名 | 在工作区列表中选择「重命名」 |
| 移除 | 「移除」；会结束该工作区的终端会话，但不会删除磁盘文件 |
| 调整顺序 | 在工作区列表中拖拽条目 |
| 在线状态 | 工作区主终端前台运行配置的 Agent CLI 命令时，条目右侧显示绿色圆点 |
| 新建子终端 | 主终端区域或子终端列表中的 `+` |
| 关闭子终端 | 子终端行上的 `×`，结束其进程 |

同一个目录不能重复添加为工作区。工作区列表与布局保存在 `~/.config/utility/workspaces.json`，终端会话元数据保存在 `~/.config/utility/terminal-sessions.json`。

工作区对应的项目路径会在启动、首次加载与增删工作区时自动登记到 `~/.config/utility/projects.json`，供项目图与 `project_lookup` / `project_impact` 使用。

## 终端交互

| 操作 | 动作 |
| --- | --- |
| `⌘←` / `⌘→` | 跳到行首 / 行尾 |
| `⇧⌘←` / `⇧⌘→` | 跳转并扩展选区 |
| 拖动鼠标 | 本地选择文本 |
| 滚轮 | 普通 shell 进入 tmux copy-mode；全屏 TUI 收到鼠标滚轮事件 |
| 点击通知 | 打开发出通知的会话 |

子终端底部状态栏显示当前 git 分支；分离头指针时显示短提交哈希，切换工作区或窗口重新聚焦时刷新。

## 通知

终端只对程序显式发出的通知信号（OSC 9 / 777）弹系统通知，不根据输出是否安静猜测任务结束：

- 同一会话 3 秒内最多弹出一条通知
- 只有「产生通知的会话本身处于焦点」时才抑制通知
- 未挂载到当前窗口的其他工作区会话通过 tmux pipe 输出持续解析，切换工作区后仍能收到通知

## 会话恢复

- 应用退出等于从 tmux detach，会话继续在后台运行
- 重新启动应用时根据 `terminal-sessions.json` 与存活会话恢复；主终端缺失时才重建，子终端按持久化顺序重新附着
- 设置 `terminal.restoreSessions: false` 可关闭恢复

## 配置

| 配置键 | 默认值 | 说明 |
| --- | --- | --- |
| `terminal.enabled` | `true` | 启用终端工作区 |
| `terminal.hotkey` | `option+space` | 显示或隐藏窗口；修改后重启生效 |
| `terminal.shell` | `''` | 使用的 Shell；空串使用 `$SHELL` |
| `terminal.workingDirectory` | `''` | 初始工作目录；空串使用用户主目录 |
| `terminal.fontSize` | `12` | 终端字号 |
| `terminal.maxSessions` | `20` | 最大会话数 |
| `terminal.restoreSessions` | `true` | 重启后恢复会话 |
| `terminal.alwaysOnTop` | `false` | 窗口始终置顶；修改后重启生效 |
| `workspace.agentCli` | `''` | 被 Mesh `service_start` 拉起时执行的 Agent 命令 |

## 与 Agent Mesh 协作

开启工作区协议后，每个工作区会注册为一张服务卡，其他工作区或远程 Agent 可以向它投递任务并拉起会话：

```bash
utility workspace enable --workspace <id> --start-command '/opt/homebrew/bin/claude --continue'
```

启动命令只在远程拉起新会话时执行；本地点击工作区始终打开普通 shell。详见[工作区协作](agent-mesh.md)。

## 常见问题

| 现象 | 原因与处理 |
| --- | --- |
| 窗口内显示缺少 tmux | 安装 tmux 后重新打开终端窗口 |
| 输入时窗口意外收起 | `option+space` 可能与输入法或空格键组合冲突，可在设置中换一个热键后重启 |
| 终端窗口被其他窗口盖住 | 开启 `terminal.alwaysOnTop` 并重启 |
| 关闭终端后所有窗口消失 | 属于设置 `app.hideDockIcon: true` 时的预期行为；再次按热键或点击 Dock 可恢复 |
