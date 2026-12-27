# 项目依赖图

项目依赖图为代码仓库建立符号与调用关系索引，保存在 SQLite 中，供 MCP 工具 `project_lookup` 与 `project_impact` 查询。Agent 在修改代码前可以先查找符号定义、调用方与被调用方，而不是只依赖全文搜索。

## 启动 Agent 模式

```bash
utility -a "claude -p 'analyze this module'" --dir ~/projects/demo
utility --dir ~/projects/demo -a claude
```

命令执行流程：

1. 同步项目图（首次或引擎版本变化时全量建立）
2. 启动文件监听，把后续文件变更增量同步到图库
3. 启动 Agent 子进程，并导出 `MCP_PORT` 与 `MINO_BRAIN_MCP_PORT`
4. Agent 退出后停止 watcher 与索引器

只对账图库、不启动 Agent：

```bash
utility graph --sync --root ~/projects/demo
```

## 项目登记

`project_lookup`、`project_impact` 与建图只接受已登记的项目：

- 在 Utility 中把目录添加为工作区，会自动登记到 `~/.config/utility/projects.json`
- 也可以手动编辑 `~/.config/utility/projects.json` 添加条目

```json
{
  "tenant_id": "local",
  "projects": [
    {
      "project_id": "demo",
      "root": "/Users/example/projects/demo",
      "tenant_id": "local"
    }
  ]
}
```

未登记、相对路径、包含 `..` 或符号链接越界的请求会返回 `project_path_denied`。

## 项目声明配置

在项目根目录创建 `.agent-gateway/config.json` 可覆盖索引范围、语言与项目元信息。只接受 v2 格式（`version: 2`）：

```json
{
  "version": 2,
  "project": {
    "id": "demo",
    "name": "Demo"
  },
  "ownership": {
    "tenant": "local",
    "organization": "Example Org",
    "department": "Platform",
    "owner": "example-owner"
  },
  "memory": {
    "scope": "personal",
    "retrievalMode": "personal"
  },
  "graph": {
    "includes": ["src/**"],
    "excludes": ["**/*.gen.py", "vendor/**"],
    "languages": ["swift", "python"]
  }
}
```

| 字段 | 说明 |
| --- | --- |
| `graph.includes` | 要包含的 gitignore 风格 glob；为空包含全部 |
| `graph.excludes` | 要排除的 glob；支持 `!` 取反、尾 `/` 与字符类 |
| `graph.languages` | 启用的语言列表；为空使用全部内置解析器 |
| `project.id` / `project.name` | 项目标识与显示名 |
| `ownership.*` | 归属信息；工作区侧栏仅展示脱敏摘要 |
| `memory.scope` | 项目默认作用域，非法值会使整份项目配置回退默认 |
| `memory.retrievalMode` | `personal`、`authorized` 或 `global`，默认 `personal` |

配置修改后自动热加载；语言过滤项忽略非字符串值。缺少 `version: 2` 或版本不是 2 时整份配置按无配置处理。

## 支持的语言

内置解析器覆盖：`swift`、`python`、`typescript`、`javascript`、`vue`、`java`、`kotlin`、`objc`。可在 `graph.languages` 或项目配置 `graph.languages` 中缩小范围。

## 数据与日志位置

| 内容 | 路径 |
| --- | --- |
| 项目图 | `<配置目录>/projects/<sha256(realpath(项目根目录))[:16]>/graph.sqlite` |
| 索引日志 | 同目录下 `graph.log`（JSON Lines） |
| 刷新锁 | 同目录下 `refresh.lock` |
| 宿主侧图日志 | `~/Library/Logs/Utility/graph.log` |

配置目录默认为 `~/.config/utility`。旧版本写入项目内的 `.agent-gateway/graph.sqlite` 不会迁移，会按新路径重新建立。

## 查询工具

### `project_lookup`

查找符号或文件，返回定义位置与一跳调用方信息。

```json
{
  "project_id": "demo",
  "query": "PackageManager",
  "kind": "class",
  "limit": 20
}
```

- `project_id` 或 `path`（已登记项目根目录）二选一
- `query` 省略且提供 `file_path` 时列出文件；两者都省略返回图概览
- 结果包含 `name`、`kind`、`file`、`startLine`、`endLine`、`callerCount`、`topCallers` 等信息

### `project_impact`

查找符号、方法、文件或 `file:<路径>` 的多跳调用方与被调用方。

```json
{
  "project_id": "demo",
  "target": "PackageManager.build",
  "direction": "callers",
  "depth": 2,
  "limit": 30
}
```

- `direction`：`callers`（默认）、`callees` 或 `both`
- `depth`：最大跳数，默认 2
- `includeStale`：是否包含文件变更后标记为 stale 的边

查询触发后台刷新：如果没有存活的索引器，首次查询返回当前图库结果，并在 30 秒后执行一次后台重建；下一次查询可获得最新结果。查询不会阻塞等待扫描完成。

## 配置

| 配置键 | 默认值 | 说明 |
| --- | --- | --- |
| `graph.enabled` | `true` | 启用项目图 |
| `graph.languages` | `[]` | 全局索引语言；空列表使用全部内置解析器 |

## 排查

| 现象 | 处理 |
| --- | --- |
| 工具返回 `project_path_denied` | 确认项目已作为工作区登记，或手工加入 `projects.json`；路径需为规范绝对路径 |
| 查询结果很旧 | 确认 Agent 模式或 `utility graph --sync` 已运行；查看项目状态目录下的 `graph.log` |
| 语言未被索引 | 检查 `graph.languages` 与项目配置 `graph.languages` 是否包含该语言，且文件扩展名受支持 |
| 图库被跳过 | 确认 gateway 可用且 `graph.enabled: true`；gateway 不可用时 Agent 仍会启动，但不会建图 |
