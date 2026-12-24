# 上游来源

| 来源 | 范围 | 检查频率 | 上次核对 |
| --- | --- | --- | --- |
| Swift 发布说明（https://www.swift.org/blog/） | 工具链版本、支持窗口与弃用项 | 90d | 2026-12-25 |
| SwiftPM 发布说明（https://github.com/swiftlang/swift-package-manager/releases） | 包解析、锁定文件与审计行为 | 90d | 2026-12-25 |
| Swift 官方库发布页（https://github.com/swiftlang） | swift-argument-parser、swift-format 等官方库变更 | 90d | 2026-12-25 |
| Apple macOS 发布说明（https://developer.apple.com/documentation/macos-release-notes） | 系统 API、兼容性与安全公告 | 90d | 2026-12-25 |
| Apple AppKit 文档（https://developer.apple.com/documentation/appkit） | 窗口、焦点、菜单栏与权限 API | 90d | 2026-12-25 |
| GRDB.swift 发布说明（https://github.com/groue/GRDB.swift/releases） | SQLite 封装破坏性变更与迁移 | 90d | 2026-12-25 |
| SwiftTerm 发布说明（https://github.com/migueldeicaza/SwiftTerm/releases） | 终端视图 API 与交互行为 | 90d | 2026-12-25 |
| Yams 发布说明（https://github.com/jpsim/Yams/releases） | YAML 解码与错误语义 | 90d | 2026-12-25 |
| tmux 发布说明（https://github.com/tmux/tmux/releases） | 终端后端依赖版本与行为 | 90d | 2026-12-25 |
| OSV 漏洞数据库（https://osv.dev/） | 依赖安全公告与供应链漏洞 | 90d | 2026-12-25 |

## 规则

- 使用官方文档、发布说明、标准与安全公告；记录来源名称或 URL。
- 「检查频率」为整数天数加 `d`；下次核对日期为「上次核对」加上该频率。
- 每次核对后更新「上次核对」；结论变化时同步更新 `.agent/research.md`、受影响的规则或配置，以及 `.agent/decisions.md`。
- 研究结论的复核周期由 `.agent/profile.yaml` 中的 `agent.research_review_days` 配置，默认 90 天。
- 到期条目必须创建待办；没有来源与日期不得标记为已核对。
