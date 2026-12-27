# 翻译与 OCR

Utility 提供两种翻译入口：翻译选中文本，以及框选屏幕区域后识别文字再翻译。两者都使用 `ai.model` 中配置的模型名称，请求经本地模型代理路由。

## 前置条件

1. 启用模型代理，并在 `modelProxy.providers` 的 `models` 或 `aliases` 中配置模型；然后在设置 → 通用 → AI 模型接口中填写模型名称，或直接在 `config.yaml` 中配置：

```yaml
ai:
  model: 'your-model'
```

2. 授予所需权限：
   - 翻译选中文本：系统设置 → 隐私与安全性 → 辅助功能 → 勾选 Utility
   - OCR 取词：系统设置 → 隐私与安全性 → 屏幕录制 → 勾选 Utility，然后重启应用

## 翻译选中文本

1. 在任意应用中选中一段文本（或在没有选中文本时先复制到剪贴板）
2. 按 `option+d`（`translation.hotkey`）
3. 翻译面板弹出，显示原文、译文与源/目标语言选择器
4. 在面板中可以直接编辑原文并重新翻译

| 按键 | 动作 |
| --- | --- |
| `⌘↩` | 翻译面板中的文本 |
| `Enter` | 粘贴译文到打开面板前的应用并关闭面板 |
| `Shift+Enter` | 换行 |
| `Esc` | 关闭面板 |
| `⌘Z` / `⌘C` / `⌘X` / `⌘V` / `⌘A` | 撤销 / 拷贝 / 剪切 / 粘贴 / 全选 |

未设置模型时面板会提示「未设置模型」，不会发起请求。

## OCR 取词翻译

1. 按 `option+s`（`translation.hotkeyOCR`）
2. 屏幕变暗，按住鼠标拖出一个矩形区域
3. 松开后对区域截图并识别文字，结果自动进入翻译面板
4. 按 `Enter` 粘贴译文，或按 `Esc` 关闭

OCR 使用 macOS Vision 框架在后台线程识别截图，选区只包含你框选的内容。

## 语言方向

| 配置键 | 默认值 | 说明 |
| --- | --- | --- |
| `translation.sourceLang` | `auto` | 原文语言；`auto` 自动检测 |
| `translation.targetLang` | `auto` | 目标语言；`auto` 在 `firstLang` 与 `secondLang` 间判断 |
| `translation.firstLang` | `zh` | 自动模式的首选语言，不能为 `auto` |
| `translation.secondLang` | `en` | 自动模式的次选语言，不能为 `auto` |
| `translation.hotkey` | `option+d` | 文本翻译热键；修改后重启生效 |
| `translation.hotkeyOCR` | `option+s` | OCR 取词热键；修改后重启生效 |

自动模式会先判断输入语言：如果输入是 `firstLang`，目标为 `secondLang`，反之亦然。翻译请求始终启用思考并设置低推理强度，以改善短词与中英混合句的翻译质量；当目标为 `auto` 且结果为空或与输入相同时，会用固定方向重试一次；纯代码、URL、数字与缩写不重试。

## 自定义提示词

翻译使用内置提示词 `translate` 与 `translate_auto`。在设置 → 提示词模板 → 翻译分组中编辑，或按[提示词模板](prompts.md)说明覆盖到 `~/.config/utility/prompts/`。修改立即生效，无需重启。

## 故障排查

| 现象 | 处理 |
| --- | --- |
| 热键无反应 | 授予辅助功能权限，或在设置中检查热键是否冲突 |
| OCR 能框选但没有结果 | 确认已授予屏幕录制权限并重启应用 |
| 提示「未设置模型」 | 配置 `ai.model` 并保存设置 |
| 提示「请先启用模型代理」 | 启用 `modelProxy` 并配置可匹配该模型的提供方 |
| 译文仍为原文 | 检查 `translation.targetLang` / `firstLang` / `secondLang` 配置 |
