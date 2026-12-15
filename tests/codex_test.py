"""End-to-end command tests in an isolated home. No Codex account needed."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

repo = Path(__file__).resolve().parents[1]
skill = repo / "skills/project-brain"
with tempfile.TemporaryDirectory(prefix="codex test ") as temp:
    home = Path(temp).resolve()
    config = home / "hooks.json"
    env = dict(os.environ, HOME=temp, USERPROFILE=temp, CODEX_HOME=temp,
               CLAUDE_PROJECT_DIR=str(home / "other"))

    def run(script, *args, ok=True):
        return subprocess.run([sys.executable, "-I", "-B", str(script), *args],
                              env=env, check=ok, capture_output=True)

    installer = repo / "install-codex.py"
    config.write_text("{")
    assert run(installer, ok=False).returncode and config.read_text() == "{"
    existing = {"hooks": {"SessionStart": [{"hooks": [{"type": "command", "command": "other"}]}]}}
    config.write_text(json.dumps(existing))
    run(installer)
    run(installer)
    hooks = json.loads(config.read_text())["hooks"]
    assert len(hooks["SessionStart"]) == 2 and len(list(home.glob("hooks.json.bak.*"))) == 1
    root = home / "workspace"
    brain = root / ".project-brain"
    brain.mkdir(parents=True)
    nested = root / "nested"
    nested.mkdir()
    source = brain / "index.md"
    source.write_text("# Project Brain\n\n## sample  (unique-marker)\n")
    target = brain / "index.compact"

    def hook(name, cwd=nested):
        cmd = hooks[name][-1]["hooks"][0]["command"]
        data = json.dumps({"hook_event_name": name, "cwd": str(cwd)})
        result = subprocess.run(cmd, shell=True, cwd=home, env=env, input=data,
                                capture_output=True, text=True, check=True)
        assert not result.stderr, result.stderr
        return result.stdout

    assert "unique-marker" not in hook("SessionStart")
    hook("PostToolUse")
    assert not target.exists()
    run(skill / "brain-trust", str(root), "--yes")
    context = json.loads(hook("SessionStart"))["hookSpecificOutput"]["additionalContext"]
    assert "unique-marker" in context and "Where to save" in context
    assert "systemMessage" in json.loads(hook("Stop"))
    hook("PostToolUse")
    assert target.exists() and not hook("Stop")
    assert "Where to save" in json.loads(hook("SessionStart"))["hookSpecificOutput"]["additionalContext"]
    source.write_text("# Project Brain\n\n## sample  (changed-marker)\n")
    os.utime(target, (1, 1))
    hook("PostToolUse")
    assert "changed-marker" in target.read_text(encoding="utf-8")
    (nested / ".project-brain").mkdir()
    assert not hook("SessionStart")
    (nested / ".project-brain" / "index.md").write_text("# Private child")
    assert "changed-marker" not in hook("SessionStart")
    assert "changed-marker" in hook("SessionStart", root)
    run(installer, "--remove")
    assert json.loads(config.read_text()) == existing
