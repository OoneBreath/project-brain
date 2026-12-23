"""Exercise the real validator with native paths and slash-separated index links."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


CHECK = Path(__file__).resolve().parents[1] / "skills" / "project-brain" / "brain-check"


class CheckPaths(unittest.TestCase):
    def test_links_and_diagnostics(self):
        with tempfile.TemporaryDirectory(prefix="Brain workspace ") as tmp:
            brain = Path(tmp) / ".project-brain"
            project = brain / "projects" / "demo"
            project.mkdir(parents=True)
            index = brain / "index.md"
            index.write_text(
                "## demo\n"
                "- linked → example [✓ verified 2026-12-23 · v1] → projects/demo/linked.md\n",
                encoding="utf-8",
            )
            for name in ("linked", "orphan"):
                (project / (name + ".md")).write_text(
                    f"---\nproject: demo\ntopic: {name}\ntags: [demo]\n"
                    "status: verified\nlast_done: 2026-12-23\nversion: 1\n---\n# Example\n",
                    encoding="utf-8",
                )

            def check(expected):
                result = subprocess.run(
                    [sys.executable, "-X", "utf8", str(CHECK), tmp],
                    capture_output=True, encoding="utf-8",
                )
                output = result.stdout + result.stderr
                self.assertEqual(result.returncode, expected, output)
                return output

            output = check(0)
            self.assertIn("projects/demo/orphan.md: not linked", output)
            self.assertEqual(output.count("(orphan)"), 1, output)
            with index.open("a", encoding="utf-8") as f:
                f.write("- gone → missing → projects/demo/gone.md\n")
            (project / "linked.md").write_text("# No metadata\n", encoding="utf-8")
            output = check(1)
            self.assertIn("pointer to missing file → projects/demo/gone.md", output)
            self.assertEqual(output.count("missing/broken frontmatter"), 1, output)
            self.assertIn("projects/demo/linked.md: missing/broken frontmatter", output)


if __name__ == "__main__":
    unittest.main()
