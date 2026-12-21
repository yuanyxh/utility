---
paths:
  - "Sources/Resources/default-config.yaml"
  - "Sources/Core/ConfigTypes.swift"
  - "Sources/App/SettingsCatalog.swift"
  - "Sources/App/Settings/**"
  - "Sources/Resources/*.json"
  - "README*.md"
  - ".claude/CLAUDE.md"
  - "AGENTS.md"
  - ".claude/docs/architecture/config.md"
---

# 配置项与可视化设置同步

> 新增、重命名或删除 `default-config.yaml` 配置键时生效。

- 新增或变更配置键必须同一次改动内同步：
  1. `Sources/Resources/default-config.yaml` 默认值与注释
  2. `Sources/Core/ConfigTypes.swift` 模型属性与容错解码（可选段用 `decodeOr`）
  3. `Sources/App/SettingsCatalog.swift` 路径清单与 `Sources/App/Settings/` 对应表单控件
  4. `Sources/Resources/<lang>.json` 文案并运行 `python3 scripts/gen-l10n.py`
  5. 文档契约：`README.md`、`README.zh.md` 配置表，`.claude/CLAUDE.md`、`AGENTS.md` 与 `.claude/docs/architecture/config.md`
- 验证必须通过：`bash scripts/run-tests.sh` 与 `bash scripts/e2e-settings.sh`（覆盖数、保存往返、离屏渲染、生产配置未变）。
- 禁止只加配置键不接入设置界面，或只改设置界面不同步默认模板与文档契约。
