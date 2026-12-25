# T3 Code integration

vein speaks the Agent Client Protocol (ACP) v1 over stdio. T3 Code runs it as a local ACP command.

Tested against **T3 Code 0.1.15**: a thread started with provider `vein` completed a read tool call
and returned the final reply through T3 Code's CLI (`t3 thread start --provider vein --wait`). T3
requests ACP v2 first; vein replies with protocol version 1 and T3 falls back to v1 automatically.

## Setup

1. Build or install `vein` so it is on the PATH of the machine running T3 Code (for a remote
   environment, that is the server machine, not the phone or browser):

   ```sh
   make build
   # or copy build/vein somewhere on PATH, e.g. ~/.local/bin/vein
   ```

2. Make sure the provider credentials are available to the T3 Code server process. The built-in
   providers are WeaMood and OpenCode Zen:
   - WeaMood: set `WEATMOOD_API_KEY`, or rely on the OpenCode key file
     `~/.config/opencode/secrets/weatmood.key` when it exists on the machine running T3 Code.
   - OpenCode Zen: set `OPENCODE_API_KEY`.

   Without a config, vein defaults to `weatmood/deepseek-v4.1-flash-1214`. To pick another model or
   add a custom gateway, create `~/.config/vein/config.json` or `<project>/.vein/config.json`, or
   set `VEIN_MODEL`. Example: [`config/vein.example.json`](../config/vein.example.json).

3. In T3 Code open **Settings → Providers → Add provider → Show more → Local ACP command**:

   | Field | Value |
   | --- | --- |
   | Executable | absolute path to `vein` (e.g. `/home/you/.local/bin/vein`) |
   | Arguments | `acp` (one argument) |
   | Display name | `vein` |

   The equivalent `settings.json` entry under `<t3-base-dir>/userdata/settings.json`:

   ```json
   {
     "providerInstances": {
       "vein": {
         "driver": "acpRegistry",
         "enabled": true,
         "config": {
           "source": "local",
           "commandPath": "/absolute/path/to/vein",
           "commandArgs": ["acp"]
         }
       }
     }
   }
   ```

4. Start a thread and pick a model. vein reports its 106 built-in models (plus any user models)
   through ACP `configOptions`. T3 Code caps a select option at 64 choices, so later OpenCode Zen
   models may need to be added under **Custom models** in T3 Code; they all remain available in the
   TUI and `vein models`. Models must resolve through vein's provider config.

## What works

- **Initialize and capabilities**: ACP v1, optional embedded resources (`embeddedContext: true`),
  `loadSession`, `session/list`, `session/resume`, `session/close`, `session/delete`. Images and
  audio are not accepted.
- **Sessions**: `session/new`, `session/prompt`, `session/cancel`, `session/load` (replays user and
  assistant text), `session/resume` (no replay), `session/list` with `cwd` filtering and ISO
  `updatedAt`, `session/close`, `session/delete`, `session/set_mode`, `session/set_config_option`.
- **Modes**: `build` (all tools) and `plan` (read-only; also enforced inside the agent loop).
- **Model picker**: one `select` config option with category `model`; switching updates the
  session's saved model and returns the refreshed options.
- **Streaming updates**: `agent_message_chunk`, `agent_thought_chunk`, `tool_call`,
  `tool_call_update` (`pending` → `in_progress` → `completed`/`failed`), `usage_update`.
- **Tool calls for T3 permission policy**: each tool call reports its kind (`read`, `search`,
  `edit`, `execute`), absolute file locations and the model's raw JSON input. This lets T3's
  auto-accept-edits mode recognize file mutations inside the workspace.
- **Approvals**: edits, writes and shell commands call `session/request_permission` with
  allow-once, allow-always, reject-once and reject-always options. T3 answers according to the
  thread's permission mode. Read/grep/glob never ask.
- **Stop**: `session/cancel` cancels the active job's `CancelSource`; in-flight model HTTP streams
  are aborted and pending approval waits return immediately. The prompt response is
  `{"stopReason":"cancelled"}`. A shell command already running cannot be interrupted mid-command
  and finishes (or hits its timeout) before the turn settles.
- **Concurrency**: up to eight prompt jobs run in parallel workers; different T3 threads stay
  independent. A second prompt on the same session while one is active gets a JSON-RPC error.

## Current limits

- **MCP servers are not connected yet.** T3 passes its `t3-code` MCP server (and the user's MCP
  servers) in `session/new` / `session/load`; vein accepts the field but does not start clients or
  advertise `mcpCapabilities.http`. T3 tools that depend on that server are therefore not exposed
  to the model. vein's own read/write/edit/bash/grep/glob tools work normally. This is the main
  roadmap item for T3 parity.
- **ACP v2 is not implemented.** T3 falls back to v1. Features that exist only in v2 (state
  updates, background work, subagents, replay markers) are not emitted.
- **Slash commands/skills are not advertised** through `available_commands_update`; T3's `/`
  provider command menu will not list vein commands.
- `session/load` replays user and assistant text chunks only; tool calls and tool results are not
  replayed during import.
- Session setup fields `additionalDirectories` and `mcpServers` are accepted but not activated.
- Prompts containing images or audio are outside the advertised capabilities.

The ACP reader and worker pool live in `src/acp.blood`; protocol notes and module boundaries are
in [`ARCHITECTURE.md`](ARCHITECTURE.md).
