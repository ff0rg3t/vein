# Terminal UI

`vein` with no arguments opens a full-screen TUI built on Blood's `pkg/tui` toolkit. It is the
primary interface; there is no graphical app.

## Direction

Written before implementing the screen, following the `unslop` skill (skill loaded and applied):

- **Product.** A fast, token-efficient coding agent for developers who live in a terminal.
- **Character.** Exact, quiet, a little visceral.
- **World.** A graphite instrument panel; the only saturated color is the bordeaux red of the
  existing `vein` logo, used like a vein running through the transcript.
- **Moments.**
  1. The transcript: a continuous one-column vein gutter with node glyphs that change by event
     (user, assistant, thought, tool running/ok/failed, error, meta), tool calls summarized in
     place, and an approval modal drawn over a dimmed workspace.
  2. The sidebar **Efficiency** figure: the estimated token count saved this session, the one
     large saturated number on the screen.
- **Signature.** The continuous vein gutter, connected to the logo's bordeaux red, extending
  through blank lines so the conversation reads as one flow rather than stacked cards.

## Palette

All surfaces use one cool graphite ramp; bordeaux is the single accent and appears only in the
logo wordmark, gutter nodes, focus border, active working dot and the saved-token number.

| Token | Hex | Use |
| --- | --- | --- |
| base | `#111316` | app background, transcript |
| sidebar | `#17191D` | top bar and sidebar |
| surface | `#1D2025` | composer input, approval detail |
| elevated | `#25292F` | keycaps, approval modal |
| border | `#30343A` | hairlines, dividers, empty context bar |
| border strong | `#474D56` | tool continuation glyphs |
| text | `#F0F1F3` | primary text, user messages |
| secondary | `#A1A7B0` | model, tool text, labels |
| muted | `#747C87` | thoughts, meta, captions |
| vein | `#E0202C` | markers, saved-token number, working dot |
| vein mid / dim | `#9A1826` / `#6E0F1F` | assistant marker, gutter line, focus border |
| success / error / warning | `#78AC94` / `#D77F81` / `#C9A86A` | tool/error/plan states only |

No hue gradients, glow, shadows, glass surfaces, cards inside cards, emoji or decorative charts.
The logo is shown as a 5-line block mark in the welcome state's left column, coloured in three
steps of bordeaux; it is hidden below 56 columns.

## Layout

- **Top bar (1 row, sidebar tint):** `vein` wordmark, current model, session title when the sidebar
  is visible, then right-aligned working indicator, mode and (when the sidebar is hidden) context
  percent.
- **Hairline divider.**
- **Body:** transcript on the left; a 28-column sidebar on the right when the terminal is at least
  100 columns wide and 30 rows tall. The transcript always fills the remaining width. On narrow or
  short terminals the sidebar disappears, the top bar shows context percent and the bottom hint row
  keeps the essential keys.
- **Transcript:** no boxes. Each row is `gutter glyph · content`. Lines are word-wrapped with
  `ui.tokens.wrap_break` to the measured viewport width and cached per item version/width. Blank
  lines separate conversation blocks, except consecutive meta lines (command output) which stay
  together. Scrolling is a tail-relative window: `PgUp`/`PgDn` move by nearly a viewport and are
  clamped to the content.
- **Sidebar sections:** Session (model, mode + short session id, workspace tail), Context (percent,
  used/window, 22-cell bar, one-line pruning note), Efficiency (saved-token figure, input/output
  and cached totals), Keys (compact keycaps), footer version. Nothing in the sidebar is decorative.
- **Composer:** a three-row rounded input box with a bordeaux focus hairline, placeholder
  `Ask vein to inspect, edit or explain…` while idle or `working…` while a turn runs. The hint row
  below shows keycaps on the left and `ctrl+c quit` on the right; while working it shows
  `● working · enter is paused until this turn finishes` and the scroll hint.
- **Welcome state (empty transcript):** logo mark plus a short product statement, one paragraph,
  and three example prompts. It is left-aligned next to the mark rather than centred, so the first
  screen reads as a composed workspace, not a splash screen.
- **Approval modal:** centred overlay (max width 70), elevated surface, bordeaux rounded hairline,
  dimmed backdrop. Contains tool title, kind, a 4-row quiet detail box with the raw arguments
  clipped to 480 characters, and keycap choices `y allow once`, `a always`, `n reject`,
  `d never`. `Esc` rejects once.
- **Model picker:** centred overlay (max width 78) on `/model`. Header shows `Select model` and
  `position / matches`; provider chips (`All`, `WeaMood`, `OpenCode`) show counts with the active
  filter raised; a single-line search input filters fuzzy across name, id and provider; a fixed
  list (8 rows on short terminals, 10 on ≥26 rows, 12 on ≥32 rows) shows display name on the left and
  `provider · context` on the right, with `◆` on the current model and `›` on the highlighted row.
  A muted detail line shows the highlighted model's full id; the key row lists
  `↑↓ move`, `enter select`, `tab provider`, `esc cancel`. Empty results keep the same frame with a
  concise hint instead of collapsing.

## Interaction

| Key | Action |
| --- | --- |
| `Enter` | send the prompt / run a slash command |
| `Shift+Enter` | newline in the composer |
| `PgUp` / `PgDn` | scroll transcript |
| `y` / `a` / `n` / `d` / `Esc` | answer approval modal (allow once, allow for tool this turn, reject, reject for tool this turn, reject) |
| `Ctrl+C` | clear non-empty composer; when empty and idle, quit. Ignored while a turn is running so the worker can settle before exit |
| `/help` | list commands and keys |
| `/model` | open the model picker |
| `/model <query>` | open the picker pre-filtered by a bare word/query |
| `/model <provider/model>` | switch directly (same as picking and pressing Enter) |
| `/mode [build\|plan]` | show or switch mode (plan is read-only) |
| `/new` | start a fresh TUI session |
| `/sessions` | list saved TUI sessions for this workspace |
| `/resume <id>` | load a saved TUI session |
| `/exit`, `/quit` | quit |

Model picker keys: type to filter (fuzzy terms across id, name and provider), `↑`/`↓` move with
wrap-around, `PgUp`/`PgDn` jump 8 rows, `Tab` / `Shift+Tab` cycle provider scope
(All → WeaMood → OpenCode Zen), `Enter` selects, `Esc` or `Ctrl+C` closes. Opening the picker
highlights the active model; changing the query selects the best-ranked match. Selecting a model
resolves credentials first and updates `cfg.contextWindow`, `maxInputTokens` and `maxTokens` to the
new model's catalog limits (with the sidebar context bar following the new window).

Text is sanitized with `terminal.has_term_hazard` / `terminal.sanitize_visible` before it enters
the transcript or approval modal, so model or tool output cannot inject terminal control
sequences. Mouse tracking is disabled; focus and hover effects are not needed for a keyboard-first
screen.

## State and worker

The TUI thread is the only owner of `tui.run`, the terminal and its state. A single forked worker
takes turns from a queue so the UI stays responsive: streaming text and thoughts merge into items,
tool events update the matching tool item by id, the usage event updates context, and the final
`done` event restores the saved session (messages, title, cumulative usage) and updates the
Efficiency figure with the turn's saved characters. Sessions are persisted through the same JSON
store as ACP sessions, tagged `"origin": "tui"`, so the TUI and T3 Code do not mix threads.

Known limits: there is no mid-turn cancel in the TUI (Ctrl+C is intentionally swallowed while the
worker runs; use T3 Code, the CLI, or wait for the turn to end). The sidebar hides on terminals
smaller than 100×30 rather than collapsing into a partial column. Streaming redraws happen per
event, not on a timer, so a quiet long-running model call shows a static `● working` rather than a
spinner animation.

## Unslop pass record

Audit of the first working render found: redundant "tokens saved" copy repeating the big number,
mode/session line overflowing and clipping to `sess_b…`, sidebar visible at heights where it would
overflow, the model list looking like extra log noise, and meta lines separated by blank rows. The
pass fixed spacing/copy/overflow (shorter ids and context line, compact sidebar with a 30-row
visibility threshold, grouped meta lines), kept one bright number and one accent, removed all
non-functional decoration, and left the welcome/approval moments as the only places with extra
visual weight. Final checks: no emoji icons, no gradients/glows, consistent 4-cell rhythm inside
the sidebar and 2-cell transcript padding, bounded wrapping at 80×24 and 112×34 via PTY captures
and `tui.TestApp` tests.
