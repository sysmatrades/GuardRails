"""Tests for the privileged MT5 provisioner helpers."""

import os
import tempfile
import time
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from tools import linux_mt5_provision as prov


def _write_terminal(folder: Path, size: int = 1_000_001, mtime: float | None = None):
    folder.mkdir(parents=True, exist_ok=True)
    exe = folder / "terminal64.exe"
    exe.write_bytes(b"MZ" + b"\0" * (size - 2))
    if mtime is not None:
        os.utime(exe, (mtime, mtime))


class InstalledTerminalTests(unittest.TestCase):
    def test_fresh_directory_is_picked_even_when_old_directories_exist(self):
        with tempfile.TemporaryDirectory() as tmp:
            programs = Path(tmp)
            _write_terminal(programs / "Old Terminal", mtime=100)
            started = time.time()
            _write_terminal(programs / "FTMO Global Markets MT5 Terminal")
            other = programs / "Partial Terminal"
            other.mkdir()
            (other / "terminal64.exe").write_bytes(b"stub")
            picked = prov._installed_terminal(
                programs, {"Old Terminal", "Partial Terminal"}, started
            )
            self.assertEqual(picked, programs / "FTMO Global Markets MT5 Terminal")

    def test_reused_directory_is_accepted_when_terminal_was_rewritten(self):
        with tempfile.TemporaryDirectory() as tmp:
            programs = Path(tmp)
            folder = programs / "FTMO Global Markets MT5 Terminal"
            _write_terminal(folder, mtime=100)
            started = time.time()
            _write_terminal(folder)
            picked = prov._installed_terminal(programs, {folder.name}, started)
            self.assertEqual(picked, folder)

    def test_stale_reused_directory_is_not_accepted_after_failed_install(self):
        with tempfile.TemporaryDirectory() as tmp:
            programs = Path(tmp)
            folder = programs / "FTMO Global Markets MT5 Terminal"
            _write_terminal(folder, mtime=100)
            started = time.time()
            picked = prov._installed_terminal(programs, {folder.name}, started)
            self.assertIsNone(picked)


class BrokerPackInstallTests(unittest.TestCase):
    def test_nonzero_installer_exit_is_accepted_when_terminal_was_installed(self):
        slug = f"ftmo-test-{os.getpid()}-{int(time.time() * 1000)}"
        server = slug
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            programs = base / "prefix" / "drive_c" / "Program Files"
            old_folder = programs / "Old Terminal"
            _write_terminal(old_folder, mtime=100)
            logs = []

            def fake_run(cmd, timeout=60, env=None):
                if cmd[0] == "curl":
                    out = Path(cmd[cmd.index("-o") + 1])
                    out.write_bytes(b"installer")
                    return SimpleNamespace(returncode=0, stdout="", stderr="")
                folder = programs / "FTMO Global Markets MT5 Terminal"
                _write_terminal(folder)
                (folder / "Config").mkdir()
                (folder / "Config" / "servers.dat").write_bytes(b"servers")
                (folder / "Config" / "settings.ini").write_bytes(b"settings")
                (folder / "Config" / "terminal.lic").write_bytes(b"licence")
                return SimpleNamespace(returncode=1, stdout="", stderr="")

            with mock.patch.object(prov, "BROKERS", base / "brokers"), \
                    mock.patch.object(prov, "WINEPREFIX", base / "prefix"), \
                    mock.patch.object(prov, "run", side_effect=fake_run), \
                    mock.patch.object(prov, "chown_tree", lambda path: None), \
                    mock.patch.object(prov, "log", logs.append):
                pack = prov.install_broker_pack(
                    "https://download.mql5.com/cdn/web/ftmo/mt5/setup.exe",
                    server,
                    SimpleNamespace(validate_broker_url=lambda value: value),
                )
            self.assertEqual(pack, base / "brokers" / slug)
            self.assertEqual(
                (pack / "servers.txt").read_text(encoding="utf-8"), server + "\n"
            )
            self.assertTrue((pack / "terminal64.exe").is_file())
            self.assertTrue((pack / "Config" / "servers.dat").is_file())
            self.assertTrue(any("returned rc=1" in line for line in logs))


if __name__ == "__main__":
    unittest.main()
