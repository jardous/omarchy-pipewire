"""Exercise startup overrides against a private, hardware-free PipeWire daemon."""

from contextlib import contextmanager
import os
from pathlib import Path
import subprocess
import tempfile
import time
import unittest
from unittest.mock import patch

import settings


@contextmanager
def daemon(directory):
    """Keep the test server, clients and configuration away from desktop audio."""
    # This private runtime has no desktop session bus or portal.
    config = directory / "pipewire/pipewire.conf.d"
    config.mkdir(parents=True, exist_ok=True)
    (config / "00-isolation.conf").write_text(
        "context.properties = { module.portal = false module.jackdbus-detect = false }\n"
    )
    env = {"HOME": str(directory), "XDG_CONFIG_HOME": str(directory),
           "PIPEWIRE_RUNTIME_DIR": str(directory), "XDG_RUNTIME_DIR": str(directory),
           "PATH": "/usr/bin"}
    with patch.dict(os.environ, env, clear=True):
        with subprocess.Popen(["pipewire"], stdout=subprocess.DEVNULL) as server:
            try:
                deadline = time.monotonic() + 3
                while not (directory / "pipewire-0").is_socket():
                    if server.poll() is not None or time.monotonic() >= deadline:
                        raise RuntimeError("Private PipeWire server failed to start")
                    time.sleep(0.02)
                yield
            finally:
                server.terminate()
                server.wait(timeout=3)


class ClockTests(unittest.TestCase):
    """Verify save, session changes, server restarts, and safe removal."""

    def setUp(self):
        """Allocate a private user configuration root for every case."""
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.path = self.root / "pipewire/pipewire.conf.d/90-jiri-pipewire.conf"

    def check_pair(self, quantum, rate):
        """Allow the daemon's two startup commands to finish before asserting."""
        deadline = time.monotonic() + 3
        while True:
            status = subprocess.check_output(["pw-metadata", "-n", "settings"], text=True, timeout=2)
            if (f"key:'clock.force-rate' value:'{rate}'" in status
                    and f"key:'clock.force-quantum' value:'{quantum}'" in status):
                return
            if time.monotonic() >= deadline:
                self.fail(status)
            time.sleep(0.03)

    def test_restart(self):
        """Temporary changes expire, mixed Auto persists, and global Auto clears both."""
        with daemon(self.root):
            settings.apply(self.path, "save", "128", "44100")
            self.check_pair(128, 44100)
            subprocess.run(["pw-metadata", "-n", "settings", "0", "clock.force-quantum", "64"],
                           check=True, stdout=subprocess.DEVNULL)
            self.check_pair(64, 44100)
            self.assertEqual(settings.saved(self.path), (128, 44100))
        with daemon(self.root):
            self.check_pair(128, 44100)
            settings.apply(self.path, "save", "0", "48000")
        with daemon(self.root):
            self.check_pair(0, 48000)
            settings.apply(self.path, "auto")
            self.check_pair(0, 0)
            self.assertFalse(self.path.exists())
        with daemon(self.root):
            self.check_pair(0, 0)

    def test_conflicts(self):
        """Reject foreign configuration, symlinks, and unsupported choices before writes."""
        with self.assertRaises(ValueError):
            settings.startup(129, 48000)
        with self.assertRaises(ValueError):
            settings.startup(128, 12345)
        self.path.parent.mkdir(parents=True)
        self.path.write_text(settings.startup(64, 48000) + "# custom\n")
        with self.assertRaises(ValueError):
            settings.apply(self.path, "auto")
        linked = self.root / "link"
        linked.symlink_to(self.path)
        with self.assertRaises(ValueError):
            settings.saved(linked)
