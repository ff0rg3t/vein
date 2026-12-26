# Architecture

vein is a single Blood package (`src/`, entry `vein.main`) built on Blood 0.0.23. The same agent
loop is driven by three front ends: a full-screen terminal UI, a one-shot CLI, and an ACP v1 server
for T3 Code and other ACP clients. There is no GUI.

```
                 ┌────────────── CLI: run / repl / models / sessions ──────────────┐
 stdin/stdout ──▶│                         src/main.blood                           │
                 └───────────────────────────────┬────────────────────────────────┘
                                                 │
 T3 Code ──ACP──▶ src/acp.blood ──┐              ▼
 (stdio JSON-RPC)  reader + workers│       src/agent.blood  run_turn()
                                   ├─────▶  prepare context → provider → tools
 terminal ──────▶ src/tui_app.blood│              │            │          │
 (pkg/tui)         UI thread +     │              ▼            │          ▼
                   one worker      │       src/context.blood   │   src/tools.blood
                                   │       src/provider.blood ─┘   read/write/edit/bash
                                   ▼                               grep/glob + previews
                            src/ui.blood (CLI / ACP / TUI events + approvals)
```

## Modules

| File | Responsibility |
| --- | --- |
| `src/main.blood` | Argument parsing, `run`, `models`, `sessions`, `init`, `repl`, entry wiring. |
| `src/types.blood` | Provider-neutral `Message`, `ToolCall`, `Usage`, `Completion`, `Failure`. |
| `src/config.blood` | Built-in provider catalog, layered JSON config, model resolution, model limits, credentials. |
| `src/models.blood` | Built-in WeaMood and OpenCode Zen model catalogs with context/output limits. |
| `src/util.blood` | UTF-8 clipping, token estimate, path helpers, real cwd. |
| `src/context.blood` | Stable system prompt, `AGENTS.md` injection, request fitting and pruning. |
| `src/provider.blood` | OpenAI-compatible chat completions and Anthropic Messages, streaming SSE, tool-call accumulation, error mapping. |
| `src/tools.blood` | Tool schemas, argument validation, previews for approvals, bounded execution, diffs for UIs. |
| `src/agent.blood` | Turn loop: completion → approvals → tool execution → tool results → repeat. |
| `src/session.blood` | JSON session files, atomic writes, validation, ISO 8601 timestamps. |
| `src/rpc.blood` | JSON-RPC 2.0 envelope encoding for ACP and mutex-guarded stdout writes. |
| `src/ui.blood` | UI abstraction shared by CLI, ACP and TUI; ACP tool/permission updates; TUI event sink and approval slot. |
| `src/acp.blood` | ACP v1 methods, reader loop, bounded prompt worker pool, session registry, cancellation. |
| `src/tui_app.blood` | `pkg/tui` view, transcript model and wrapping, commands, approval modal, background turn worker. |
| `src/*_tests.blood` | Unit tests, run headless with `blood test`. |

## Agent loop

`run_turn(ui, cfg, resolved_model, key, bearer, cwd, mode, history, user_text, cancel)` in
`src/agent.blood`:

1. Appends the user message to a working copy of history.
2. Builds the system prompt once and the mode's tool list once for the turn.
3. Calls `prepare_context` and then `provider.complete`, which streams text/thought chunks to the
   UI and returns a `Completion`.
4. If there are no tool calls, stores the assistant message and returns with the provider's stop
   reason (`end_turn`, `max_tokens`, `refusal`, `cancelled` or `error`).
5. Otherwise appends the assistant message with its tool calls and runs each call sequentially:
   preview → UI `tool_call` → plan-mode block or approval → execute → UI completion → append a
   `tool` message. Every tool call gets a matching result, including `Error: cancelled by user`
   for calls skipped after cancellation, so history stays valid for both wire formats.
6. Repeats until the model answers without tool calls or 32 model calls have been made
   (`max_turn_requests`).

The default mode is `build`. `plan` exposes only `read`, `grep` and `glob` and also blocks
mutations inside the agent loop, so switching tools' schemas is not the only enforcement.

## Providers

`resolve_model` accepts `provider/model`; the first `/` splits the provider id. Only two providers
are built in:

- `weatmood` (WeaMood, `https://weatmood.com/v1`, `WEATMOOD_API_KEY`, with the OpenCode key file
  fallback `~/.config/opencode/secrets/weatmood.key`) — 13 models.
- `opencode` (OpenCode Zen, `https://opencode.ai/inference/openai/v1`, `OPENCODE_API_KEY`) — the 9
  free (zero-cost) chat models from the public inference catalog.

`src/models.blood` holds both catalogs with display names, context windows and maximum output
tokens. A custom provider with `kind: "openai"` (chat completions) or `kind: "anthropic"` (Messages
API) can still be added under `providers`; an entry with a built-in `id` replaces that entry.
`catalog_models` puts user-configured models first, merges user overrides with built-in limits, then
lists the built-in catalogs and the active model, without duplicates. `with_model` re-derives
`contextWindow` / `maxInputTokens` / `maxTokens` when the active model changes at runtime (TUI
picker, ACP session config, CLI `--model`, resumed sessions), while an unchanged model keeps any
explicit budgets from config.

Credentials resolve in this order: `apiKeyEnv`, then `apiKeyFile` (with `~` expanded via `HOME`),
and for custom Anthropic providers `ANTHROPIC_API_KEY` / `ANTHROPIC_AUTH_TOKEN`. Local
`http://127.0.0.1` / `localhost` endpoints may omit a key. Missing credentials and provider errors
never include a key. `load_config` defaults an unset model to the first WeaMood model and derives
`contextWindow` / `maxInputTokens` / `maxTokens` from the catalog unless those fields are set
explicitly.

Both providers request `stream: true`. If a server answers with JSON instead of SSE, the response
is parsed as a buffered completion. SSE tool-call deltas are accumulated by index and re-emitted
as complete `ToolCall`s.

## Front ends and concurrency

- **CLI**: run turn synchronously on the main thread.
- **ACP** (`src/acp.blood`): the reader loop must stay responsive while prompts run. It owns a
  session map of plain `StoredSession` values and a queue of prompt jobs consumed by eight
  forked workers. Workers run `run_turn`; the reader routes `session/cancel` by cancelling the
  active job's `CancelSource` and routes client responses (permission decisions) to the waiting
  turn's `UiState` pending map.
- **TUI** (`src/tui_app.blood`): `tui.run` owns the terminal on the UI thread. One forked worker
  loop takes jobs from a shared queue, runs the turn, saves the session and sends a `done` event
  carrying the updated session. Streaming text, thoughts, tool updates, usage and approval
  requests reach the TUI thread through a `Channel<TuiEvent>` plus a `terminal.Waker`.
  Approvals use a small shared slot polled by the worker; keypresses write the decision.

Both worker kinds need `http.Tls` and (for ACP) environment access inside forked tasks. Since
neither `http.Tls` nor `std.sys.Env` is shareable in Blood, each worker provides its own
`http.tls.Live`; ACP workers do not read environment variables at all (the reader resolves
credentials and config before queueing a job).

## Permissions and safety

- Read/search tools never ask for approval. `edit`, `write` and `bash` are mutations and ask the
  active UI.
- CLI: `approval` is `ask`, `auto` or `deny`; non-interactive `run` cannot answer prompts, so
  mutations are denied unless `--yolo` or config `"approval": "auto"` is set. Interactive `repl`
  prompts on stderr.
- TUI: approval modal with allow once / always / reject / reject always; the remembered choice
  lasts for that turn.
- ACP/T3 Code: `session/request_permission` is sent with `allow_once`, `allow_always`,
  `reject_once`, `reject_always`; T3 applies its own permission mode. `tool_call` notifications
  carry `kind`, absolute `locations` and `rawInput` so path-based auto-accept policies work.
- File tool paths resolve against the session `cwd`; session ids loaded from clients are validated
  against `[A-Za-z0-9_.-]` before being used as file names.

## Session storage and formats

Sessions are one JSON file per session under `$XDG_DATA_HOME/vein/sessions` (default
`~/.local/share/vein/sessions`), written atomically. `origin` is `tui` or `acp`. The TUI resumes
the newest `tui` session for the current workspace; ACP `session/list`/`load`/`resume` use the same
files and T3 Code can import them as native sessions.

## Blood-specific notes

- The package pins Blood 0.0.23 and depends on `http`, `http.tls`, `regex` and `tui`. `tui` needs
  `ffi: Ffi {}` plus the terminal grant in `package.blood`.
- `blood-lint.json` allows stylistic lints that conflict with this codebase's explicit-clone and
  intentional-fallback style (`needless_clone`, `silent_catch`, etc.); correctness lints stay on.
- Providers use `std.json` derived serialization. ACP and tool-result messages use
  `@std.Json(raw: true)` fields to embed raw JSON payloads. Numbers in saved-shape structs are
  camelCase via `@std.Json(rename: ...)`.
