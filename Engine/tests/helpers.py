"""A throwaway home directory with fake package managers."""

import json
import re
import subprocess
import tempfile
from pathlib import Path

TESTS = Path(__file__).resolve().parent
SCRIPT = TESTS.parent / "update-all-packages.sh"
FAKES = ("brew", "mas", "pip3", "gem", "npm", "yarn", "pnpm", "pipx",
         "softwareupdate", "terminal-notifier")


class Sandbox:
    def __init__(self):
        self._temp = tempfile.TemporaryDirectory()
        root = Path(self._temp.name)
        self.home = root / "home"
        self.bin = root / "bin"
        self.home.mkdir()
        self.bin.mkdir()
        for name in FAKES:
            (self.bin / name).symlink_to(TESTS / "fake_manager.sh")

        # Remove the PATH setup, which would put the real tools first
        text, count = re.subn(r"(?ms)^# >>> PATH\n.*?^# <<< PATH\n", "", SCRIPT.read_text())
        assert count == 1, "PATH markers not found in the script"
        self.script = root / "update-all-packages.sh"
        self.script.write_text(text)
        self.script.chmod(0o755)

        self.logs = self.home / ".local/logs"
        self.history_file = self.logs / "package-updates-history.json"
        self.pending_dir = self.logs / "pending"
        self.held_file = self.home / ".config/update-packages/held.txt"

    def env(self, **extra):
        return {"HOME": str(self.home), "PATH": f"{self.bin}:/usr/bin:/bin", **extra}

    def run(self, *args, **env):
        return subprocess.run([str(self.script), *args], env=self.env(**env),
                              capture_output=True, timeout=60)

    def hold(self, *items):
        self.held_file.parent.mkdir(parents=True, exist_ok=True)
        self.held_file.write_text("".join(f"{item}\n" for item in items))

    def pending(self, manager):
        return (self.pending_dir / manager).read_text().splitlines()

    def history(self):
        return [json.loads(line) for line in self.history_file.read_text().splitlines()]

    def calls(self):
        return (self.home / "calls.log").read_text().splitlines()

    def output(self):
        return (self.logs / "package-updates.log").read_text()

    def read(self, name):
        path = self.home / name
        return path.read_text() if path.exists() else ""

    def cleanup(self):
        self._temp.cleanup()
