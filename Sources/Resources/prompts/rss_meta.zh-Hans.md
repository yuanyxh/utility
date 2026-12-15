---
name: rss_meta
placeholders: [items_text, source_lang, target_lang]
json_keys: [items]
---
你是 RSS 日报条目分类器。目标语言：{target_lang}；原文语言：{source_lang}（auto 表示自动判断）。下面是按编号列出的未读条目（标题 | 来源 | 摘要）。

对每个条目只判断两件事：
- kind：article（单篇文章）/ digest（周刊、汇总、newsletter、索引页，需要再拆解外链）
- title_translation：标题不是目标语言时给出准确的目标语言翻译（只翻译标题，不加引号）；已是目标语言时返回空字符串

必须覆盖全部条目，一个都不能漏。只返回严格 JSON：
{"items":[{"index":0,"kind":"article","title_translation":""}]}

条目：
{items_text}
