from __future__ import annotations

import hashlib
import json
import sys
import tempfile
import unittest
import urllib.parse
from pathlib import Path

TOOL_DIR = Path(__file__).resolve().parent
if str(TOOL_DIR) not in sys.path:
    sys.path.insert(0, str(TOOL_DIR))

import manifest_sync as ms


def _sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _build_fixture(
    *,
    published_at: str = "2026-12-29T01:00:00Z",
    source_hash: str = "a" * 64,
    game_version: str = "043.0.0",
    notes: str = "Atualização de teste da tradução PT-BR.",
) -> tuple[dict, dict, dict, bytes]:
    ts = published_at.replace("-", "").replace(":", "").replace("T", "-").replace("Z", "")
    # format YYYYMMDD-HHMMSS
    ts = f"{ts[:8]}-{ts[9:15]}"
    tag = f"ak-auto-{ts}-{source_hash[:12]}"
    trans_bytes = b"zip-translation-bytes"
    bep_bytes = b"zip-bepinex-bytes"
    libs_bytes = b"zip-unity-libs-bytes"
    build_bytes = b'{"schema":1}'

    manifest = {
        "schemaVersion": 2,
        "translationVersion": tag,
        "publishedAt": published_at,
        "gameVersion": game_version,
        "sourceHash": source_hash,
        "releaseNotes": notes,
        "packages": {
            "translation": {
                "fileName": f"arknights-ptbr-{tag}.zip",
                "url": f"https://github.com/{ms.AUTHORIZED_REPOSITORY}/releases/download/{tag}/arknights-ptbr-{tag}.zip",
                "size": len(trans_bytes),
                "sha256": _sha(trans_bytes),
            },
            "bepinex": {
                "fileName": ms.BEPINEX_ASSET,
                "url": f"https://github.com/{ms.AUTHORIZED_REPOSITORY}/releases/download/{tag}/{urllib.parse.quote(ms.BEPINEX_ASSET, safe='.-_~')}",
                "size": len(bep_bytes),
                "sha256": _sha(bep_bytes),
            },
            "unityLibs": {
                "fileName": ms.UNITY_LIBS_ASSET,
                "url": f"https://github.com/{ms.AUTHORIZED_REPOSITORY}/releases/download/{tag}/{ms.UNITY_LIBS_ASSET}",
                "size": len(libs_bytes),
                "sha256": _sha(libs_bytes),
            },
        },
        "files": {
            "ArknightsPTBR/ArknightsPTBR.Runtime.dll": {
                "size": 1234,
                "sha256": "b" * 64,
            }
        },
    }
    manifest_bytes = (json.dumps(manifest, ensure_ascii=False, indent=2) + "\n").encode("utf-8")

    def asset(aid: int, name: str, raw: bytes) -> dict:
        return {
            "id": aid,
            "name": name,
            "size": len(raw),
            "url": f"https://api.github.com/repos/{ms.AUTHORIZED_REPOSITORY}/releases/assets/{aid}",
            "browser_download_url": f"https://github.com/{ms.AUTHORIZED_REPOSITORY}/releases/download/{tag}/{urllib.parse.quote(name, safe='.-_~')}",
            "digest": f"sha256:{_sha(raw)}",
        }

    release = {
        "tag_name": tag,
        "draft": False,
        "prerelease": False,
        "published_at": published_at,
        "assets": [
            asset(1, f"arknights-ptbr-{tag}.zip", trans_bytes),
            asset(2, ms.BEPINEX_ASSET, bep_bytes),
            asset(3, ms.UNITY_LIBS_ASSET, libs_bytes),
            asset(4, ms.BUILD_MANIFEST_ASSET, build_bytes),
            asset(5, ms.MANIFEST_ASSET, manifest_bytes),
        ],
    }
    event = {
        "client_payload": {
            "repository": ms.AUTHORIZED_REPOSITORY,
            "tag": tag,
            "manifestAsset": ms.MANIFEST_ASSET,
            "manifestSha256": _sha(manifest_bytes),
            "publishedAt": published_at,
            "gameVersion": game_version,
            "sourceHash": source_hash,
        }
    }
    return manifest, release, event, manifest_bytes


class ManifestSyncTests(unittest.TestCase):
    def test_dispatch_valid_and_monotonic(self) -> None:
        manifest, release, event, raw = _build_fixture()
        candidate = ms.candidate_from_dispatch(
            event,
            json_downloader=lambda _u, _t: release,
            byte_downloader=lambda _u, _t: raw,
        )
        self.assertEqual(candidate["translationVersion"], manifest["translationVersion"])

        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "translation_manifest.json"
            res1 = ms.atomic_apply_candidate(out, candidate, mode="dispatch")
            self.assertEqual(res1.decision, "initialized")
            self.assertTrue(res1.changed)

            res2 = ms.atomic_apply_candidate(out, candidate, mode="dispatch")
            self.assertEqual(res2.decision, "already-current")
            self.assertFalse(res2.changed)

            older_manifest, _, _, _ = _build_fixture(
                published_at="2026-12-28T01:00:00Z",
                source_hash="c" * 64,
            )
            with self.assertRaises(ms.RegressionError):
                ms.atomic_apply_candidate(out, older_manifest, mode="dispatch")

            newer_manifest, _, _, _ = _build_fixture(
                published_at="2026-12-30T01:00:00Z",
                source_hash="d" * 64,
            )
            res3 = ms.atomic_apply_candidate(out, newer_manifest, mode="dispatch")
            self.assertEqual(res3.decision, "updated")
            self.assertTrue(res3.changed)

    def test_rejects_bad_repo_and_mutated_manifest(self) -> None:
        manifest, release, event, raw = _build_fixture()
        bad_event = json.loads(json.dumps(event))
        bad_event["client_payload"]["repository"] = "evil/repo"
        with self.assertRaises(ms.ContractError):
            ms.validate_dispatch_payload(bad_event["client_payload"])

        mutated = json.loads(json.dumps(manifest))
        mutated["releaseNotes"] = "Alterado!"
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "translation_manifest.json"
            ms.atomic_apply_candidate(out, manifest, mode="dispatch")
            with self.assertRaises(ms.RegressionError):
                ms.atomic_apply_candidate(out, mutated, mode="dispatch")

        with self.assertRaises(ms.ContractError):
            ms.download_manifest_asset(
                release,
                expected_sha256="0" * 64,
                downloader=lambda _u, _t: raw,
            )

    def test_recovery_ignores_prerelease_and_picks_newest(self) -> None:
        m_old, r_old, _, raw_old = _build_fixture(
            published_at="2026-12-28T01:00:00Z",
            source_hash="1" * 64,
        )
        m_new, r_new, _, raw_new = _build_fixture(
            published_at="2026-12-29T02:00:00Z",
            source_hash="2" * 64,
        )
        _, r_pre, _, raw_pre = _build_fixture(
            published_at="2026-12-30T02:00:00Z",
            source_hash="3" * 64,
        )
        r_pre["prerelease"] = True

        # Map distinct URLs (keyed by tag/asset id) to raw bytes
        url_map = {}
        for idx, (rel, raw_b) in enumerate(((r_old, raw_old), (r_new, raw_new), (r_pre, raw_pre)), start=1):
            aid = 100 * idx + 5
            rel["assets"][4]["id"] = aid
            rel["assets"][4]["url"] = f"https://api.github.com/repos/{ms.AUTHORIZED_REPOSITORY}/releases/assets/{aid}"
            url_map[rel["assets"][4]["url"]] = raw_b
        chosen = ms.candidate_from_recovery(
            releases=[r_old, r_pre, r_new],
            byte_downloader=lambda u, _t: url_map[u],
        )
        self.assertIsNotNone(chosen)
        assert chosen is not None
        self.assertEqual(chosen["translationVersion"], m_new["translationVersion"])
        self.assertNotEqual(chosen["translationVersion"], m_old["translationVersion"])


if __name__ == "__main__":
    unittest.main()
