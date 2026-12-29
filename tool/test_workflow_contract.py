from __future__ import annotations

import re
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]


class WorkflowContractTests(unittest.TestCase):
    def test_update_manifest_workflow_present_and_hardened(self) -> None:
        wf = (REPO_ROOT / ".github/workflows/update-translation-manifest.yml").read_text(
            encoding="utf-8"
        )
        self.assertIn("translation-released", wf)
        self.assertIn("repository_dispatch:", wf)
        self.assertIn("ak-auto-[0-9]{8}-[0-9]{6}-[0-9a-f]{12}", wf)
        self.assertIn("assets/manifest/translation_manifest.json", wf)

    def test_release_workflow_pins_flutter_and_utf8(self) -> None:
        wf_path = REPO_ROOT / ".github/workflows/release-launcher.yml"
        if not wf_path.is_file():
            self.skipTest("release-launcher.yml not yet updated")
        wf = wf_path.read_text(encoding="utf-8")
        self.assertIn('flutter-version: "3.44.8"', wf)
        self.assertIn("UTF8Encoding", wf)
        self.assertIn("integration_test", wf)
        self.assertNotIn("AtualizaÃ§Ã£o", wf)


if __name__ == "__main__":
    unittest.main()
