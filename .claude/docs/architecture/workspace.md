# 终端工作区（WorkspaceCoordinator）

> 2026-11-20 收敛为纯终端布局：删除文件树、Git 面板、编辑器、语法高亮与预览。改布局、窗格或持久化前先读本文件。

## 组件与职责

| 组件 | 位置 | 职责 |
|---|---|---|
| `WorkspaceCoordinator` | `Sources/Workspace/` | 唯一装配入口（`static shared`）：协调文档、会话、窗口与 Mesh，对外提供 `showWindow()` / `toggleWindow()` / `shutdown()` / `state` / `observer` |
| `WorkspaceState` | `Sources/Workspace/` | `WorkspaceState`、`WorkspaceSessionSummary` 与 `WorkspaceStateObserving` 契约 |
| `WorkspaceDocumentController` | `Sources/Workspace/` | 持有 `document` / `storedByID`、`WorkspaceStore` / `TerminalSessionStore`；加载、恢复计划、CRUD、协议重载，无 UI 依赖 |
| `WorkspaceSessionRuntime` | `Sources/Workspace/` | 持有 `mountedSessions`、tmux 后端、通知 tap、`viewSize`；挂载/分离、启动顺序、退出清理、工作目录刷新 |
| `WorkspaceNotificationPresenter` | `Sources/Workspace/` | 通知 3 s 同 id 去重、聚焦抑制与发布 |
| `WorkspaceWindowRouter` | `Sources/Workspace/` | 窗口控制器创建与 show/toggle 生命周期接线 |
| `WorkspaceMeshService` | `Sources/Workspace/` | Mesh 服务卡刷新、2 s 重试/30 s 状态/协议定时器与 30 次重试上限 |
| `WorkspaceMeshCommandRouter` | `Sources/Workspace/` | inbox 消息解析、control start、task/reply 队列、15 s token 与 agent 启动 |
| `WorkspaceProtocolWatcher` | `Sources/Workspace/` | 2 s 轮询磁盘 `protocol` 变更并通知刷新 |
| `WorkspaceDocument` / `Workspace` / `WorkspaceStore` | `Sources/Workspace/` | 工作区数据模型；`WorkspaceStore` 持文件锁串行读写并在保存时合并 `protocol` |
| `WorkspaceRestorePlan` | `Sources/Workspace/` | 按 live session id 计算恢复计划（主终端缺失才重建） |
| `WorkspaceWindowController` | `Sources/Workspace/` | 窗口与三栏布局接线 |
| `WorkspaceSidebarView` | `Sources/Workspace/` | 工作区列表：切换 / 多选新建 / 重命名 / 移除 / 拖拽排序 / 在线标记 |
| `TerminalHostView` / `SubTerminalPane` | `Sources/Workspace/` | 主终端；子终端内容 + 竖向列表 + 分支状态栏 |
| `GitService` | `Sources/Workspace/` | 只读 `branch()`，供状态栏使用 |

旧的 `TerminalManager`、`TerminalWindowController` 已删除，`WorkspaceCoordinator` 是唯一装配入口。

## 状态层与窗格

- `WorkspaceStateStore`（`Sources/Workspace/State/`）是唯一 UI 状态源：`update` 先比对再通知，`observe` 返回 UUID 令牌；控制器把快照分发给所有 `WorkspacePanel.render`。
- `WorkspaceSnapshot` 只含 `terminals`（主会话 id、子会话摘要、选中子会话、分支），全部 `Equatable`，未变化的更新不触发通知。
- 窗格（`TerminalHostView`、`SubTerminalPane`）实现 `WorkspacePanel`：`panelID`、`focusTarget`、`render(_:)`。控制器按固定数组统一分发，窗格不自行订阅 store。
- `render` 内禁止同步阻塞 IO、禁止 `store.update`。分支由控制器 `refreshBranch()` 异步取数后写快照。
- 窗格内部只保留与视图绑定的临时缓冲。

## 与浮动面板的区别

- 「面板协议」指 `Sources/Platform/PanelProtocol.swift` + `PanelManager` 管理的**浮动面板栈**：剪贴板、翻译等接入该接口，`PanelManager` 是唯一 show/close 入口，栈顶优先，Stage 不入栈；面板零引用 `PanelManager`，只经 `EventBus` 发 requestShow/requestClose。
- 工作区窗格是同一窗口内的常驻视图，走 `WorkspaceStateStore` + `WorkspacePanel`，**不接入** `PanelManager`、不参与栈管理。

## 列表交互（工作区列表 / 子终端列表）

- 工作区列表选中样式绑定 `selectedWorkspaceID` 状态：`selectionHighlightStyle = .none`，行视图在 `drawBackground` 按绑定状态绘制，不依赖 AppKit 行选中；`allowsEmptySelection = false`，选中变化仍通过 delegate 上报，空选中会恢复状态选中行。子终端列表继续用 `allowsEmptySelection = true` + `PersistentSelectionTableView`（`clickedRow < 0` 直接 return）忽略空白点击。
- 选中底色由行视图自己画：点列表后焦点交给终端，列表失去 first responder，用 AppKit 默认绘制会立刻从强调蓝变灰。窗口不是 key 时才用 `selectionInactive`，key 状态变化时重绘行。选中行的文字、图标与行内 `NSButton`（子终端关闭 x）同时转 `selectionText`，取消时按记录的基色还原。
- 工作区在线标记：`WorkspaceState.onlineWorkspaceIDs` 由 `WorkspaceCoordinator` 用 `MeshAgentState.isRunning` 判定——主 tmux 会话存活且前台进程等于工作区有效启动命令（`protocol.startCommand` → `workspace.agentCli`）的可执行名才在线，仅会话存活不算；在线时行右侧垂直居中显示 8pt 绿色实心圆点。状态变化、窗口重新成为 key 以及窗口可见时 2 s 轮询（`WorkspaceSessionRuntime.onPoll`，仅集合变化才通知）时刷新。
- 拖拽排序：工作区列表注册私有 pasteboard 类型，`WorkspaceSidebarView` 提供 `dragImageBuilder`，`PersistentSelectionTableView.dragImageForRows` 按行数据绘制拖拽图片并在透明画布上以初始点击点为中心对齐光标；`tableView(_:draggingSession:willBeginAt:forRowIndexes:)` 再按当前光标坐标显式重设 `NSDraggingItem` 的 `draggingFrame`，避免 AppKit 默认偏移；`acceptDrop` 回调 `WorkspaceCoordinator.reorderWorkspaces(ids:)`，经 `WorkspaceDocumentController.reorderWorkspaces` 重排并持久化 `workspaces.json`；未知或缺失 id 忽略，未列出的条目按原顺序追加。
- 新建工作区支持 `NSOpenPanel` 多选目录，`WorkspaceCoordinator.createWorkspaces(paths:)` 批量创建并只挂载最终选中的工作区；重复目录跳过并通知。
- 所有 `NSScrollView` 使用 `OverlayScrollView`，避免列表常驻滚动轨道。
- 列表作为 `NSScrollView` 的 documentView 必须用 autoresizing（`autoresizingMask = [.width]`，不关闭 `translatesAutoresizingMaskIntoConstraints`），否则「能显示但滚不动」。

## 光标（手型）

- `NSTrackingArea` 的 `owner` **必须是视图自身**；用独立对象作 owner 时区域装上但 `cursorUpdate` 回调为 0（实测 0 次 vs 行视图自身 759 次）。
- 只处理 `cursorUpdate` 会在鼠标继续移动时被重置；必须同时处理 `.mouseMoved` + `mouseMoved(with:)`。
- 验证必须模拟滑动路径（多次 `mouseMoved` + 截图连光标），直接 `CGWarpCursorPosition` 会掩盖问题。

## 存储

- 工作区状态：`~/.config/utility/workspaces.json`，含 `workspaces`、`selectedWorkspaceID`、`layout`（`sidebarWidth`、`rightPaneWidth`）；无 v1→v2 迁移与备份逻辑。
- App 与 CLI 是两个写者：写盘经 `WorkspaceStore` 对 `workspaces.json.lock` 加 `flock`，锁内重读磁盘。字段所有权：App 拥有除 `protocol` 外的全部字段，`save` 合并磁盘最新 `protocolConfig`（磁盘损坏先隔离再抛错，不覆盖）；CLI `workspace enable/disable` 走 `updateProtocol(matching:mutate:)` 只改 `protocol`，不改 App 字段；`WorkspaceProtocolWatcher` 经 `WorkspaceDocumentController.reloadProtocols()` 每 2 s 合并磁盘 `protocol`。锁文件是运行时产物，不进归档。
- 项目注册表：`WorkspaceProjectRegistry` 在应用启动、首次加载与工作区增删时把现有且存在的工作区路径镜像到 `~/.config/utility/projects.json`（`projects.lock` 独占 `flock`，原子写，`root` 为 `realpath`，`project_id` 为工作区 id（不含 `scope_id`；旧文件中的 `scope_id` 加载时忽略、写回不保留））；保留手工登记条目，同路径已有条目时不重复添加，删除工作区只移除同 id 的自动条目，损坏注册表拒绝覆盖。
- 会话元数据：`~/.config/utility/terminal-sessions.json` 只存 `id`/`title`/`cwd`/`createdAt`（见 `terminal.md`）。

## 会话与恢复

- 每个工作区一个主 tmux 会话加若干子会话；后端只有 tmux，见 `terminal.md`。
- 恢复时用 `WorkspaceRestorePlan`：按 `liveIDs` 判断会话是否存活，主终端缺失才重建，子会话按持久化顺序重新附着。
- 后端不可用时 `restoreIfNeeded()` 保持 `didRestore=false`，后续调用会重试；恢复完成前 `persist` 保留未恢复会话元数据，恢复后按文档引用裁剪。
- 子终端底部 22pt 状态栏显示 `git branch --show-current`，detached HEAD 回退短 hash；刷新时机为工作区切换与窗口重新成为 key。

## 窗口布局

- 三栏 `NSSplitView`：工作区列表（默认 220，最小 180）、主终端（吸收窗口缩放）、子终端区域（默认 580，最小 320），子终端内部为「内容 + 180pt 竖向列表」。
- `WorkspaceSplitView` 的 minimums 顺序与插入顺序一致；窗口最小尺寸 1120×680。
- 拖动分隔条 300ms 去抖后写入 `layout`，重启按 `applyLayoutIfNeeded` 恢复。

## 已知限制

- 工作区只挂载当前选中的工作区，其余工作区的 tmux 会话保持运行但不渲染。
