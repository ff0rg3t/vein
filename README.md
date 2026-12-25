<div align="center">
  <img src="vein_wordmark_bordo.svg" alt="vein" width="420">
</div>

# vein

A fast, token-efficient coding-agent harness written in [Blood](https://blood-lang.org), with a
full-screen terminal UI, a scriptable CLI, and an ACP server for [T3 Code](https://t3.codes).

vein gives a language model six focused tools (`read`, `write`, `edit`, `bash`, `grep`, `glob`), a
streaming agent loop, persisted sessions, and approvals. It sends less context by default: a short
stable system prompt, bounded tool output, old tool results pruned before every call, and provider
prompt caching where available.

- **Terminal first.** `vein` opens a graphite TUI with a bordeaux vein gutter, live transcript,
  context meter and saved-token figure. No GUI.
- **T3 Code ready.** `vein acp` is an ACP v1 agent over stdio; add it as a local ACP command in
  T3 Code and it appears with a model picker, modes, permissions and native sessions.
- **Two provider shapes, many services.** Native Anthropic Messages API and OpenAI-compatible chat
  completions cover Anthropic, OpenAI, OpenRouter, DeepSeek, Groq, xAI, Mistral, Together, Gemini's
  compatible endpoint, Ollama, LM Studio and custom gateways.
- **Small binary.** One Blood package, no Node or Python runtime, no hidden summarization calls.

![vein logo](vein_v_bordo.svg)

## Requirements

- Linux x86-64 or macOS arm64 (the builds Blood 0.0.23 supports). The `bash` tool runs `/bin/sh`,
  so Windows is not supported yet.
- Blood **0.0.23** and Clang 16+ (see [Blood's install guide](https://github.com/anomalyco/blood)).
- `make` is optional; the `blood` commands below can be run directly.

## Install

```sh
# 1. Install Blood (once)
curl -fsSLO https://github.com/anomalyco/blood/raw/HEAD/tools/install/install.sh
sh install.sh
export PATH="$HOME/.blood/bin:$PATH"

# 2. Get vein and build it
git clone https://github.com/ff0rg3t/vein.git
cd vein
blood pkg lock
make build            # produces build/vein

# 3. Put it on PATH
make install          # installs to ~/.local/bin/vein (override with PREFIX=/usr/local)
```

Dependencies are pinned in `package.lock`. The package pins the Blood compiler version in
`package.blood`.

## First run

Create a config. Built-in providers pick up their usual environment variables, so a minimal
`~/.config/vein/config.json` is:

```json
{
  "model": "openrouter/anthropic/claude-sonnet-4.5",
  "models": [
    { "id": "openrouter/anthropic/claude-sonnet-4.5", "name": "Claude Sonnet 4.5" },
    { "id": "openai/gpt-5", "name": "GPT-5" }
  ]
}
```

Then, with `OPENROUTER_API_KEY` exported:

```sh
vein
```

`vein` resumes the newest TUI session for the current directory if one exists. `vein init
<provider/model>` writes a project-local `.vein/config.json`; `vein models` shows the effective
catalog and whether each provider has credentials.

A full example with every knob is in [`config/vein.example.json`](config/vein.example.json).
Config loads in this order, later layers overriding only the keys they set:

1. built-in provider catalog and defaults
2. `~/.config/vein/config.json` (or `$VEIN_CONFIG`, or `$XDG_CONFIG_HOME/vein/config.json`)
3. `<workspace>/.vein/config.json`
4. environment overrides: `VEIN_MODEL`, `VEIN_MAX_TOKENS`, `VEIN_APPROVAL`

Providers are read from the environment, not stored in the config file: `ANTHROPIC_API_KEY` (or
`ANTHROPIC_AUTH_TOKEN`), `OPENAI_API_KEY`, `OPENROUTER_API_KEY`, `DEEPSEEK_API_KEY`, `GROQ_API_KEY`,
`XAI_API_KEY`, `MISTRAL_API_KEY`, `TOGETHER_API_KEY`, `GEMINI_API_KEY`, or the `apiKeyEnv` you name
for a custom provider. A provider with `kind: "anthropic"` talks to the Messages API; every other
provider uses `/chat/completions`. A custom entry with the same `id` replaces a built-in one.

## T3 Code

In **Settings → Providers → Add provider → Show more → Local ACP command**:

- Executable: absolute path to `vein`
- Arguments: `acp`

Then pick `vein` for a thread. T3 negotiates ACP v2 first; vein answers as v1 and T3 falls back
automatically. Set model and API-key environment variables on the server running T3 Code. Full
setup, permission behavior, verified scope and current limitations are in
[`docs/T3_CODE.md`](docs/T3_CODE.md).

## CLI

```text
vein                         open the terminal UI
vein run [options] [prompt]  run one turn and print the answer and a token summary
vein acp                     run as an ACP v1 agent over stdio
vein repl                    minimal line REPL fallback
vein models                  list configured models and provider status
vein sessions                list saved sessions
vein init <provider/model>   write .vein/config.json in the current directory
```

`vein run` options: `-m/--model provider/model`, `--cwd DIR`, `--mode build|plan`, `-y/--yolo`
(approve edits and commands), `--no-stats`.

In non-interactive `run`, mutations are denied unless `--yolo` is passed or the config sets
`"approval": "auto"`; reads and searches always run. `vein repl` prompts on stderr for approvals.
Inside the TUI, mutations open an approval modal (`y` once, `a` always for that tool this turn,
`n` reject, `d` never for that tool this turn).

## Terminal UI

The TUI is described in [`docs/TUI.md`](docs/TUI.md): design direction, palette, layout, keymap,
commands and the unslop review. Highlights:

- transcript with a continuous vein gutter; thoughts are muted, tool calls are summarized in place
- sidebar with session, context bar, **Efficiency** (estimated tokens saved this session) and keys
- responsive layout: sidebar hides below 100 columns or 30 rows; welcome state at 80×24 is tested
- `/model`, `/mode build|plan`, `/new`, `/sessions`, `/resume <id>`, `/help`, `/exit`
- `PgUp`/`PgDn` scroll; `Shift+Enter` inserts a newline; `Ctrl+C` clears the composer or quits when
  idle. A running turn cannot be cancelled from the TUI yet.

## Token efficiency

vein is designed around sending fewer tokens every turn. The defaults:

- system prompt about 110 tokens before `AGENTS.md` (capped at 6 000 characters), with no
  timestamps or per-turn text so prefix caches keep hitting
- only the current mode's tool schemas (`plan` sends three tools, `build` sends six)
- bounded tool results: `read` 160 lines default / 400 max, `grep` 100 matches default, `glob` 300
  paths, `bash` tail-limited to `maxToolOutputChars` (12 000 chars; errors at the end survive),
  `edit`/`write` return only a compact confirmation to the model while diffs go to the UI
- before every model call, conversation history is fitted to `maxInputTokens` (96 000): oldest
  tool results are replaced by one-line stubs first, then whole old turns are dropped with a count
  note, then bodies are clipped
- Anthropic's native endpoint gets `cache_control` breakpoints on the system prompt and last tool
  definition plus the prompt-caching beta header; OpenAI-compatible providers benefit from the
  stable tool/system prefix and their cache counters are reported

The math and tuning knobs are in [`docs/TOKEN_EFFICIENCY.md`](docs/TOKEN_EFFICIENCY.md). "Tokens
saved" is a local estimate from removed characters (`chars / 4`), not a billing figure.

## Tools and safety

| Tool | Plan mode | Approval | Notes |
| --- | --- | --- | --- |
| `read` | yes | never | plain lines + range header; `offset`/`limit` |
| `grep` | yes | never | regex via Blood's `pkg/regex`; skips `.git`, `node_modules`, `target`, build dirs, hidden files, files over 2 MiB |
| `glob` | yes | never | `*`, `**`, `?`, `{a,b}`; capped paths |
| `edit` | blocked | asks | exact replacement; refuses ambiguous matches unless `replace_all` |
| `write` | blocked | asks | full overwrite, parents created, atomic write |
| `bash` | blocked | asks | `/bin/sh -c`, default 120 s timeout, max 600 s, tail-limited output |

All tool paths resolve against the session workspace. Session files live in
`$XDG_DATA_HOME/vein/sessions` (default `~/.local/share/vein/sessions`), one JSON file per session,
written atomically; ids from clients are validated before use as filenames. Session files contain
prompts and tool output in plain text.

## Project layout

```text
package.blood          Blood manifest: deps, grants, pinned compiler
src/
  main.blood           CLI entry and argument parsing
  agent.blood          turn loop, tool dispatch, approvals
  provider.blood       OpenAI-compatible + Anthropic wire formats and SSE streaming
  context.blood        system prompt, AGENTS.md, pruning and context fitting
  tools.blood          tool schemas, previews, read/write/edit/bash/grep/glob
  config.blood         provider catalog, layered config, model resolution
  session.blood        session persistence and ISO timestamps
  rpc.blood            JSON-RPC envelopes and serialized stdout
  ui.blood             shared UI state, ACP notifications, TUI events and approval slot
  acp.blood            ACP v1 server, reader loop, worker pool
  tui_app.blood        pkg/tui interface, transcript, commands, approval modal, worker
  *_tests.blood        unit tests
docs/                  architecture, token efficiency, T3 Code, TUI design
config/                example config
```

More detail: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).

## Development

```sh
make test       # blood test
make lint       # blood lint (uses blood-lint.json)
make check      # blood check
make build      # blood build vein.main -o build/vein
make run        # build and launch the TUI
```

`blood-lint.json` allows stylistic lints where this codebase prefers explicit clones or deliberate
fallback values (`needless_clone`, `silent_catch`, `empty_catch_swallow`, etc.); correctness and
dead-code checks stay enabled. Tests cover config, providers, context pruning, tools, sessions,
JSON-RPC, TUI rendering/events and formatting.

CI runs check, lint, tests and a release build on Linux with Blood 0.0.23
(`.github/workflows/ci.yml`).

## Current scope and roadmap

v0.1.0 is a working harness, not a finished OpenCode replacement. Known limits:

- **MCP is not implemented yet.** ACP `mcpServers` are accepted but ignored, so T3 Code's injected
  `t3-code` MCP server and user MCP tools are not available to the model yet. This is the first
  roadmap item.
- **ACP v2 is not implemented.** T3 Code falls back to ACP v1; v2-only features (state updates,
  background work, subagents) are absent. T3 records context usage from `usage_update`, and
  vein's `PromptResponse` carries only `stopReason` (as in ACP v1).
- **ACP `session/load` replays text only** (user/assistant chunks), not tool calls/results.
- **MCP, skills, slash-command advertising and LSP are not built in.** `AGENTS.md` is the
  instruction mechanism; the TUI has its own slash commands, which are not advertised to ACP
  clients.
- **TUI has no mid-turn cancel** and hides the sidebar rather than collapsing it on tiny terminals.
- **`bash` cancellation:** ACP `session/cancel` aborts model HTTP streams and pending approvals
  promptly, but a shell command already running finishes or times out before the turn settles.
- **Unix only:** the shell tool uses `/bin/sh`; Windows is untested.
- Blood is pre-alpha and its TLS/crypto are unaudited; vein is not production-hardened. Provider
  keys stay in the environment and are never written into session files or error text.

## License

MIT. See [`LICENSE`](LICENSE). The logo SVGs in this repository are part of the project's MIT
licensed assets.
