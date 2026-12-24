# Codex hooks and separate workspaces

Use Python 3.9+ and a local Codex client with [command hooks](https://developers.openai.com/codex/hooks/).
Keep this checkout in a stable directory only you can modify. Hook trust covers the
command string. It cannot protect against someone replacing the script behind it.
Review updates before switching versions. Do not install from a branch that other
people can change under you.

## Connect an existing workspace

From the reviewed Project Brain checkout (use `python` for Python 3 on Windows):

```sh
python3 -I install-codex.py
python3 -I skills/project-brain/brain-check /path/to/workspace
python3 -I skills/project-brain/brain-trust /path/to/workspace
```

The workspace is the **parent** of `.project-brain/`. Review its contents before
confirming trust. Skip the last step for an already trusted workspace. Starting
from scratch? Create `.project-brain/index.md` with a heading and a project section
such as `## garden  (Python)`. Add topics using the [format guide](../skills/project-brain/references/format.md).

1. Open Codex CLI and use `/hooks` to inspect and trust the three commands.
   This is separate from approving a workspace in Project Brain.
2. Start a fresh local session inside your workspace. Ask which project is active
   and what was last verified. Compare the answer with your index.
3. For durable workflow instructions, point your workspace AGENTS.md at the
   [save and recall rules](../skills/project-brain/SKILL.md). The installer leaves
   your instructions and Claude Code settings alone. To stop Codex keeping project facts in
   its own memory, run `brain-agents --yes` ([other agents' memory](other-agents.md)).

| Event | What happens |
| --- | --- |
| SessionStart | Reads the nearest trusted map. If compact is missing or older than index.md, renders a bounded view in memory. Adds where to save, and to read index.md for what is already done. |
| PostToolUse | Checks timestamps and regenerates stale or missing compact indexes from the Markdown source. |
| Stop | Reports a stale or missing compact index if one remains. It does not detect unsaved decisions. |

If hook execution is unavailable, read index.md directly. Run `brain-compact`
and `brain-check` with the same Python interpreter and workspace after edits.
Hook delivery depends on the client. These hooks never approve a workspace,
write topic prose, run SSH or publish a backup.

## Multiple servers

For example, keep a billing service on host A and a documentation project on host B.
Run the client and install hooks separately on each host where you want local
automation. A laptop session running SSH commands still has a laptop working
directory. Explicitly read the remote workspace's own rules before making changes.
Keep each backup private with a separate verified destination. Use a separate
read-only summary for cross-host analysis. No automatic copying is required.

Within one host, a nested .project-brain directory stops discovery even when
incomplete or untrusted. Agents working in the same workspace share files.
Coordinate edits with Git or a single writer. There is no distributed lock.

## Upgrade or remove

Existing 2.8.x Markdown and Claude Code hooks need no migration. The installer
merges the three command groups into CODEX_HOME/hooks.json (default ~/.codex),
backs up an existing file before changing it and skips identical definitions.
Run `python3 -I install-codex.py --remove` with the same interpreter and checkout
before moving either. Restart Codex. Removal preserves other hooks and memory.

## Windows

Codex runs a hook on Windows with `cmd.exe /C "<command>"` unless you set another hook shell.
The installer quotes the interpreter and script paths for that, so a checkout under
`C:\Users\Jan Kowalski\` or Python under `C:\Program Files\` works. CI runs the installer,
all three hooks and `--remove` on Windows from folders with spaces in their names.
If you configured PowerShell as the hook shell, a quoted path needs `& ` in front of it: edit
the three commands in hooks.json, or add a `commandWindows` with that form.
