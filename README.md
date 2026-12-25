# handoff

Cross-agent session handoff briefs for **Claude Code**, **Codex CLI**, and **OpenCode**, written in [Blood](https://github.com/anomalyco/blood).

Switching from one coding agent to another usually means re-explaining the goal, the constraints, and what already broke. `handoff` reads the previous agent's local session transcript plus the live git state of your repo, and prints a compact Markdown brief (or JSON) that the next agent can start from.

- **100% local and deterministic.** No network, no LLM calls, no API keys.
- **One native binary.** Built with Blood 0.0.22, about 6.6 MB because it links the pure-Blood SQLite reader `bsqlite`. No runtime dependencies besides `git`, and no `sqlite3` CLI.
- **Reads all three agents' local stores** and auto-detects the format of an explicit transcript.

## Example

Real output of the compiled binary on `fixtures/claude-session.jsonl`, run against a git repo with staged, unstaged, and untracked changes:

```console
$ handoff --session fixtures/claude-session.jsonl --repo /tmp/hf-repo
```

```markdown
# Handoff: Claude Code session

Handoff brief from a previous coding-agent session.

## Source

- Agent: Claude Code
- Session: `fixtures/claude-session.jsonl`
- Session cwd: `/work/api`
- Repo: `/tmp/hf-repo`
- Last record: 2026-12-24T08:05:10.000Z
- File modified: 2026-12-25 05:23 UTC

## Goal

> Add a token-bucket rate limiter to the public API in src/server.ts. Don't change the public response schema, and keep the existing tests passing.

## Latest request

> Fix the failing burst test. Never disable tests to make them pass.

## Constraints

- [turn 1] Add a token-bucket rate limiter to the public API in src/server.ts. Don't change the public response schema, and keep the existing tests passing.
- [turn 2] Fix the failing burst test. Never disable tests to make them pass.

## Files touched

- `src/rateLimit.ts` (staged)
- `src/server.ts` (modified)
- `README.md` (modified)
- `notes.txt` (untracked)

## Verification

- `npm test` — FAILED
  - FAIL src/server.test.ts ● returns 429 after burst Tests: 1 failed, 12 passed
- Tool calls that returned errors: 1

## Git state

- Branch: `main`
- HEAD: `bd3b29f` initial api scaffold
- Working tree: dirty (1 staged, 2 unstaged, 1 untracked)

```
# unstaged
 README.md     | 1 +
 src/server.ts | 2 +-
 2 files changed, 2 insertions(+), 1 deletion(-)
# staged
 src/rateLimit.ts | 1 +
 1 file changed, 1 insertion(+)
```

## Last assistant message

> One test fails: the burst test expects 429 but gets 200 because the bucket refills too fast.

## Session health

- Turns: 4 (2 user prompts, 2 assistant messages)
- Transcript size: 4.9 KB
- Estimated tokens: ~1,274 (bytes / 4)
- Last reported context: ~11,960 tokens
- No size warnings.
```

`handoff list` across the three agents (fake `HOME` with one session per agent):

```console
$ handoff list --repo /tmp/hf-repo
Sessions for /tmp/hf-repo
AGENT      SIZE       TURNS  MODIFIED              PATH
opencode   1.5 KB     3      2026-12-25 05:24 UTC  /tmp/hf-home/.local/share/opencode/storage/session/proj1/ses_01.json
codex      3.5 KB     4      2026-12-24 04:00 UTC  /tmp/hf-home/.codex/sessions/2026/12/24/rollout-2026-12-24T09-00-00-22222222-bbbb.jsonl
claude     4.9 KB     4      2026-12-24 03:00 UTC  /tmp/hf-home/.claude/projects/-tmp-hf-repo/11111111-aaaa.jsonl
3 sessions, newest first.
```

## Install

Requires the Blood toolchain (built and tested with `blood 0.0.22`) and `git` on `PATH`.

```sh
git clone https://github.com/Mrgon134/handoff
cd handoff
blood build --release -o handoff
./handoff --help
# optional
install -m 755 handoff ~/.local/bin/handoff
```

## Usage

```text
handoff — cross-agent session handoff briefs for Claude Code, Codex CLI, and OpenCode

USAGE
  handoff [generate] [flags]    Brief for the newest session of this repo (default)
  handoff list [flags]         List local sessions for this repo across agents

FLAGS
  --from auto|claude|codex|opencode          Which agent's sessions to consider (default: auto)
  --to markdown|claude|codex|opencode|cursor|json
                                             Tailor the brief for the target agent (default: markdown)
  --session <path>                           Parse this transcript (.jsonl/.json), OpenCode session file,
                                             or OpenCode database (opencode.db or opencode.db#<session_id>)
  --repo <dir>                               Repository to inspect (default: current directory)
  --out <file>                               Write the brief to a file instead of stdout
  --max-chars <n>                            Maximum size of the brief in bytes (default: 6000, 0 = unlimited)
  -h, --help                                 Show this help
  -V, --version                              Show version

ENVIRONMENT
  HOME, CLAUDE_CONFIG_DIR, CODEX_HOME, XDG_DATA_HOME locate the agents' session stores.

Everything runs locally. No network access and no LLM calls.
```

| Command / flag | What it does |
|---|---|
| `handoff` | Finds the newest local session for the repo across all three agents and prints a Markdown brief. |
| `handoff generate` | Explicit alias for the default command. Same output. |
| `handoff list` | Lists discovered sessions for the repo: agent, size, turns, modified time (UTC), path. Newest first. |
| `--from auto\|claude\|codex\|opencode` | Restrict discovery to one agent. With `--session`, a value that disagrees with the detected format is an error. |
| `--to markdown\|claude\|codex\|opencode\|cursor\|json` | `markdown` is the generic brief. `claude`, `codex`, `opencode`, and `cursor` change only the instruction line under the title so it addresses that agent. `json` prints a `handoff/v1` object. |
| `--session <path>` | Parse this `.jsonl` / `.json` transcript, an OpenCode storage session file (`storage/session/<project>/ses_*.json`), or an OpenCode database (`opencode.db`, or `opencode.db#<session_id>`), instead of discovering one. A database path without a session id uses the newest root session whose directory matches the repo, or the newest root session if none match. |
| `--repo <dir>` | Repo to match sessions against and to snapshot with git. Default: current directory (`$PWD`). |
| `--out <file>` | Write the brief to a file. The confirmation goes to stderr. |
| `--max-chars <n>` | Maximum brief size in bytes (default 6000, `0` = unlimited). The brief is first shortened section by section; if still too long it is cut at a line boundary and ends with `_(truncated to --max-chars)_`. For `--to json`, the limit applies to the embedded `brief_markdown`. |
| `-h`, `--help`, `-V`, `--version` | Help and version (`handoff 0.2.0`). |

Exit codes: `0` success, `1` runtime problem (no session found, missing file, undetectable format, unwritable output), `2` usage error (unknown flag, invalid value).

### Pipe into the next agent

```sh
# Claude Code session -> Codex
handoff --from claude --to codex | codex exec

# Codex session -> Claude Code
handoff --from codex --to claude | claude -p

# Save a brief and hand it to OpenCode
handoff --to opencode --out HANDOFF.md
```

These pipe forms follow each CLI's documented stdin behavior and were not executed here, because those agent CLIs are not installed on the build machine.

## What the brief contains

- **Goal**: the first substantive user prompt, with injected blocks such as `<system-reminder>` and `<environment_context>` removed. Meta records, sidechains, and local-command caveats are skipped.
- **Latest request**: the last substantive user prompt.
- **Constraints**: user lines containing markers such as "don't", "do not", "never", "must", "keep", "avoid", "without", "should not", each prefixed with the user prompt turn it came from, for example `- [turn 3] Don't touch the migrations folder.`. Turns count substantive user prompts from 1 (the goal is turn 1). If the same line (after whitespace collapsing, case-sensitive) is repeated in a later prompt, it is listed once, at the later turn, so the list stays in turn order. This is keyword matching, so a line can be listed even when the marker is incidental. Lines that start with `DECISION:` or `REJECTED:` are listed under Decisions instead.
- **Decisions**: explicit `DECISION:` and `REJECTED:` lines from user prompts and assistant messages. Matching is case-insensitive and ignores optional Markdown list bullets or numbering (`- DECISION: ...`, `1. REJECTED: ...`). The section is omitted when no markers are present. Each line shows the 1-based conversation turn (user prompts and assistant text messages, in order), the speaker, the kind, and the cleaned text, for example `- [turn 2] assistant rejected: Redis as the only store.`. The section names the source session so a later reader can jump back to that turn. Markdown keeps the most recent decisions when the brief is shortened.
- **Files touched**: files edited, written, or patched by tool calls (`Edit`, `Write`, `MultiEdit`, `NotebookEdit`, Codex `apply_patch`, OpenCode `edit`/`write`/`patch`), made repo-relative, plus files currently dirty in git, tagged `(staged)`, `(modified)`, `(staged + unstaged)`, or `(untracked)`.
- **Verification**: shell commands that look like tests, builds, or lints (`npm test`, `cargo test`, `pytest`, `go test`, `blood test`, `tsc`, `eslint`, ...), marked `passed`, `FAILED`, or `result unknown` from the tool result (`is_error`, Codex exit codes, OpenCode `status: error` or `metadata.exit`). A check followed by later file-modifying tool calls in the same session is marked `*(stale — N edit(s) after)*`, where N counts Edit, Write, MultiEdit, NotebookEdit, Codex `apply_patch`, and OpenCode `edit`/`write`/`patch` calls after it. Read-only calls such as `Read`, `Glob`, and `Grep`, and shell commands, are not counted. A later re-run of the check after those edits is fresh. When any tool call returned an error, the section also ends with `Tool calls that returned errors: N`.
- **Dead ends**: failed tool calls that are not already listed as verification checks, such as a failed `npm install`, `curl`, migration script, `git apply`, or edit. Each line shows the 1-based call order, the command or tool name (plus edited files when there is no command), and a clipped error snippet. The section is omitted when there are none. Failed verification commands stay under Verification and are not repeated here. Markdown keeps the most recent dead ends when the brief is shortened.
- **Git state**: branch, short HEAD and subject, clean/dirty with staged/unstaged/untracked counts, and `git diff --stat` for unstaged and staged changes. Non-git directories are reported as such.
- **Session health**: turns (user prompts + assistant text messages), transcript size, estimated tokens (bytes / 4), the last provider-reported context size when the transcript records one, and warnings when the transcript is over ~100k estimated tokens or over 50 turns.

## JSON output

`--to json` prints one `handoff/v1` object. Since 0.2.0, `constraints` is an array of objects instead of strings, and each `verification` entry carries `stale` and `edits_after`:

```json
{
  "schema": "handoff/v1",
  "constraints": [
    {"turn": 1, "text": "Don't touch the migrations folder."},
    {"turn": 4, "text": "No need to avoid the migrations folder now."}
  ],
  "verification": [
    {"command": "npm test", "status": "ok", "stale": true, "edits_after": 2},
    {"command": "npm test", "status": "ok", "stale": false, "edits_after": 0}
  ]
}
```

`decisions` lists explicit `DECISION:` / `REJECTED:` lines. Each entry carries `kind`, `speaker`, conversation `turn`, cleaned `text`, the source `session` path, and a jump-back `ref` of the form `<session>#turn-<N>`:

```json
{
  "decisions": [
    {"kind": "decision", "speaker": "user", "turn": 1, "text": "Use a token bucket, not a leaky bucket.", "session": "fixtures/claude-session.jsonl", "ref": "fixtures/claude-session.jsonl#turn-1"},
    {"kind": "rejected", "speaker": "assistant", "turn": 2, "text": "Redis as the only store.", "session": "fixtures/claude-session.jsonl", "ref": "fixtures/claude-session.jsonl#turn-2"}
  ]
}
```

`failed_tool_calls` is still the total count of tool calls that returned errors. `dead_ends` lists the failed calls that are not verification checks:

```json
{
  "failed_tool_calls": 3,
  "dead_ends": [
    {"tool": "Bash", "command": "npm install", "files": [], "detail": "npm ERR! code ERESOLVE unable to resolve dependency tree", "order": 1},
    {"tool": "Edit", "command": "", "files": ["src/server.ts"], "detail": "old_string not found in file", "order": 2}
  ]
}
```

The other fields are unchanged: `source`, `goal`, `latest_request`, `files_touched`, `git`, `health`, `last_assistant_message`, and `brief_markdown` (the Markdown brief, honoring `--max-chars`).

## Supported formats

| Agent | Discovered from | Parsed records |
|---|---|---|
| Claude Code | `$CLAUDE_CONFIG_DIR/projects/<encoded-repo>/*.jsonl` (default `~/.claude/projects`) | `user` / `assistant` records; string or block content; `tool_use` (`name`, `input`); `tool_result` (`is_error`); `usage` for context size |
| Codex CLI | `$CODEX_HOME/sessions/**/*.jsonl` (default `~/.codex/sessions`), including flat files | `session_meta` / `turn_context` cwd; `response_item` messages, `function_call` (`exec_command`, `shell`), `custom_tool_call` (`apply_patch`), `local_shell_call`, and their outputs; `event_msg` prompts only when the rollout has no roled response items; `token_count` |
| OpenCode (legacy file storage) | `$XDG_DATA_HOME/opencode/storage/session/<project>/ses_*.json` (default `~/.local/share/opencode`), with `storage/message/<session>/` and `storage/part/<message>/` | session `directory`; user/assistant text parts; tool parts with `state.input`, `state.status`, `state.metadata.exit`; `patch` parts |
| OpenCode export | `--session` pointing at `opencode export` JSON (`info` + `messages[].parts`), or JSONL of messages with `parts` | same as above |
| OpenCode SQLite | `$XDG_DATA_HOME/opencode/opencode.db` and channel databases `opencode-<channel>.db` (default `~/.local/share/opencode`). `--session` accepts the database path, optionally with `#<session_id>` | Read-only via the pure-Blood `bsqlite` package (Blood `v0.0.22`), including WAL databases. Current layout: `session_v2`, `session_message`, and `session_part`. Earlier SQLite layout: `session`, `message`, and `part`. Rows are converted to the OpenCode export shape and parsed by the same OpenCode parser. Child sessions (`parent_id` set) are skipped during discovery, but can be opened with an explicit `#<session_id>`. If both layouts contain the same session id, the v2 rows are used. |

Session matching: inside a git work tree, sessions are matched against the repository top-level, so running from a subdirectory still finds them. Sessions whose recorded cwd is a subdirectory of the repo are included. Outside git, only sessions whose cwd equals the directory are matched. Claude Code sessions are also matched by the encoded project directory name.

## Benchmark

Measured on Linux x86_64 (8 CPUs), release build, wall-clock time of the compiled binary including process startup and the git snapshot. Reproduce with `bench/run-bench.sh`.

| Workload | Runs | Median | Min | Max |
|---|---|---|---|---|
| `--version (startup)` | 20 | 1.659 ms | 1.556 ms | 1.934 ms |
| `claude fixture (markdown)` | 20 | 9.251 ms | 8.734 ms | 9.569 ms |
| `codex fixture (markdown)` | 20 | 9.566 ms | 8.761 ms | 10.607 ms |
| `opencode export (json)` | 20 | 9.685 ms | 9.122 ms | 18.415 ms |
| `opencode.db sqlite (markdown)` | 20 | 14.281 ms | 13.440 ms | 15.812 ms |
| `10MB / 20k-line JSONL` | 10 | 73.592 ms | 67.691 ms | 77.197 ms |
| `10MB / 20k-line JSONL (--to json)` | 10 | 74.955 ms | 73.867 ms | 82.976 ms |

Binary size: **6,573,440 bytes** (`blood build --release`). The increase from 900,480 bytes is the linked `bsqlite` reader.

The large transcript is a generated Claude Code-style JSONL: 20,000 lines, 11,244,272 bytes (`bench/big-claude.jsonl` is not committed; regenerate it as described in `bench/README.md`).

## Limitations

- OpenCode SQLite support covers `opencode.db` and `opencode-<channel>.db`. A database that is corrupt, empty of sessions, or missing both session tables is skipped during discovery and reported as an error when passed with `--session`.
- Codex rollouts compressed by Codex itself (`rollout-*.jsonl.zst`) are not read. Decompress them first, or pass a plain `.jsonl`.
- Claude Code subagent transcripts (`<session>/subagents/*.jsonl`) are not discovered.
- Constraint and verification detection are keyword heuristics, not semantic analysis. Turn tags show when each constraint was stated, but a later constraint that contradicts or lifts an earlier one does not remove it; both stay listed, and the receiving agent has to compare their turns.
- Decisions are collected only from explicit `DECISION:` / `REJECTED:` line-start markers. Unmarked prose is ignored. Decision turns count user prompts and assistant text messages in conversation order, which is a different numbering from constraint turns (those count user prompts only).
- Staleness counts file-modifying tool calls recorded in the session after each check. It does not record the git commit each check ran against, and it does not see edits made through shell commands (redirects, `sed -i`, formatters, `git checkout`) or edits made outside the session. Failed edit calls are counted too.
- Estimated tokens are `bytes / 4`, a rough size signal, not a tokenizer count.
- Timestamps in `list` are shown in UTC.
- The default repo directory comes from `$PWD`. If `PWD` is unset, pass `--repo`.
- Tested on Linux x86_64 only.

## Development

```sh
blood check
blood lint
blood test          # unit tests for parsers, detection, CLI parsing, truncation
blood build --release -o handoff
tests/e2e.sh        # end-to-end tests against the compiled binary
bench/run-bench.sh  # benchmark
```

## License

MIT. See [LICENSE](LICENSE).
