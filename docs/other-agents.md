# Other agents' memory: one brain, no second copy

Many coding agents keep a memory of their own on your computer. Facts from a session land
there without review: a server's address, a deploy command with its token, a password typed
on another server. The brain then has a rival that drifts, and nobody checks what is in it.

Two tools deal with that (2.10):

- **`brain-leaks`** looks first. It is read-only: it lists the memory and rules files agents
  keep on this computer and flags possible secrets in them, values hidden.
- **`brain-agents`** stops new copies. It writes a short redirect into each installed agent's
  global rules: if a `.project-brain/` is above you, that is where project facts go, not your
  own memory, and secrets go nowhere.

Both hook-based agents (Claude Code and Codex) also get one fixed line at session start that
says the same thing, so no instruction by hand is needed before you start work.

## Check what is already stored

```sh
~/.claude/skills/project-brain/brain-leaks             # one line per agent
~/.claude/skills/project-brain/brain-leaks --details   # file:line, kind, masked value, what to do
```

`install.sh` prints the one-line summary at the end (skip it with `PROJECT_BRAIN_NO_SCAN=1`).
Exit status 1 means a possible secret was found. Server addresses are reported as info.

| Option | Adds |
| --- | --- |
| `--workspace DIR` | agent files kept inside projects under DIR: Aider chat history, Cline `memory-bank/` |
| `--transcripts` | full session logs of Claude Code, Codex and Gemini CLI (large, slower; expect some noise, logs hold code and test data) |
| `--history` | read every file copy editors keep (see below); by default only their names are checked |
| `--path P` | any file or folder, such as a tool not listed below or your brain itself |
| `--json` | every finding, machine-readable |

A value is never printed. A key shows its first four characters and its length, a short
password only two. A public IPv4 address shows its first two parts. Private, Tailscale and
public DNS addresses are not reported.

If something is real: **rotate it first** (the file may have gone to the model provider with
every session), then delete it from the file and its backups, then run `brain-agents --yes`.

## Point the agents at the brain

```sh
~/.claude/skills/project-brain/brain-agents          # shows what would change
~/.claude/skills/project-brain/brain-agents --yes    # writes it
~/.claude/skills/project-brain/brain-agents --remove --yes
```

Only agents whose config folder exists are touched. A shared rules file with your text is
backed up (`<file>.bak-<timestamp>`) and the block goes on top; `--remove` gives the file
back exactly. Agents that read a folder of rule files get their own `project-brain.md`.
The block names no path, so it does nothing in folders without a brain.
Limit it with `--agent codex` (repeatable).

## Where each agent keeps things

Paths come from each tool's documentation (December 2026). Tools change: if yours moved,
use `--path` and please open an issue.

| Agent | Own memory (scanned by brain-leaks) | Global rules (brain-agents writes) | Docs |
| --- | --- | --- | --- |
| Claude Code | `~/.claude/projects/*/memory*/` | SessionStart hook; `MEMORY.md` via `brain-bootstrap` | — |
| Codex | `$CODEX_HOME/memories*/` (off unless `[features] memories = true`) | `$CODEX_HOME/AGENTS.md`, or `AGENTS.override.md` when that is used | [memories](https://developers.openai.com/codex/memories), [AGENTS.md](https://developers.openai.com/codex/guides/agents-md) |
| Antigravity | `~/.gemini/antigravity/knowledge/` (best effort) | `~/.gemini/GEMINI.md` | [rules](https://antigravity.google/docs/rules) |
| Gemini CLI | `~/.gemini/GEMINI.md` (Auto Memory patches land here) | `~/.gemini/GEMINI.md` (same file) | [memory](https://geminicli.com/docs/tools/memory), [auto memory](https://geminicli.com/docs/cli/auto-memory/) |
| Windsurf | `~/.codeium/windsurf/memories/` | `~/.codeium/windsurf/memories/global_rules.md` | [memories](https://docs.windsurf.com/windsurf/cascade/memories) |
| Devin Desktop | — | `~/.devin/global_rules.md` | [customizations](https://docs.devin.ai/desktop/cascade/memories) |
| OpenCode | — | `~/.config/opencode/AGENTS.md` | [rules](https://opencode.ai/docs/rules/) |
| Kiro | — | `~/.kiro/steering/project-brain.md` (`KIRO_HOME`) | [steering](https://kiro.dev/docs/steering/) |
| Cline | `memory-bank/` inside a project (`--workspace`) | `~/Documents/Cline/Rules/project-brain.md` | [rules](https://docs.cline.bot/customization/cline-rules) |
| Continue | — | `~/.continue/rules/project-brain.md` | [rules](https://docs.continue.dev/customize/deep-dives/rules) |
| Aider | `.aider.chat.history.md` in each repo (`--workspace`) | — | [config](https://aider.chat/docs/config/aider_conf.html) |
| Cursor | — | no file: paste the block into its Rules settings | [rules](https://cursor.com/docs/context/rules) |

### File copies editors keep

Not memory, but the same kind of leak: editors save a copy of files you edit, a secret file
included, and that copy may get looser permissions than the original (seen in practice: a key
kept `600` was copied as `644`; a private SSH key whose original was long deleted still sat in
Windsurf's history). By default `brain-leaks` checks the ORIGINAL names of these copies (`.env`,
`*key*`, `*token*`, `*secret*`, `*.pem`, `id_rsa`, ...). For a name that matches, it reads the
first 4 KB of the copies, only to recognise a header: a private key is reported as **high**
("confirmed by its header"), a certificate or public key as not a secret. Nothing read is
printed. `--history` reads the content of every copy.

| Where | What |
| --- | --- |
| `<data>/User/History/` of VS Code, Cursor and Windsurf (desktop: `~/.config/<App>`, `~/Library/Application Support/<App>`, `%APPDATA%\<App>`; SSH remote: `~/.vscode-server/data`, `~/.cursor-server/data`, `~/.windsurf-server/data`) | local history, a copy per save; `entries.json` names the original file. Keep secrets out with the `workbench.localHistory.exclude` setting. |
| `~/.codeium/windsurf/code_tracker/` | Windsurf's copies of files Cascade worked on (seen on disk, not documented) |

Cloud-side memory (an agent's memory kept on its vendor's servers) cannot be seen from your
computer. Check it in that product's settings. With Windsurf or Cursor over SSH, the agent's own
memory and global rules live on the computer running the editor: run both tools there too.
