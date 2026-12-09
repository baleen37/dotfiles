"""Exercise the public runner using real make and isolated external commands."""

import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

REPO = Path(sys.argv[1]).resolve()


class MakeCommands(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.repo = self.root / "repo with spaces"
        self.bin = self.root / "bin"
        self.bin.mkdir()
        for name in ("Makefile", "scripts/secrets-archive.sh"):
            target = self.repo / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(REPO / name, target)
        self.env = dict(os.environ, PATH=f"{self.bin}:{os.environ['PATH']}",
                        FIXTURE=str(self.root), FAKE_OS="Linux")
        self.env.pop("HM_USER", None)
        for name in ("HOME", "XDG_CACHE_HOME", "XDG_CONFIG_HOME", "XDG_STATE_HOME", "XDG_DATA_HOME", "GNUPGHOME"):
            directory = self.root / name.lower()
            directory.mkdir()
            self.env[name] = str(directory)
        self.stub(self.bin / "uname", '''
if [ "${1:-}" = -m ]; then
  if [ "$FAKE_OS" = Darwin ]; then echo arm64; else echo x86_64; fi
else echo "$FAKE_OS"; fi
''')
        self.stub(self.bin / "hostname", 'echo test-host')
        self.stub(self.bin / "id", 'echo testuser')
        self.stub(self.bin / "sudo", 'printf \'%s\\n\' "$*" >> "$FIXTURE/sudo.log"')
        self.stub(self.bin / "nix", '''
printf '%s\\n' "$*" >> "$FIXTURE/nix.log"
[ "${NIX_FAILURE:-0}" = 0 ] || exit "$NIX_FAILURE"
case "$*" in
  *--print-out-paths*) echo "$FIXTURE/hm-generation" ;;
  *"build "*"--json"*) echo '[{"outputs":{"out":"/nix/store/synthetic-closure"}}]' ;;
esac
''')
        self.stub(self.bin / "cachix", '''
cat > "$FIXTURE/uploaded"
exit "${CACHIX_FAILURE:-0}"
''')
        (self.root / "hm-generation").mkdir()
        self.stub(self.root / "hm-generation/activate", 'touch "$FIXTURE/activated"')

    def stub(self, path, body):
        path.write_text(f"#!{shutil.which('bash')}\nset -euo pipefail\n{body}\n")
        path.chmod(0o755)

    def cli(self, *args, success=True):
        # The sandbox has no /bin/bash; override the Makefile's shell path.
        result = subprocess.run(["make", "--no-print-directory", f"SHELL={shutil.which('bash')}", *args],
                                cwd=self.repo, env=self.env, capture_output=True, text=True)
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        return result

    def log(self, name):
        path = self.root / name
        return path.read_text() if path.exists() else ""

    def test_assertions_run_for_the_local_platform_without_vm_support(self):
        for platform in ("Darwin", "Linux"):
            self.env["FAKE_OS"] = platform
            self.cli("test")
        log = self.log("nix.log")
        self.assertIn("checks.aarch64-darwin.all-assertions", log)
        self.assertIn("checks.x86_64-linux.all-assertions", log)
        self.assertNotIn("--no-build", log)
        self.assertNotIn("container-", log)
        self.assertIn("--accept-flake-config", log)

    def test_failures_propagate_on_both_platforms(self):
        self.env["NIX_FAILURE"] = "42"
        for platform in ("Darwin", "Linux"):
            self.env["FAKE_OS"] = platform
            for target in ("check", "test", "test-build", "test-all", "fmt-diff", "format", "build", "cache"):
                with self.subTest(platform=platform, target=target):
                    self.cli(target, success=False)
        self.cli("switch", success=False)
        self.assertFalse((self.root / "activated").exists())

    def test_evaluation_is_explicit_and_covers_all_systems(self):
        self.cli("check")
        self.assertIn("--no-build --all-systems", self.log("nix.log"))
        self.cli("test-all")
        self.assertIn("all-assertions", self.log("nix.log"))

    def test_build_selects_this_host_without_activation(self):
        self.env["FAKE_OS"] = "Darwin"
        self.cli("build")
        self.assertIn("build .#darwinConfigurations.test-host.system --no-link", self.log("nix.log"))
        self.env["FAKE_OS"] = "Linux"
        self.cli("build")
        self.assertIn("build .#homeConfigurations.testuser-linux.activationPackage", self.log("nix.log"))
        self.cli("build", "HM_USER=other")
        self.assertIn("homeConfigurations.other.activationPackage", self.log("nix.log"))
        self.assertEqual(self.log("sudo.log"), "")
        self.assertFalse((self.root / "activated").exists())

    def test_darwin_switch_matches_the_passwordless_sudo_rule(self):
        self.env["FAKE_OS"] = "Darwin"
        self.cli("switch")
        self.assertEqual(self.log("sudo.log"),
                         "-H /run/current-system/sw/bin/darwin-rebuild switch --flake .#test-host\n")
        self.cli("switch", "extra-argument", success=False)

    def test_linux_switch_activates_home_manager(self):
        self.cli("switch")
        self.assertTrue((self.root / "activated").exists())
        self.assertEqual(self.log("sudo.log"), "")

    def test_cache_uploads_this_hosts_closure_and_propagates_upload_failure(self):
        for platform, attribute in (("Linux", "homeConfigurations.testuser-linux.activationPackage"),
                                    ("Darwin", "darwinConfigurations.test-host.system")):
            self.env["FAKE_OS"] = platform
            self.cli("cache")
            self.assertIn(attribute, self.log("nix.log"))
            self.assertEqual(self.log("uploaded"), "/nix/store/synthetic-closure\n")
        self.env["CACHIX_FAILURE"] = "24"
        self.cli("cache", success=False)
        self.assertFalse((self.root / "activated").exists())

    def test_default_and_backup_dry_run_do_not_execute_host_actions(self):
        self.assertIn("switch", self.cli().stdout)
        self.cli("--dry-run", "secrets-backup")
        self.assertFalse((self.repo / "backup.tar.gz").exists())
        self.assertFalse((self.root / "nix.log").exists())
        self.assertFalse((self.root / "sudo.log").exists())


if __name__ == "__main__":
    unittest.main(argv=[sys.argv[0]])
