# Translation and OCR

Utility offers two translation entry points: translating selected text and translating text recognized from a screen region. Both use the model name configured under `ai.model`, routed through the local model proxy.

## Prerequisites

1. Enable the model proxy and configure the model in a `modelProxy.providers` entry's `models` or `aliases`; then fill in the model name in Settings → General → AI Model Endpoint, or in `config.yaml` directly:

```yaml
ai:
  model: 'your-model'
```

2. Grant permissions:
   - Selected-text translation: System Settings → Privacy & Security → Accessibility → enable Utility
   - OCR capture: System Settings → Privacy & Security → Screen Recording → enable Utility, then restart the app

## Translate selected text

1. Select text in any app (or copy text to the clipboard if nothing is selected)
2. Press `option+d` (`translation.hotkey`)
3. The translation panel opens with source text, translation, and source/target language selectors
4. You can edit the source text in the panel and translate again

| Key | Action |
| --- | --- |
| `⌘↩` | Translate the panel text |
| `Enter` | Paste the translation into the previous app and close the panel |
| `Shift+Enter` | New line |
| `Esc` | Close the panel |
| `⌘Z` / `⌘C` / `⌘X` / `⌘V` / `⌘A` | Undo / copy / cut / paste / select all |

Without a model the panel shows "No model configured" instead of sending a request.

## OCR capture and translate

1. Press `option+s` (`translation.hotkeyOCR`)
2. The screen dims; drag a rectangle with the mouse
3. On release the region is captured, recognized, and placed in the translation panel
4. Press `Enter` to paste the translation, or `Esc` to close

OCR uses the macOS Vision framework on a background thread and only reads the selected region.

## Language direction

| Key | Default | Description |
| --- | --- | --- |
| `translation.sourceLang` | `auto` | Source language; `auto` detects |
| `translation.targetLang` | `auto` | Target language; `auto` decides between `firstLang` and `secondLang` |
| `translation.firstLang` | `zh` | First language for auto mode; cannot be `auto` |
| `translation.secondLang` | `en` | Second language for auto mode; cannot be `auto` |
| `translation.hotkey` | `option+d` | Text translation hotkey; restart required |
| `translation.hotkeyOCR` | `option+s` | OCR capture hotkey; restart required |

In auto mode the input language is detected first: input in `firstLang` translates to `secondLang`, and vice versa. Translation requests keep thinking enabled with low reasoning effort to improve short words and mixed-language sentences. When the target is `auto` and the result is empty or identical to the input, the request is retried once with a fixed direction; pure code, URLs, numbers, and abbreviations are not retried.

## Custom prompts

Translation uses the built-in `translate` and `translate_auto` prompts. Edit them in Settings → Prompt Templates → translation group, or override files as described in [Prompt templates](prompts.md). Changes apply immediately without restarting.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| Hotkey does nothing | Grant Accessibility permission, or check for a hotkey conflict in Settings |
| OCR selection produces nothing | Confirm Screen Recording permission and restart the app |
| Panel shows "No model configured" | Configure `ai.model` and save |
| Panel shows "Enable the model proxy first" | Enable `modelProxy` and configure a provider for the model |
| Translation equals the source | Check `translation.targetLang` / `firstLang` / `secondLang` |
