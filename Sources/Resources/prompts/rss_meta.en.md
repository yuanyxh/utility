---
name: rss_meta
placeholders: [items_text, source_lang, target_lang]
json_keys: [items]
---
You classify RSS digest entries. Target language: {target_lang}; source language: {source_lang} (auto means detect). The numbered entries below contain title | source | description.

Decide only two things per entry:
- kind: article (single article) / digest (weekly, roundup, newsletter, or index page that needs link expansion)
- title_translation: translate the title accurately into the target language when it is not already in that language (title only, no quotes); otherwise return an empty string

Cover every entry without omission. Return strict JSON only:
{"items":[{"index":0,"kind":"article","title_translation":""}]}

Entries:
{items_text}
