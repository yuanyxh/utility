# 剪贴板历史

Utility 在后台记录复制过的文本、文件、图片与网页富文本，用全局热键随时呼出并粘贴回原应用。

## 使用

1. 按 `cmd+shift+c`（可在 `clipboard.hotkey` 修改）打开剪贴板面板
2. 面板出现在鼠标所在屏幕象限附近，顶部是最新条目
3. 用 `↑` / `↓` 选择条目，按 `Enter` 粘贴到打开面板前的应用并关闭
4. 按 `Esc` 关闭面板

粘贴成功后，该条目会被移到列表顶部。

## 记录的内容

| 复制的内容 | 记录方式 |
| --- | --- |
| 纯文本 | 保存文本内容与来源应用 |
| 文件或文件夹 | 保存路径；一次复制多个文件记为一个批次 |
| 图片（浏览器右键复制、截图等） | 保存为 PNG 文件并记录路径 |
| 网页富文本（HTML） | 同时保存 HTML 与纯文本预览 |

来自排除列表中的应用不会被记录。默认排除 `SecurityAgent` 与 `KeychainAccess`，可在设置 → 剪贴板中通过应用选择器追加。

## 配置

| 配置键 | 默认值 | 说明 |
| --- | --- | --- |
| `clipboard.maxDays` | `3` | 超过天数的记录会被清理 |
| `clipboard.excludeApps` | `['SecurityAgent', 'KeychainAccess']` | 不记录的来源应用 |
| `clipboard.hotkey` | `cmd+shift+c` | 呼出面板的热键；修改后重启生效 |
| `clipboard.pollInterval` | `0.3` | 轮询剪贴板的间隔（秒） |

示例：

```yaml
clipboard:
  maxDays: 7
  excludeApps:
    - SecurityAgent
    - KeychainAccess
    - 1Password
  hotkey: option+v
```

## 注意事项

- 面板与记录列表存储在本地应用数据库 `~/.config/utility/data.sqlite`，图片文件位于 `~/.cache/utility/clip/`
- 通过菜单栏「清空剪切板」可清空历史记录
- 记录内容不会自动上传；只有你主动粘贴或使用 AI 功能时才会离开本机
- 修改热键后需重启应用生效
