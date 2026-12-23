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
    assert "Recall: this map leaves out finished work" in context
    assert "systemMessage" in json.loads(hook("Stop"))
    hook("PostToolUse")
    assert target.exists() and not hook("Stop")
    context = json.loads(hook("SessionStart"))["hookSpecificOutput"]["additionalContext"]
    assert "Where to save" in context and "Recall: this map leaves out finished work" in context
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

    # Spaces everywhere a Windows user meets them: the checkout ("C:\Users\Jan Kowalski\...") and the
    # interpreter ("C:\Program Files\Python\python.exe"). Codex runs a hook with `cmd.exe /C "<command>"`
    # on Windows and `$SHELL -lc <command>` elsewhere; subprocess(shell=True) does the same, so the
    # quoting written by the installer is what gets tested.
    import shutil
    spaced = home / "Project Brain checkout"
    shutil.copytree(skill, spaced / "skills/project-brain",
                    ignore=shutil.ignore_patterns("__pycache__"))
    shutil.copy2(installer, spaced / "install-codex.py")
    venv = home / "Python with space"
    subprocess.run([sys.executable, "-m", "venv", "--without-pip", str(venv)], check=True,
                   capture_output=True)
    python = venv / ("Scripts/python.exe" if os.name == "nt" else "bin/python")
    before = config.read_text()
    subprocess.run([str(python), "-I", "-B", str(spaced / "install-codex.py")], env=env,
                   check=True, capture_output=True)
    hooks = json.loads(config.read_text())["hooks"]
    command = hooks["SessionStart"][-1]["hooks"][0]["command"]
    assert "Project Brain checkout" in command and "Python with space" in command, command
    assert len(hooks["SessionStart"]) == 2 and len(hooks["Stop"]) == 1, hooks
    source.write_text("# Project Brain\n\n## sample  (spaced-marker)\n")
    os.utime(target, (1, 1))
    hook("PostToolUse", root)  # root: nested/ now holds its own (untrusted) brain
    assert "spaced-marker" in target.read_text(encoding="utf-8")
    assert "spaced-marker" in json.loads(hook("SessionStart", root))["hookSpecificOutput"]["additionalContext"]
    assert not hook("Stop", root)
    subprocess.run([str(python), "-I", "-B", str(spaced / "install-codex.py"), "--remove"], env=env,
                   check=True, capture_output=True)
    assert json.loads(config.read_text()) == json.loads(before)
    run(installer, "--remove")
    assert json.loads(config.read_text()) == existing
print("codex_test: PASS (including a checkout and an interpreter in folders with spaces)")
