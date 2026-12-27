# 安装与快速开始

本文面向第一次使用 Utility 的读者，介绍环境要求、安装方式、首次启动流程与最小配置。完成后你会得到一个可用的菜单栏应用、终端工作区与可选的 AI 能力。

## 环境要求

| 依赖 | 要求 | 用途 |
| --- | --- | --- |
| macOS | 14 或更高版本 | 运行应用 |
| Xcode Command Line Tools | 提供 Swift 5.9+ 与 `swift` 命令 | 从源码构建 |
| Python | 3.12 或更高版本 | 运行 `agent-gateway` 能力层 |
| tmux | 任意版本 | 终端工作区与会话保持 |
| Homebrew | 可选 | 由初始化向导自动安装缺失依赖 |
| OpenAI 兼容模型接口 | 可选 | 翻译、OCR 翻译、记忆总结、RSS 日报 |

系统会按需申请以下权限：

- **屏幕录制**：OCR 取词需要读取屏幕画面
- **辅助功能**：从其他应用获取选中文本
- **通知**：任务完成、消息与后台事件提醒

## 安装方式

### 方式一：下载 DMG（推荐）

下载 Release 中的 `Utility-<版本>.dmg`，打开后把 `Utility.app` 拖入「应用程序」并启动。打包版本会在首次启动时把内置的 `agent-gateway` wheel 安装到 `~/.config/utility/mcp-venv`。

### 方式二：从源码构建

```bash
git clone https://github.com/demo-user/utility.git
cd utility
swift build -c release
.build/release/utility &
```

从源码直接运行时有以下行为：

- 如果同级目录存在 `../agent-gateway`，AI 能力层默认使用其 `src/agent_gateway` 源码（通过 `PYTHONPATH` 注入），修改源码立即生效
- 设置 `UTILITY_GATEWAY_USE_WHEEL=1` 后改为使用 `~/.config/utility/mcp-venv` 中已安装的 wheel，用于在本地验证打包路径：

```bash
UTILITY_GATEWAY_USE_WHEEL=1 .build/debug/utility
```

### 方式三：自行打包

```bash
SIGNING_IDENTITY=<证书名或 SHA1> bash scripts/package-utility.sh
```

脚本会执行 clean release 构建、同步 gateway wheel 与契约资源、签名并生成 `Utility-<版本>.dmg`。`VERSION` 文件是唯一版本来源，每次打包自动递增 patch 号。未设置 `SIGNING_IDENTITY` 时脚本会要求提供签名身份。打包细节与公证命令见[开发指南](development.md)。

## 首次启动

当 `~/.config/utility/config.yaml` 不存在时，应用会打开初始化向导，顺序为「导入配置 → 检查依赖 → 安装依赖 → 完成」：

1. **导入配置**：可以跳过；也可以选择从旧机器导出的 ZIP（见[数据迁移](guides/migration.md)），按需改写外部目录并选择同名文件策略
2. **检查依赖**：逐项检查 Xcode 命令行工具（可选）、Homebrew、Python 3.12+、tmux、gateway wheel 与 Python 依赖、嵌入模型、重排模型
3. **安装依赖**：确认后按顺序安装缺失项。Homebrew 通过 Terminal 执行官方脚本；其余步骤由应用执行并输出 `[Setup]` 日志
4. **完成**：配置与依赖就绪，进入主界面

首次启动后，应用会把内置 wheel 安装进 `~/.config/utility/mcp-venv`，随后按 `memory-worker → scheduler-worker → gateway-edge` 的顺序启动服务；模型代理默认关闭，开启后启动 proxy 进程。

## 最小配置

按 `⌘,` 打开设置窗口，或直接编辑 `~/.config/utility/config.yaml`。常用最小配置示例：

```yaml
# 直连模型：翻译、OCR 翻译与每日记忆总结使用
ai:
  baseURL: 'https://api.example.com'
  apiKey: 'sk-your-key'
  model: 'your-model'

# 终端工作区（默认开启，需要 tmux）
terminal:
  enabled: true
  hotkey: option+space

# MCP 记忆服务（默认开启）
mcp:
  enabled: true
  port: 0            # 0 表示自动选择空闲端口
```

修改 `mcp.*` 或 `modelProxy.*` 后，从菜单栏对应菜单选择「重启服务」；修改热键、`terminal.alwaysOnTop` 后需要重启应用。

如果只想让模型流量经过本地代理，参考[模型代理](guides/model-proxy.md)配置 `modelProxy`。

## 验证安装

1. 菜单栏出现网速指示，菜单中显示 MCP 服务状态为「运行中」
2. 运行命令行检查：

```bash
"$(swift build --show-bin-path)/utility" setup-check
```

输出逐项列出 `xcode`、`homebrew`、`python`、`tmux`、`gateway`、`embedder`、`reranker` 的状态。

3. 查看网关边缘服务端口与健康状态：

```bash
cat ~/.config/utility/runtime/gateway-edge.json
curl http://127.0.0.1:9001/health
```

端口以运行文件中的 `port` 为准；默认从 `9001` 起自动选择空闲端口。

## 默认热键

| 热键 | 功能 | 配置键 |
| --- | --- | --- |
| `cmd+shift+c` | 剪贴板历史 | `clipboard.hotkey` |
| `option+d` | 翻译选中文本 | `translation.hotkey` |
| `option+s` | OCR 取词并翻译 | `translation.hotkeyOCR` |
| `option+space` | 显示或隐藏终端工作区 | `terminal.hotkey` |

热键格式为修饰键加单个字母或常用符号，修饰键支持 `cmd`、`option`、`shift`、`ctrl`，例如 `cmd+shift+v`、`option+t`。热键只在启动时注册，修改后需重启应用。

## 下一步

- 按功能查看[功能指南](README.md#功能指南)
- 调整全部选项见[配置参考](configuration.md)
- 接入 AI 客户端见 [AI 记忆与 MCP](guides/ai-memory.md) 与 [模型代理](guides/model-proxy.md)
- 遇到问题见[故障排查](troubleshooting.md)
