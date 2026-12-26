# 组件总览（宿主侧）

> 从 `AGENTS.md` 分层迁出（2026-11-03），内容逐字保留。
> 修改对应模块前先读本文件；`AGENTS.md` 只保留常驻不变量。

## 目录分层

- `Sources/Core/` 只放 Foundation 与跨模块共享契约，禁止 `import AppKit/Cocoa/SwiftUI/WebKit`（`scripts/check-architecture.py` 静态校验）。
- `Sources/Platform/` 放无视图的平台适配与 UI 契约：`PasteHelper.swift`（`schedulePaste`/`cgEventPaste`）、`SelectedTextService`、`HotkeyManager`、`PasteboardImageTypes`、`PanelProtocol`、`AppWindowRegistry`、`WindowPositioning`；领域目录可依赖 Platform，不得反向依赖 `Sources/App`。
- `Sources/App/` 放应用装配与 UI：`AppDelegate`、设置窗口、`App/UI` 下的菜单栏/面板栈/快捷键路由。
- 领域目录（`Workspace`、`Terminal`、`Stage`、`Clipboard` 等）各自持有领域逻辑与视图。

## 核心组件

| 组件 | 职责 |
|------|------|
| `AppDelegate` | 入口：注册 hotkey、初始化管理器 |
| `EventBus` | 线程安全 pub/sub（类型化 `EventKey<Payload>` 键，handler 在发布线程同步执行） |
| `ConfigManager` | YAML 配置加载/热重载 |
| `MenuBarManager` | NSStatusItem + NSMenu |
| `HotkeyManager` | Carbon RegisterEventHotKey |
| `PanelManager` | 栈结构面板生命周期：注册/弹出/关闭/焦点追踪 |
| `KeyDispatcher` | 责任链键盘事件派发：栈顶→栈底→系统 |
| `PanelProtocol` | 面板统一协议：panelID / showPanel / closePanel / handleKeyEvent |
| `SSEParser` | SSE 帧解析器：`data:` 行 → content delta 回调 |
| `ClipboardPanelController` | 剪贴板面板 + clipboardStorage + clipboardWatcher（自管生命周期） |
| `TranslationPanelController` | 翻译面板 + 选中文本获取 |
| `StageWindowController` | Stage 暂存窗口 + StageDropMonitor（自管注册） |
| `TaskScheduler` | Timer + cron + 系统唤醒检测（含内部任务注册与 `TaskStatusSnapshot` 状态契约） |
| `MemorySnapshotService` | Qdrant 记忆快照导出/校验/恢复、延迟恢复标记与 gateway CLI/server 回退 |
| `TaskExecutor` | 外部脚本执行（sh/js/py/shortcuts） |
| `TaskStateDB` | GRDB 任务状态持久化 |
| `MCPProcessManager` | 多角色服务编排：经 `GatewayProcessSupervisor` 聚合 memory-worker/scheduler-worker/gateway-edge 状态并广播/预检 |
| `GatewayProcessSupervisor` | 启动顺序、角色独立崩溃重启上限、聚合状态与 `stopAndWait()` 全量回收 |
| `PythonHealthProbe` | HTTP/UDS/注入式健康探测与 Unix socket IPC 客户端（`HTTPPythonHealthProbe`/`UDSPythonHealthProbe`） |
| `PythonScriptRunner` | py 脚本统一入口：venv 路径 / env 构造（baseEnvironment+overrides）/ shell 命令 |
| `GatewayClock` | 全局 UTC RFC3339 毫秒时间与 `rt_` trace ID 生成 |
| `Gateway*Contract` | 由 gateway 契约生成的只读常量（memory/runtime/domain/conventions/config/schema/工具目录） |
| `FileSupport` / `PromptPlaceholders` | 共享相对路径、SHA-256、目录统计与提示词占位符解析 |
| `PythonDaemon` | 参数化常驻 Python 进程守护：角色配置、启动/崩溃重启/健康探测/停止（supervisor 与 `TokenProxyManager` 共用） |
| `TokenProxyManager` | token_proxy.py 服务编排：State 语义/EventBus 广播/providers 路由；进程生命周期委托 `PythonDaemon` |
| `MCPMenuManager` | MCP 服务状态独立菜单栏管理（app 内部分离） |
| `WorkspaceMeshCoordinator` | 工作区服务卡注册/注销 + 30s 心跳；门控 `MeshGate`（mcp.enabled + gateway 可用） |
| `WorkspaceInboxWatcher` | 1s 轮询工作区 inbox；control 消息拉起工作区，其余转本地通知 |
| `MeshClient` | 网关 `/mesh/*` HTTP 客户端（注册/心跳/发送/列表） |
| `GraphScanner` | 项目调用图客户端：启动 `sync` 对账、文件事件增量、租户状态目录 `projects/<sha256(realpath(project_root))[:16]>/graph.sqlite` 由 gateway 写入 |
| `FileWatcher` | FSEvents 文件监控 + 3s 防抖，把变更镜像到图库 |
| `NotificationManager` | 本地通知 |
| `Translator` | OpenAI 兼容 API 翻译 |
| `OCRService` | Vision 帧捕获 + 文本识别 |
| `AppDatabase` | GRDB DatabaseQueue 单例 |
| `PasteHelper.swift` | 粘贴到目标 app（`schedulePaste`/`cgEventPaste`） |
| `SelectedTextService` | AX Accessibility + 剪贴板兜底选中文本获取 |

## 并发约定

- `Task?.cancel()` + `guard isCancelled` 模式
- 翻译用序列计数器（`translationSeq`）拒绝 stale 回调

## 内存基线

| 指标 | 值 |
|------|-----|
| RSS（空闲） | ~76 MB |
| Physical footprint（空闲） | ~22.5 MB |
| Physical footprint（回收后） | ~18.9 MB |
| Heap nodes | ~44,770 / ~6.8 MB |
| 粘贴后稳定 | ~30.4 MB（不再增长） |
| 粘贴方案 | NSTask + osascript，零 NSAppleScript 内存分配 |
