# Token efficiency

vein is built to send fewer tokens without making the agent less capable. The techniques below
are always on; the knobs live in `config.json`. Numbers labelled "saved" are local estimates from
removed characters (`chars / 4`), not billing data. Provider usage and cache hits come from the
provider's own counters when it reports them.

## What goes into a request

1. A short, stable system prompt (about 110 tokens without project instructions).
   `AGENTS.md` is appended up to `agentsMdChars` (default 6000 characters). The prompt has no
   timestamps, counters or other per-turn text, so provider prompt caches keep matching.
2. Only the tool schemas the current mode allows. `plan` mode sends three tools (`read`, `grep`,
   `glob`); `build` sends six (adds `edit`, `write`, `bash`). No hidden or duplicate tool copies.
3. The conversation, fitted to `maxInputTokens` by `src/context.blood` (see below).

## Keeping tool output small

| Tool | Default limit | Hard cap | Notes |
| --- | --- | --- | --- |
| `read` | 160 lines | 400 lines | Plain lines with one range header, no line-number column. Truncated reads include the next `offset` to call. |
| `grep` | 100 matches | 500 matches | `path:line:text`, leading whitespace trimmed, lines clipped to 240 chars, files over 2 MiB and common build/vendor directories skipped. |
| `glob` | 300 paths | 300 paths | Paths only. |
| `bash` | 12 000 chars | `maxToolOutputChars` | Keeps the tail (errors usually live there), marks how many earlier characters were omitted, and reports the exit code. |
| `edit` / `write` | Confirmation only | - | The model gets `Edited path (n replacements)` or `Wrote path (bytes, lines)`; diffs go to the ACP/TUI client, not back into context. |

Every tool output is also clipped to `maxToolOutputChars` (default 12 000 characters, roughly
3 000 tokens). Anything clipped is counted toward the session's saved-token estimate.

## Context pruning before every model call

`prepare_context` runs before each provider call and never mutates the saved session. Full history
stays on disk for session loading and replay.

1. **Fit check.** If system + tools + conversation fit in `maxInputTokens`, nothing changes.
2. **Old tool results.** All but the newest `keepRecentToolResults` (default 4) tool messages are
   replaced by a one-line stub naming how many characters were omitted. This is the first and
   cheapest pass, because old command logs and file reads are usually the largest items.
3. **Old turns.** If still over budget, the oldest complete turns are dropped at a user-message
   boundary. The first kept user message gets a one-line note with the message and tool-call
   counts that were removed. Keeping whole turns preserves valid `tool_use`/`tool_result` pairing
   for Anthropic.
4. **Last resort.** Only the latest user turn and its responses are kept, and message bodies are
   clipped in shrinking steps until they fit. An extreme budget still produces a request that fits.

## Provider-side savings

- **Custom Anthropic provider on `api.anthropic.com`** (`kind: "anthropic"`): the system prompt and
  the last tool definition carry `cache_control: {"type": "ephemeral"}`, and requests send
  `anthropic-beta: prompt-caching-2024-07-31`. Cache reads and writes come back in
  `usage.cache_read_tokens` and `usage.cache_write_tokens`. Other URLs do not receive the
  Anthropic-only fields or header.
- **OpenAI-compatible endpoints (WeaMood, OpenCode Zen, custom gateways)**: the stable prefix
  (tools + system) is ordered identically every call, which lets automatic prefix caches hit.
  Cached-token counts are read from `prompt_tokens_details.cached_tokens` or
  `prompt_cache_hit_tokens` when the gateway reports them.
- **Reasoning tokens** are streamed to the UI/TUI and counted in usage, but are not stored in the
  conversation sent back to the model on later turns.

## Where you see it

- CLI `run` / `repl`: a stat line after each turn shows input/output tokens, cached tokens, the
  estimated tokens saved by pruning and clipping, and estimated context use against the window.
- TUI: the **Efficiency** section shows estimated tokens saved this session; **Context** shows the
  live usage bar. T3 Code receives ACP `usage_update` notifications; vein does not invent
  non-standard token fields in `PromptResponse`.
- `saved_chars` accumulates every pass that actually shortened a request or tool result, so a long
  session that keeps history on disk still sends a bounded prompt each turn.

## Tuning

| Setting | Default | Effect |
| --- | --- | --- |
| `maxInputTokens` | 75% of the model's catalog window | Soft input budget for system + tools + conversation. When unset in config it follows the selected model's `limit.context` at 75% (e.g. 750 000 for a 1M model); unknown models fall back to 96 000. Lower saves more per call; raise if you need longer uninterrupted context. |
| `contextWindow` | model's catalog window | Window advertised to UIs and used for the 75% input budget; unknown models fall back to 128 000. `maxInputTokens` is clamped to it. Setting it explicitly keeps that window but still derives the 75% input budget unless `maxInputTokens` is also set. |
| `keepRecentToolResults` | 4 | More recent tool output kept verbatim before older results are stubbed. |
| `maxToolOutputChars` | 12000 | Per-result ceiling for every tool. |
| `readDefaultLines` / `readMaxLines` | 160 / 400 | Read paging limits. |
| `agentsMdChars` | 6000 | Cap on project instructions injected into the system prompt; `0` disables them. |
| `maxTokens` | 8192 | Output ceiling requested from the provider; clamped to the model's catalog `limit.output` when that is smaller. |

Built-in model limits come from the WeaMood list and `https://opencode.ai/inference/v1/models`.
There is no hidden compression model call: pruning is deterministic and local, so saving tokens
never triggers an extra request. The trade-off is that pruned details must be re-read with a tool
if the model needs them later; the stub text says so explicitly.
