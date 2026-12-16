"""brain-leaks and brain-agents in an isolated home. Fake secrets are built at run time, so no
string in this file looks like a real credential to a secret scanner."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

repo = Path(__file__).resolve().parents[1]
skill = repo / "skills/project-brain"
failed = []


def check(cond, what):
    print(("ok   " if cond else "FAIL ") + what)
    if not cond:
        failed.append(what)


AWS = "AK" + "IA" + "ABCDEFGHIJKLMNOP"
GH = "gh" + "p_" + "a1" * 18
OPENAI = "sk-" + "proj-" + "Zq9" * 14
PASSWORD = "hunter" + "2xyz99"
TRANSCRIPT_SECRET = "xo" + "xb-" + "1234567890-abcdefghij"
AIDER_SECRET = "gl" + "pat-" + "abcdefghij0123456789xy"
BRAIN_SECRET = "hf" + "_" + "abcdefghijklmnopqrstuvwxyz0123"
SECRETS = [AWS, GH, OPENAI, PASSWORD, TRANSCRIPT_SECRET, AIDER_SECRET, BRAIN_SECRET]

with tempfile.TemporaryDirectory(prefix="agents memory ") as temp:
    home = Path(temp).resolve() / "home"
    home.mkdir()
    env = dict(os.environ, HOME=str(home), USERPROFILE=str(home))
    env.pop("CODEX_HOME", None)
    env.pop("KIRO_HOME", None)

    def run(script, *args):
        return subprocess.run([sys.executable, "-I", "-B", str(skill / script), *args],
                              env=env, capture_output=True, text=True)

    # --- brain-leaks: nothing installed --------------------------------------------------------
    r = run("brain-leaks")
    check(r.returncode == 0 and "No agent memory" in r.stdout, "leaks: empty home -> exit 0, says so")
    check("none found" in run("brain-leaks", "--summary").stdout, "leaks: --summary on empty home")

    # --- brain-leaks: memory of several agents ---------------------------------------------------
    mem = home / ".claude/projects/-work/memory"
    mem.mkdir(parents=True)
    (mem / "MEMORY.md").write_text("\n".join([
        "aws key " + AWS,
        "push with " + GH,
        "db password: " + PASSWORD,
        "password: <your-password>",
        "token: SENTINEL_TOKEN",
        "max_tokens = 4096",
        "prod server http://51.38.10.20:8080/health.",
        "lan 192.168.1.10, tailscale 100.101.102.103, dns 8.8.8.8",
        "release 1.2.3.4.5 and v10.20.30.40",
    ]) + "\n")
    (mem / "blob.bin").write_bytes(b"\0\1" + AWS.encode())
    (home / "elsewhere").mkdir()
    (home / "elsewhere/x.md").write_text(GH + "\n")
    os.symlink(str(home / "elsewhere"), str(mem / "linked"))
    (home / ".codex/memories_v2").mkdir(parents=True)
    (home / ".codex/memories_v2/notes.md").write_text("openai " + OPENAI + "\n")
    (home / ".codeium/windsurf/memories").mkdir(parents=True)
    (home / ".codeium/windsurf/memories/global_rules.md").write_text("tabs, not spaces\n")
    (home / ".claude/projects/-work/session.jsonl").write_text('{"text": "' + TRANSCRIPT_SECRET + '"}\n')
    before = {p: p.read_bytes() for p in home.rglob("*") if p.is_file() and not p.is_symlink()}

    r = run("brain-leaks")
    check(r.returncode == 1, "leaks: secrets -> exit 1")
    check("Claude Code" in r.stdout and "Codex" in r.stdout and "Windsurf" in r.stdout,
          "leaks: lists every installed agent")
    check("brain-leaks --details" in r.stdout and "AWS access key" not in r.stdout,
          "leaks: default output is short, points at --details")
    d = run("brain-leaks", "--details").stdout
    check("AWS access key" in d and "AKIA…(20 chars)" in d, "leaks: AWS key found, masked")
    check("GitHub token" in d and "OpenAI API key" in d, "leaks: GitHub token and Codex memory key found")
    check("secret assignment" in d and "hu…(12 chars)" in d, "leaks: short password masked harder")
    check("51.38.x.x" in d, "leaks: public IP in a URL at sentence end, masked")
    check("192.168" not in d and "100.101" not in d and "8.8." not in d and "1.2.x.x" not in d
          and "10.20.x.x" not in d, "leaks: private, CGNAT, DNS and version numbers ignored")
    check("Rotate" in d, "leaks: --details says what to do")
    check(not any(s in r.stdout + d for s in SECRETS), "leaks: no secret value ever printed")
    check(TRANSCRIPT_SECRET[:4] not in d, "leaks: transcripts not read by default")
    check("binary" in d, "leaks: binary file skipped and named")
    check("elsewhere" not in d, "leaks: symlinked folder not followed")

    j = json.loads(run("brain-leaks", "--json").stdout)
    c = j["agents"]["Claude Code"]
    check(c["high"] == 2 and c["medium"] == 1 and c["info"] == 1,
          "leaks: json counts (2 high, 1 medium, 1 info) = no placeholder, env name or max_tokens hit")
    check(j["agents"]["Codex"]["high"] == 1, "leaks: Codex memories_v2 scanned")
    check(j["agents"]["Windsurf"]["files"] == 1, "leaks: Windsurf memories scanned")

    t = run("brain-leaks", "--transcripts", "--details").stdout
    check("Slack token" in t, "leaks: --transcripts reads session logs")

    ws = home / "work"
    (ws / "repo").mkdir(parents=True)
    (ws / "repo/.aider.chat.history.md").write_text("> " + AIDER_SECRET + "\n")
    (ws / ".project-brain").mkdir()
    (ws / ".project-brain/index.md").write_text("token " + BRAIN_SECRET + "\n")
    w = run("brain-leaks", "--workspace", str(ws), "--path", str(ws / ".project-brain"), "--details").stdout
    check("Aider" in w and "GitLab token" in w, "leaks: --workspace finds Aider chat history")
    check("Other (--path)" in w and "Hugging Face token" in w, "leaks: --path scans a brain")
    check(not any(s in t + w for s in SECRETS), "leaks: no secret value printed with the extra sources")
    check("not found" in run("brain-leaks", "--path", str(home / "nope"), "--details").stdout,
          "leaks: a missing --path is reported")

    after = {p: p.read_bytes() for p in before}
    check(before == after, "leaks: read-only, no file changed")

    # --- brain-agents ---------------------------------------------------------------------------
    for d_ in (".codeium", ".codex"):
        subprocess.run(["rm", "-rf", str(home / d_)], check=True)
    r = run("brain-agents")
    check(r.returncode == 0 and "nothing written" not in r.stdout and "0 file(s)" in r.stdout,
          "agents: nothing installed -> nothing to do")

    (home / ".codex").mkdir()
    (home / ".gemini").mkdir()
    gemini = home / ".gemini/GEMINI.md"
    original = "## Gemini Added Memories\n- likes tabs\n"
    gemini.write_text(original)
    (home / ".continue").mkdir()
    r = run("brain-agents")
    check("nothing written" in r.stdout and not (home / ".codex/AGENTS.md").exists()
          and gemini.read_text() == original, "agents: default is a dry run")

    run("brain-agents", "--yes")
    codex_md = (home / ".codex/AGENTS.md").read_text()
    check(codex_md.startswith("<!-- project-brain-redirect v1 -->") and ".project-brain/" in codex_md,
          "agents: Codex global AGENTS.md created with the redirect")
    g = gemini.read_text()
    check(g.startswith("<!-- project-brain-redirect v1 -->") and g.endswith(original),
          "agents: GEMINI.md gets the block on top, user text kept")
    backups = list((home / ".gemini").glob("GEMINI.md.bak-*"))
    check(len(backups) == 1 and backups[0].read_text() == original, "agents: backup of the user's file")
    cont = home / ".continue/rules/project-brain.md"
    check(cont.read_text().startswith("---\nname: Project Brain\n---\n"), "agents: Continue gets its own rule file")
    check(not (home / ".kiro").exists() and not (home / "Documents").exists(),
          "agents: agents that are not installed are not created")

    r = run("brain-agents", "--yes")
    check(r.stdout.count("already points at the brain") == 3 and gemini.read_text() == g,
          "agents: second run changes nothing")

    run("brain-agents", "--remove", "--yes")
    check(gemini.read_text() == original, "agents: --remove gives back the user's file exactly")
    check(not (home / ".codex/AGENTS.md").exists() and not cont.exists(),
          "agents: --remove deletes files that held only the block")
    check(not list((home / ".continue/rules").glob("*.bak-*")),
          "agents: no backup left in a rules folder (it would load as a rule)")

    (home / ".codex/AGENTS.override.md").write_text("team rules\n")
    run("brain-agents", "--yes", "--agent", "codex")
    check("project-brain-redirect" in (home / ".codex/AGENTS.override.md").read_text()
          and not (home / ".codex/AGENTS.md").exists(), "agents: Codex override file is the one used")
    check(gemini.read_text() == original, "agents: --agent limits the change")

    real = home / "rules-elsewhere.md"
    real.write_text("mine\n")
    gemini.unlink()
    os.symlink(str(real), str(gemini))
    r = run("brain-agents", "--yes", "--agent", "gemini")
    check("symlink" in r.stdout and real.read_text() == "mine\n", "agents: symlinked file not written")

# --- 2.10.1: what the first real run missed --------------------------------------------------
HEX_A = hashlib.sha256(b"brain-leaks test a").hexdigest()   # random-looking, built at run time
HEX_B = hashlib.sha256(b"brain-leaks test b").hexdigest()
BARE = "Kp7" + "xQ2mZ9" * 11
with tempfile.TemporaryDirectory(prefix="agents memory 2 ") as temp:
    home = Path(temp).resolve()
    env = dict(os.environ, HOME=str(home), USERPROFILE=str(home))
    env.pop("CODEX_HOME", None)

    def leaks(*args):
        return subprocess.run([sys.executable, "-I", "-B", str(skill / "brain-leaks"), *args],
                              env=env, capture_output=True, text=True)

    mem = home / ".claude/projects/-w/memory"
    mem.mkdir(parents=True)
    (mem / "notes.md").write_text("\n".join([
        "- API Key: `" + HEX_A + "` (header: X-API-Key)",
        "- Klucz API: `src/lib/blog.ts` -> `" + HEX_B + "`",
        "- key fix landed in commit " + "0123456789abcdef" * 2 + "01234567",
        '{"usage": {"input_tokens": 1234}, "id": "' + "Zm9vYmFy" * 6 + '"}',
    ]) + "\n")
    tracker = home / ".codeium/windsurf/code_tracker/active/no_repo"
    tracker.mkdir(parents=True)
    (tracker / ("b00ed04761f732f71ed9576660827542" + "_kep_verify_key.txt")).write_text(BARE + "\n")
    (tracker / ("df315aae7778df7aa4cb6b67d87cdfec" + "_README.md")).write_text("# readme\n")
    hist = home / ".cursor-server/data/User/History/1a2b3c"
    hist.mkdir(parents=True)
    (hist / "entries.json").write_text(json.dumps({
        "version": 1, "resource": "vscode-remote://ssh-remote%2Bhost/home/u/app/.env",
        "entries": [{"id": "Ab1.txt"}, {"id": "Cd2.txt"}]}))
    (hist / "Ab1.txt").write_text("DB_PASSWORD=" + PASSWORD + "\n")

    d = leaks("--details").stdout
    check(HEX_A[:4] + "…(64 chars)" in d, "2.10.1: 'API Key: `…`' with a space is found")
    check(HEX_B[:4] + "…(64 chars)" in d, "2.10.1: 'Klucz API: path -> `…`' found by the key-word rule")
    check("0123" not in d and "Zm9v" not in d, "2.10.1: git commit id and input_tokens ids not flagged")
    check("kep_verify_key.txt (1 copy)" in d and "README" not in d,
          "2.10.1: Windsurf code-tracker copy named like a key, README ignored")
    check(".env (2 copies)" in d and "Cursor (editor history)" in d,
          "2.10.1: editor history copy of .env found by its original name")
    check("hu…(12 chars)" not in d, "2.10.1: copies are not read without --history")
    h = leaks("--history", "--details").stdout
    check("hu…(12 chars)" in h, "2.10.1: --history reads the copies")
    check(not any(s in d + h for s in (HEX_A, HEX_B, BARE, PASSWORD)), "2.10.1: no value printed")

# --- 2.10.2: a copy named like a secret is checked by its header ---------------------------
BEGIN = "-----" + "BEGIN "
KEY_BODY = "b3BlbnNzaC1rZXktdjEAAAAA" + "QUJDREVGR0hJSktMTU5PUA" * 3
with tempfile.TemporaryDirectory(prefix="agents memory 3 ") as temp:
    home = Path(temp).resolve()
    env = dict(os.environ, HOME=str(home), USERPROFILE=str(home), APPDATA=str(home / "AppData/Roaming"))
    env.pop("CODEX_HOME", None)

    def leaks(*args):
        return subprocess.run([sys.executable, "-I", "-B", str(skill / "brain-leaks"), *args],
                              env=env, capture_output=True, text=True)

    def history(folder, resource, body):
        d = home / "AppData/Roaming/Windsurf/User/History" / folder
        d.mkdir(parents=True)
        (d / "entries.json").write_text(json.dumps({"version": 1, "resource": resource,
                                                    "entries": [{"id": "Q1w2.txt"}]}))
        (d / "Q1w2.txt").write_text(body)

    history("35644990", "file:///c%3A/Users/u/.ssh/serverWHM_new/id_rsa",
            BEGIN + "OPENSSH PRIVATE KEY-----\n" + KEY_BODY + "\n-----END OPENSSH PRIVATE KEY-----\n")
    history("aa11", "file:///c%3A/Users/u/certs/server.pem", BEGIN + "CERTIFICATE-----\nMIIB\n")
    history("bb22", "file:///c%3A/Users/u/app/secrets.yaml", "db: {user: app}\n")

    r = leaks("--details")
    d = r.stdout
    check(r.returncode == 1 and "HIGH" in d and "copy of a private key (confirmed by its header)" in d
          and "id_rsa (1 copy)" in d, "2.10.2: id_rsa copy confirmed as a private key, HIGH (Windows APPDATA path)")
    check("copy of a certificate or public key (not a secret)" in d and "server.pem" in d,
          "2.10.2: a certificate named *.pem is listed as not a secret")
    check("secrets.yaml (1 copy)" in d and "content not checked" in d,
          "2.10.2: unrecognised content stays 'named like a secret'")
    j = json.loads(leaks("--json").stdout)["agents"]["Windsurf (editor history)"]
    check(j["high"] == 1 and j["medium"] == 1 and j["info"] == 0,
          "2.10.2: counts: 1 high, 1 medium, the certificate not counted")
    h = json.loads(leaks("--history", "--json").stdout)["agents"]["Windsurf (editor history)"]
    check(h["high"] == 1, "2.10.2: --history does not count the confirmed key twice")
    check(KEY_BODY[:12] not in d + leaks("--history", "--details").stdout, "2.10.2: no key content printed")

if failed:
    print("%d failed" % len(failed))
    sys.exit(1)
