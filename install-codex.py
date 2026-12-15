"""Register Codex hooks from a trusted, persistent checkout. No trust changes."""
import argparse
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import tempfile
import time


def install():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--remove", action="store_true")
    args = parser.parse_args()
    home = Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex").expanduser()
    if not home.is_absolute():
        raise SystemExit("CODEX_HOME must be absolute")
    path = home / "hooks.json"
    if path.is_symlink():
        raise SystemExit("Review symlinked hooks.json manually")
    script = Path(__file__).resolve().parent / "skills/project-brain/brain-codex"
    argv = [sys.executable, "-I", "-B", str(script)]
    command = subprocess.list2cmdline(argv) if os.name == "nt" else shlex.join(argv)
    original = path.read_bytes() if path.exists() else None
    data = json.loads(original) if original is not None else {}
    hooks = data.setdefault("hooks", {})
    for event in ("SessionStart", "PostToolUse", "Stop"):
        group = {"hooks": [{"type": "command", "command": command}]}
        groups = hooks.get(event, [])
        if not isinstance(groups, list):
            raise SystemExit("Expected a list for " + event)
        if args.remove:
            if group in groups:
                groups.remove(group)
                if not groups:
                    del hooks[event]
        elif group not in groups:
            hooks.setdefault(event, []).append(group)
    if original is None and args.remove or original is not None and data == json.loads(original):
        print("No changes")
        return
    home.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=home, delete=False, encoding="utf-8") as out:
        json.dump(data, out, indent=2)
        out.write("\n")
    try:
        if original is not None:
            backup = home / ("hooks.json.bak." + str(time.time_ns()))
            shutil.copy2(path, backup)
            print("Backup:", backup)
        if (path.read_bytes() if path.exists() else None) != original:
            raise SystemExit("Configuration changed; retry")
        os.replace(out.name, path)
    finally:
        Path(out.name).unlink(missing_ok=True)
    print("Updated", path)
    if not args.remove:
        print("Review all three definitions in Codex /hooks. No workspace trust was granted.")


if __name__ == "__main__":
    install()
