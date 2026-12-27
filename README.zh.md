# Utility

[English](README.md) | 简体中文

一个面向 macOS 的菜单栏效率工具，内置终端工作区、剪贴板历史、翻译与 OCR、拖拽暂存、RSS 日报、定时任务、模型代理和本地 AI 记忆能力。应用以 Swift 与 AppKit 编写。模型调用、MCP 记忆、检索、项目图与 HTTP 代理由独立 Python 能力层 [agent-gateway](https://github.com/demo-user/agent-gateway) 提供，应用将其作为子进程按角色启动。

## 主要能力

- **终端工作区**：基于 tmux 的多会话终端，应用退出后会话继续运行
- **剪贴板历史**：文本、文件、图片与富文本；按热键呼出并粘贴回上一个应用
- **翻译与 OCR**：翻译选中文本或屏幕区域，可编辑提示词
- **Stage 暂存**：把文件、文本或链接拖到屏幕左下角的小窗口，再拖入任意应用
- **RSS 日报**：订阅抓取、正文读取、质量评分、摘要与 Markdown 归档
- **定时任务**：5 字段 cron 触发器，支持 Shell、JavaScript、Python 或快捷指令
- **模型代理**：带用量记录、模型路由与 token 治理的本地反向代理
- **AI 记忆与项目图**：记忆、检索、网页读取、项目符号图与 Agent 协作 MCP 工具
- **菜单栏**：实时网速、服务状态、任务与 RSS 快捷入口

## 环境要求

- macOS 14 或更高版本
- 从源码构建需要 Swift 5.9+（Xcode Command Line Tools）
- AI 能力需要 Python 3.12+；终端工作区需要 `tmux`
- 翻译与 OCR 需要 OpenAI 兼容模型接口；OCR 还需要屏幕录制权限，选中文本翻译需要辅助功能权限

## 安装

推荐下载 Release 中的 DMG，将 `Utility.app` 拖入「应用程序」。也可以从源码构建：

```bash
git clone https://github.com/demo-user/utility.git
cd utility
swift build -c release
.build/release/utility &
```

首次启动执行初始化向导，引导导入旧数据并检测、安装缺失依赖。完整的安装方式、打包与权限说明见[安装与快速开始](docs/zh/getting-started.md)。

## 快速开始

| 默认热键 | 动作 |
| --- | --- |
| `cmd+shift+c` | 打开剪贴板历史 |
| `option+d` | 翻译选中文本 |
| `option+s` | 屏幕区域 OCR 并翻译 |
| `option+space` | 显示或隐藏终端工作区 |

把文件、文本选区或链接拖到屏幕左下角的 Stage 窗口即可暂存。热键可在设置中修改，修改后需重启应用生效。

## 配置

用户配置位于 `~/.config/utility/config.yaml`，首次启动时自动生成。按 `⌘,` 可在设置窗口中可视化修改全部选项，也可以在「通用 → 打开配置」中直接编辑 YAML。全部配置键、默认值与示例见[配置参考](docs/zh/configuration.md)。

## 文档

| 文档 | 内容 |
| --- | --- |
| [文档首页](docs/zh/README.md) | 全部文档入口 |
| [安装与快速开始](docs/zh/getting-started.md) | 环境、安装、首启、首次配置 |
| [配置参考](docs/zh/configuration.md) | 全部配置项与默认值 |
| [命令行参考](docs/zh/cli.md) | `utility` 子命令与示例 |
| [功能指南](docs/zh/README.md#功能指南) | 每个功能的详细用法与示例 |
| [文件与日志](docs/zh/reference/files-and-logs.md) | 数据、缓存、日志位置 |
| [架构](docs/zh/architecture.md) | 宿主与 AI 能力层的组成 |
| [跨仓契约](docs/zh/contracts.md) | 契约清单、生成物与同步流程 |
| [开发指南](docs/zh/development.md) | 构建、测试、打包与契约 |
| [故障排查](docs/zh/troubleshooting.md) | 常见问题与处理方式 |

## 许可

MIT，见 [LICENSE](LICENSE)。
