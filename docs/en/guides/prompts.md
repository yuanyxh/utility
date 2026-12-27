# Prompt templates

Prompts for translation, the RSS digest, daily memory summaries, and memory processing can be customized. Built-in prompts ship with the app; your overrides live in `~/.config/utility/prompts/` and are not written to `config.yaml`.

## Editing

1. Press `⌘,` to open Settings and choose Prompt Templates
2. Browse prompts by feature group; the editor shows the built-in text in the current language
3. Save; the content is written to `~/.config/utility/prompts/<feature>.md` and takes effect on the next call
4. Click Restore Default to move the override file to the Trash

You can also create override files directly, named after the prompt feature:

```bash
mkdir -p ~/.config/utility/prompts
$EDITOR ~/.config/utility/prompts/translate.md
```

## Groups and prompts

Prompts are grouped into 7 groups:

| Group | Prompts |
| --- | --- |
| Translation (`translation`) | `translate`, `translate_auto` |
| RSS (`rss`) | `rss_digest`, `rss_summary`, `rss_titles` |
| Memory summary (`memory_summary`) | `aggregate`, `merge_cross_batch`, `extract_keywords`, `decide_merge`, `gen_new`, `gen_merge`, `extract_rules`, `prune_rules`, `quality_judge`, `quality_judge_user` |
| Memory brain (`memory_brain`) | `entity_extract`, `fact_classify`, `entity_merge`, `contradiction`, `consolidate`, `neuron_link`, `replay_sequence`, `anchor_validate` |
| Memory anchor (`memory_anchor`) | `anchor_summary` |
| Quality (`quality`) | `quality_score` |
| Other (`other`) | `usage_resolver`, `summarize_text`, `summarize_default_instruction` |

## Lookup order and language

- User override: `~/.config/utility/prompts/<feature>.md`, language-independent and always first
- Built-in: `Gateway/prompts/<current language>/<feature>.md`; missing translations fall back to the Chinese baseline
- Current language comes from `general.language`; empty follows the system

Put override files directly in `~/.config/utility/prompts/`, not in language subdirectories.

## File format

Built-in prompt files use flat front matter:

```markdown
---
name: translate
group: translation
placeholders: [source, target]
json_keys: []
---
将输入文本从 {source} 翻译到 {target}。
```

- `name` must match the file name
- `placeholders` lists placeholders used in the body; overriding files fail validation if a placeholder is missing or undeclared
- `json_keys` declares JSON keys expected from the model (empty if none); the body must contain each declared `"json_key"`
- Placeholders use `{name}`; other braces (such as JSON examples) are left untouched

## Validation on save

Before saving, Settings checks that the content is non-empty, at most 256 KB, has the same placeholder set as the built-in prompt, and contains every declared JSON key. Any failure shows an error and blocks saving.

## When changes apply

- Swift-side prompts (translation, RSS): effective on the next call
- Gateway-side prompts (memory, quality scoring, etc.): after saving, the app calls `POST /api/prompts/reload` to clear the gateway cache, so changes apply immediately
- If an override file is invalid, the error is logged and the next candidate (built-in prompt) is used, so the feature keeps working

## Notes

- Legacy inline keys `translation.prompt` and `prompts.templates` were removed; only override files are read
- MCP tool and parameter descriptions are fixed English and are not edited here
- Keep the placeholders that carry target language, source text, and output contract for translation prompts; otherwise validation fails
