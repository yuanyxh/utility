# Utility 文档

## 开始使用

| 文档 | 适用读者 | 内容 |
| --- | --- | --- |
| [安装与快速开始](getting-started.md) | 首次使用 | 环境要求、安装方式、初始化向导、首次配置与验证 |
| [配置参考](configuration.md) | 调整行为 | 全部配置键、默认值、设置窗口与示例 |
| [命令行参考](cli.md) | 脚本与自动化 | `utility` 全部子命令与参数 |

## 功能指南

| 功能 | 文档 | 一句话说明 |
| --- | --- | --- |
| 菜单栏与网速 | [guides/menu-bar.md](guides/menu-bar.md) | 菜单栏入口、服务状态、网速显示与开机自启 |
| 剪贴板历史 | [guides/clipboard.md](guides/clipboard.md) | 记录复制内容，用热键呼出并粘贴 |
| 翻译与 OCR | [guides/translation-ocr.md](guides/translation-ocr.md) | 选中文本翻译与屏幕区域取词翻译 |
| Stage 暂存 | [guides/stage.md](guides/stage.md) | 屏幕左下角暂存窗口，拖入拖出 |
| 终端工作区 | [guides/terminal-workspace.md](guides/terminal-workspace.md) | tmux 会话、多工作区、子终端与快捷键 |
| 定时任务 | [guides/scheduled-tasks.md](guides/scheduled-tasks.md) | Cron 任务、执行类型与内置任务 |
| RSS 日报 | [guides/rss.md](guides/rss.md) | 订阅抓取、质量评分、摘要与归档 |
| 模型代理 | [guides/model-proxy.md](guides/model-proxy.md) | 本地代理、模型路由、token 治理与用量 |
| Claude 安全分类器 | [guides/local-classifier.md](guides/local-classifier.md) | 自定义 Claude Code 安全分类请求的本地判定规则、判定条件与示例配置 |
| 模型计费 | [guides/model-pricing.md](guides/model-pricing.md) | 按模型配置计费公式、按天用量与费用、响应尾注费用 |
| AI 记忆与 MCP | [guides/ai-memory.md](guides/ai-memory.md) | 接入 MCP 客户端、记忆工具、笔记与每日总结 |
| 项目依赖图 | [guides/project-graph.md](guides/project-graph.md) | Agent 模式建图与符号查询工具 |
| 工作区协作（Mesh） | [guides/agent-mesh.md](guides/agent-mesh.md) | 服务卡、消息投递与远程拉起 Agent |
| 提示词模板 | [guides/prompts.md](guides/prompts.md) | 覆盖内置提示词与恢复默认 |
| 数据迁移 | [guides/migration.md](guides/migration.md) | 导出、导入、换机与回滚 |

## 参考与开发

| 文档 | 内容 |
| --- | --- |
| [文件与日志](reference/files-and-logs.md) | 配置、数据、缓存、日志与环境变量位置 |
| [架构](architecture.md) | Swift 宿主、Python 能力层、进程拓扑与契约 |
| [跨仓契约](contracts.md) | 契约清单、宿主消费方式、生成物与同步流程 |
| [开发指南](development.md) | 构建、测试、打包、契约与文档检查 |
| [故障排查](troubleshooting.md) | 常见现象、原因与处理方式 |

## 相关文档

- [项目总览 README](../../README.zh.md)
- [许可证 LICENSE](../../LICENSE)
- [安装与快速开始](getting-started.md)
- [架构](architecture.md)
- [跨仓契约](contracts.md)
