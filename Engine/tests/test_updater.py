"""Tests for update-all-packages.sh. Nothing real is upgraded."""

import json
import os
import signal
import subprocess
import time
import unittest

from helpers import FAKES, SCRIPT, Sandbox


class UpdaterTest(unittest.TestCase):
    def setUp(self):
        self.box = Sandbox()
        self.addCleanup(self.box.cleanup)

    def packages(self):
        return self.box.history()[-1]["packages"]

    def test_fake_tools_shadow_the_real_ones(self):
        for name in FAKES:
            found = subprocess.run(["/bin/bash", "-c", f"command -v {name}"],
                                   env=self.box.env(), capture_output=True, text=True)
            self.assertEqual(found.stdout.strip(), str(self.box.bin / name))

    def test_app_runs_send_no_notification_of_their_own(self):
        self.assertEqual(self.box.run("--only", "brew", PACKAGE_UPDATER_APP="1").returncode, 0)
        self.assertFalse([c for c in self.box.calls() if c.startswith("terminal-notifier")])
        self.box.run("--only", "brew")
        self.assertTrue([c for c in self.box.calls() if c.startswith("terminal-notifier")])

    def test_a_python_that_refuses_pip_is_not_a_failure(self):
        self.assertEqual(self.box.run("--only", "pip", FAIL="pip-managed").returncode, 0)
        self.assertEqual(self.box.history()[-1]["failed"], [])
        self.assertEqual(self.packages(), [])
        waiting = self.box.pending("pip")
        self.assertTrue(waiting[0].startswith("!Not installed"))
        self.assertEqual(len(waiting), 3)
        self.assertEqual(len([c for c in self.box.calls() if c.startswith("pip3 install")]), 1)

    def test_timeout_works_without_the_system_command(self):
        text = SCRIPT.read_text()
        block = text[text.index("# >>> TIMEOUT"):text.index("# <<< TIMEOUT")]
        fallback = block.replace("if ! command -v timeout >/dev/null 2>&1; then", "if true; then")
        def run(command):
            return subprocess.run(["/bin/bash", "-c", fallback + command], capture_output=True, text=True)
        self.assertEqual(run("timeout 5 echo 'a b'").stdout, "a b\n")
        self.assertEqual(run("timeout 5 false").returncode, 1)
        started = time.monotonic()
        self.assertNotEqual(run("timeout 1 sleep 20").returncode, 0)
        self.assertLess(time.monotonic() - started, 10)

    def test_macos_own_pip_and_gem_are_left_alone(self):
        text = SCRIPT.read_text()
        start = text.index("usable() {")
        function = text[start:text.index("\n}\n", start) + 3]
        for name, path, expected in (("pip3", "/usr/bin", 1), ("gem", "/usr/bin", 1),
                                     ("gem", str(self.box.bin), 0), ("nothing-here", "/usr/bin", 1)):
            result = subprocess.run(["/bin/bash", "-c", f"{function}\nPATH={path}; usable {name}"])
            self.assertEqual(result.returncode, expected, (name, path))

    def test_managers_can_be_listed_without_running_anything(self):
        result = self.box.run("--list-managers")
        self.assertEqual(result.returncode, 0)
        self.assertEqual(result.stdout.decode().split(),
                         ["brew", "mas", "pip", "gem", "npm", "yarn", "pnpm", "pipx", "macos"])
        self.assertFalse((self.box.home / "calls.log").exists())

    def test_package_info_only_reads(self):
        for manager, name, call in (
                ("brew", "alpha", "brew info --json=v2 alpha"),
                ("brew-apps", "selfapp", "brew info --json=v2 --cask selfapp"),
                ("mas", "First App", "mas lookup --json 111"),
                ("pip", "foo", "pip3 show foo"),
                ("gem", "rake", "gem info -e rake"),
                ("yarn", "left", "npm view left description homepage version license --json"),
                ("pipx", "tool", "pipx runpip tool show tool")):
            self.assertEqual(self.box.run("--info", manager, name).returncode, 0, manager)
            self.assertEqual(self.box.calls()[-1], call)
        self.assertFalse(self.box.logs.exists())

    def test_package_info_refuses_unusable_requests(self):
        for manager, name in (("brew", "--force"), ("brew", ""), ("mas", "Unknown App"), ("macos", "x")):
            self.assertNotEqual(self.box.run("--info", manager, name).returncode, 0, (manager, name))
        calls = self.box.home / "calls.log"
        self.assertNotIn("mas lookup", calls.read_text() if calls.exists() else "")

    def test_successful_run_is_recorded(self):
        self.assertEqual(self.box.run().returncode, 0)
        entry = self.box.history()[-1]
        self.assertEqual(entry["failed"], [])
        self.assertEqual(entry["total_updated"], len(entry["packages"]))
        self.assertIn("brew:alpha", entry["packages"])
        self.assertTrue((self.box.logs / "update-runs" / entry["log"]).is_file())

    def test_run_without_updates_is_valid_json(self):
        self.assertEqual(self.box.run("--only", "macos").returncode, 0)
        self.assertEqual(self.box.history()[-1]["total_updated"], 0)
        self.assertEqual(self.box.history()[-1]["managers"], ["macos"])

    def test_only_successful_upgrades_are_recorded(self):
        result = self.box.run(FAIL="brew-upgrade pip-My_Lib gem")
        self.assertEqual(result.returncode, 1)
        self.assertEqual(self.box.history()[-1]["failed"], ["brew", "pip", "gem"])
        self.assertIn("brew:alpha", self.packages())
        self.assertNotIn("brew:beta", self.packages())
        self.assertIn("pip:foo", self.packages())
        self.assertNotIn("pip:My_Lib", self.packages())

    def test_failed_check_is_not_up_to_date(self):
        self.assertEqual(self.box.run("--only", "brew", FAIL="brew-check").returncode, 1)
        self.assertIn("Could not check for updates", self.box.output())

    def test_check_only_changes_nothing(self):
        self.assertEqual(self.box.run("--check").returncode, 0)
        self.assertFalse(self.box.history_file.exists())
        changing = ("upgrade", "install", "update -g", "gem update", "uninstall", "brew pin")
        for call in self.box.calls():
            self.assertFalse(any(word in call for word in changing), call)

    def test_held_packages_are_not_upgraded(self):
        self.box.hold("brew:beta", "mas:Second App", "pip:my-lib", "gem:rack",
                      "npm:right", "pipx:tool")
        self.assertEqual(self.box.run().returncode, 0, self.box.output())
        calls = self.box.calls()
        self.assertIn("brew upgrade alpha", calls)
        self.assertIn("brew pin beta", calls)
        self.assertIn("brew unpin beta", calls)
        self.assertEqual(self.box.read("pinned").strip(), "")
        self.assertIn("gem update rake", calls)
        self.assertIn("npm update -g --no-fund left", calls)
        self.assertIn("pipx upgrade-all --skip tool", calls)
        self.assertFalse([c for c in calls if c.startswith("pip3 install") and "My_Lib" in c])
        self.assertEqual(self.box.read("constraints").strip(), "My_Lib==1.5")
        for held in ("brew:beta", "pip:My_Lib", "npm:right"):
            self.assertNotIn(held, self.packages())
        self.assertIn("Held back: beta", self.box.output())

    def test_existing_pin_is_kept(self):
        (self.box.home / "pinned").write_text("beta\n")
        self.box.hold("brew:beta")
        self.box.run("--only", "brew")
        self.assertNotIn("brew unpin beta", self.box.calls())

    def test_holding_everything_upgrades_nothing(self):
        self.box.hold("brew:alpha", "brew:beta", "npm:left", "npm:right",
                      "gem:rake", "gem:rack")
        self.assertEqual(self.box.run("--only", "brew,npm,gem").returncode, 0)
        for call in self.box.calls():
            self.assertFalse(call.startswith(("brew upgrade", "npm update", "gem update")), call)
        self.assertEqual(self.packages(), [])

    def test_second_run_is_refused(self):
        first = subprocess.Popen([str(self.box.script), "--only", "gem"],
                                 env=self.box.env(SLOW="3"), stdout=subprocess.DEVNULL)
        self.addCleanup(first.wait)
        self.wait_for(self.box.logs / "update.lock")
        self.assertEqual(self.box.run().returncode, 75)

    def test_stale_lock_is_removed(self):
        self.box.logs.mkdir(parents=True)
        (self.box.logs / "update.lock").write_text("999999")
        self.assertEqual(self.box.run("--only", "gem").returncode, 0)
        self.assertFalse((self.box.logs / "update.lock").exists())

    def test_stopping_removes_the_lock(self):
        run = subprocess.Popen([str(self.box.script), "--only", "gem"], start_new_session=True,
                               env=self.box.env(SLOW="5"), stdout=subprocess.DEVNULL)
        self.wait_for(self.box.logs / "update.lock")
        os.killpg(run.pid, signal.SIGTERM)
        run.wait(timeout=20)
        self.assertFalse((self.box.logs / "update.lock").exists())

    def test_history_keeps_100000_runs(self):
        self.box.logs.mkdir(parents=True)
        old = json.dumps({"date": "2000-01-01 00:00", "duration": "1s",
                          "total_updated": 0, "packages": []})
        self.box.history_file.write_text((old + "\n") * 100_000)
        self.box.run("--only", "gem")
        lines = self.box.history_file.read_text().splitlines()
        self.assertEqual(len(lines), 100_000)
        self.assertNotIn("2000-01-01", lines[-1])

    def test_notification_opens_the_dashboard(self):
        self.box.run("--only", "gem")
        call = next(c for c in self.box.calls() if c.startswith("terminal-notifier"))
        self.assertIn("-open https://update.local", call)

    def test_old_and_new_versions_are_recorded(self):
        self.assertEqual(self.box.run().returncode, 0, self.box.output())
        versions = self.box.history()[-1]["versions"]
        self.assertEqual(versions["brew:alpha"], ["1.0", "2.0"])
        self.assertEqual(versions["pip:My_Lib"], ["1.5", "2.0"])
        self.assertEqual(versions["gem:rake"], ["1.0", "2.0"])
        self.assertEqual(versions["npm:left"], ["1", "2"])

    def test_yarn_pnpm_and_pipx_upgrades_are_recorded(self):
        result = self.box.run("--only", "yarn,pnpm,pipx", GLOBALS="1")
        self.assertEqual(result.returncode, 0, self.box.output())
        entry = self.box.history()[-1]
        self.assertEqual(entry["packages"],
                         ["yarn:@scope/yarnpkg", "pnpm:pnpmpkg", "pipx:tool"])
        self.assertEqual(entry["versions"]["pipx:tool"], ["1.0", "2.0"])

    def test_check_lists_waiting_updates(self):
        self.box.hold("brew:beta")
        self.box.run("--check", CASKS="1", MACOS="1")
        self.assertEqual(self.box.pending("brew"), ["alpha\t1.0\t2.0"])
        self.assertEqual(self.box.pending("brew-apps"), ["selfapp\t3.0\t4.0"])
        self.assertEqual(self.box.pending("macos"), ["macOS X\t\t27.4"])
        self.assertEqual(self.box.pending("mas")[0], "First App\t1.0\t2.0")
        self.assertEqual(self.box.pending("pip")[0], "foo\t1.0\t2.0")
        self.assertEqual(self.box.pending("npm")[0], "left\t1\t2")
        self.assertEqual(self.box.pending("gem")[0], "rake\t1.0\t2.0")

    def test_upgraded_packages_stop_waiting(self):
        self.box.run("--check")
        self.box.run(FAIL="pip-My_Lib")
        for manager in ("brew", "npm", "gem"):
            self.assertEqual(self.box.pending(manager), [], manager)
        self.assertEqual(self.box.pending("pip"), ["My_Lib\t1.5\t2.0"])
        self.assertEqual(len(self.box.pending("mas")), 2)

    def test_macos_and_self_updating_apps_are_never_installed(self):
        self.box.run(CASKS="1", MACOS="1")
        calls = self.box.calls()
        self.assertEqual([c for c in calls if c.startswith("softwareupdate")],
                         ["softwareupdate -l"])
        self.assertFalse([c for c in calls if "selfapp" in c])
        self.assertNotIn("brew:selfapp", self.packages())

    def test_failed_macos_check_is_reported(self):
        self.assertEqual(self.box.run("--only", "macos", FAIL="macos").returncode, 1)
        self.assertEqual(self.box.history()[-1]["failed"], ["macos"])

    def test_blind_app_store_check_is_not_up_to_date(self):
        self.assertEqual(self.box.run("--only", "mas", MAS_BLIND="1").returncode, 0)
        self.assertTrue(self.box.pending("mas")[0].startswith("!Could not check"))
        self.assertNotIn("[ok] Up to date", self.box.output())

    def test_ruby_warnings_are_not_treated_as_gems(self):
        self.box.hold("gem:rack")
        self.assertEqual(self.box.run("--only", "gem").returncode, 0)
        self.assertIn("gem update rake", self.box.calls())

    def wait_for(self, path):
        for _ in range(100):
            if path.exists():
                return
            time.sleep(0.05)
        self.fail(f"{path} never appeared")


if __name__ == "__main__":
    unittest.main()
