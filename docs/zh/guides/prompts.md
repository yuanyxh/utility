# 提示词模板

翻译、RSS 日报、每日总结与记忆整理等功能的提示词都可以自定义。内置提示词随应用分发，用户修改保存在 `~/.config/utility/prompts/`，不写入 `config.yaml`。

## 编辑方式

1. 按 `⌘,` 打开设置，选择「提示词模板」
2. 按功能分组浏览内置提示词；文本域默认显示当前语言的内置正文
3. 修改后保存，内容写入 `~/.config/utility/prompts/<feature>.md`；下次调用立即生效
4. 点击「恢复默认」会把覆盖文件移入废纸篓

也可以直接创建覆盖文件，文件名与提示词 feature 同名：

```bash
mkdir -p ~/.config/utility/prompts
$EDITOR ~/.config/utility/prompts/translate.md
```

## 分组与提示词

提示词按功能分为 7 个分组：

| 分组 | 包含的提示词 |
| --- | --- |
| 翻译（`translation`） | `translate`、`translate_auto` |
| RSS（`rss`） | `rss_digest`、`rss_summary`、`rss_titles` |
| 记忆总结（`memory_summary`） | `aggregate`、`merge_cross_batch`、`extract_keywords`、`decide_merge`、`gen_new`、`gen_merge`、`extract_rules`、`prune_rules`、`quality_judge`、`quality_judge_user` |
| 记忆脑（`memory_brain`） | `entity_extract`、`fact_classify`、`entity_merge`、`contradiction`、`consolidate`、`neuron_link`、`replay_sequence`、`anchor_validate` |
| 记忆锚点（`memory_anchor`） | `anchor_summary` |
| 质量评分（`quality`） | `quality_score` |
| 其他（`other`） | `usage_resolver`、`summarize_text`、`summarize_default_instruction` |

## 查找顺序与语言

- 用户覆盖：`~/.config/utility/prompts/<feature>.md`，与界面语言无关，始终优先
- 内置提示词：`Gateway/prompts/<当前语言>/<feature>.md`；缺少该语言时回退中文基线
- 当前语言由 `general.language` 决定，空串跟随系统

覆盖文件放在 `~/.config/utility/prompts/` 根目录，不要按语言建子目录。

## 文件格式

内置提示词文件使用扁平 front-matter 声明元数据：

```markdown
---
name: translate
group: translation
placeholders: [source, target]
json_keys: []
---
将输入文本从 {source} 翻译到 {target}。
```

- `name` 必须与文件名一致
- `placeholders` 声明正文使用的占位符；覆盖文件缺少占位符或多出未声明占位符会被校验拒绝
- `json_keys` 声明期望模型输出的 JSON 键（无则留空）；正文必须包含每个声明的 `"json_key"`
- 占位符使用 `{name}` 形式；不是占位符的花括号（如 JSON 示例）会原样保留

## 保存校验

设置页保存前会检查：内容非空、不超过 256 KB、占位符集合与内置一致、正文包含全部声明的 JSON 键。任一项失败会显示错误并阻止保存。

## 生效范围

- Swift 侧提示词（翻译、RSS）：下次调用即生效
- gateway 侧提示词（记忆、质量评分等）：保存后应用调用 `POST /api/prompts/reload` 清除 gateway 进程内缓存，立即生效
- 若覆盖文件不合法，应用会记录错误并继续使用下一个候选（内置提示词），不会让功能停摆

## 注意事项

- 旧版内联提示词配置键 `translation.prompt` 与 `prompts.templates` 已移除，只从覆盖文件读取
- MCP 工具描述与参数描述固定英文，不在提示词模板中编辑
- 翻译提示词请保留目标语言、原文与输出约定相关的占位符，否则功能校验会失败
