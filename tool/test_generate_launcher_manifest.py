from __future__ import annotations

import hashlib
import sys
import tempfile
import unittest
from pathlib import Path

TOOL_DIR = Path(__file__).resolve().parent
if str(TOOL_DIR) not in sys.path:
    sys.path.insert(0, str(TOOL_DIR))

from generate_launcher_manifest import build_manifest


class GenerateLauncherManifestTests(unittest.TestCase):
    def test_generates_utf8_default_notes_and_hash(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            installer = Path(tmp) / "Arknights-Launcher-Traducao-PTBR-Setup.exe"
            payload = b"installer-binary-content"
            installer.write_bytes(payload)

            manifest = build_manifest(
                version="1.0.0",
                installer=installer,
                repository="MauricioIkeda/arknights-launcher-traducao-ptbr",
                published_at="2026-12-29T01:00:00Z",
                release_notes="",
            )
            self.assertEqual(manifest["version"], "1.0.0")
            self.assertEqual(manifest["releaseNotes"], "Atualização do launcher 1.0.0.")
            self.assertEqual(manifest["installer"]["size"], len(payload))
            self.assertEqual(
                manifest["installer"]["sha256"],
                hashlib.sha256(payload).hexdigest(),
            )
            self.assertTrue(manifest["mandatory"])


if __name__ == "__main__":
    unittest.main()
