# vein

`vein` is an AI coding-agent harness written in Blood (`package.blood` + `src/*.blood`).

- Use `blood test` during the edit loop and `blood check`, `blood lint`, `blood build vein.main -o build/vein` before finishing.
- Keep the harness fast and token-efficient: stable system prompt, compact tool output, bounded context. Read `docs/TOKEN_EFFICIENCY.md` before changing prompts, tool results, or context handling.
- Front ends: TUI (`src/tui_app.blood`, `pkg/tui`), CLI (`src/main.blood`), and ACP v1 for T3 Code (`src/acp.blood`). See `docs/ARCHITECTURE.md`, `docs/TUI.md`, and `docs/T3_CODE.md`.
- Permissions: read/search tools never ask; edit/write/bash ask the active UI. Plan mode is read-only in both the tool list and the agent loop.
- `blood-lint.json` allows selected stylistic lints; do not weaken correctness lints.
- Blood 0.0.23 is pinned in `package.blood`. Deps: `http`, `http.tls`, `regex`, `tui` (needs `ffi: Ffi {}`).
- Built-in providers are only `weatmood` (WeaMood, 13 models) and `opencode` (OpenCode Zen, 9 free models), defined in `src/config.blood` and `src/models.blood`. Credentials: `WEATMOOD_API_KEY` or `~/.config/opencode/secrets/weatmood.key`; `OPENCODE_API_KEY`. Other providers require a custom `providers` entry.
