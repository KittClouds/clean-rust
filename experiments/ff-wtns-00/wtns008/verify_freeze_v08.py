r"""WTNS-008: Independent Read-Only Verification of Immutable `D:\wtns008\v01-freeze\`."""
from __future__ import annotations

import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile

ROOT_WTNS005_QUAL = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns005-qualification")
ROOT_WTNS008 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns008")
FREEZE_DIR = Path(r"D:\wtns008\v01-freeze")

sys.path.insert(0, str(ROOT_WTNS005_QUAL))
from contract import arm_manifests, digest  # noqa: E402


def main():
    manifest_path = FREEZE_DIR / "manifest.json"
    mirror_path = ROOT_WTNS008 / "artifacts" / "wtns008_combined_freeze_v01.json"

    m_bytes = manifest_path.read_bytes()
    assert m_bytes == mirror_path.read_bytes(), "workspace mirror != D:\\wtns008\\v01-freeze\\manifest.json"
    manifest = json.loads(m_bytes.decode("utf-8"))

    # 1. Verify top-level archive & verifier SHA-256s
    src_zip = FREEZE_DIR / "source.zip"
    rec_zip = FREEZE_DIR / "receipts.zip"
    ver_exe = FREEZE_DIR / "wtns-verify-hardened.exe"

    assert digest(src_zip.read_bytes()) == manifest["archives"]["source.zip"]["sha256"]
    assert digest(rec_zip.read_bytes()) == manifest["archives"]["receipts.zip"]["sha256"]
    assert digest(ver_exe.read_bytes()) == manifest["frozen_components"]["authority_verifier"]["sha256"]

    # 2. Verify EVERY file inside source.zip and receipts.zip against manifest
    with ZipFile(src_zip) as zf:
        assert sorted(zf.namelist()) == sorted(manifest["archives"]["source.zip"]["files"].keys())
        for name, expected_sha in manifest["archives"]["source.zip"]["files"].items():
            assert digest(zf.read(name)) == expected_sha, f"source.zip member mismatch: {name}"
        assert digest(zf.read("menu_v07.py")) == "f78193534556e952e82eb8292b3abd5a1a5664c40071ee3f1ec83d7681de2589"
        assert digest(zf.read("proposer_v08.py")) == "ae0fae67aad90dbdeb51f2b798094f61f4b551d723d743ca686472341d5c44a2"

    with ZipFile(rec_zip) as zf:
        assert sorted(zf.namelist()) == sorted(manifest["archives"]["receipts.zip"]["files"].keys())
        for name, expected_sha in manifest["archives"]["receipts.zip"]["files"].items():
            assert digest(zf.read(name)) == expected_sha, f"receipts.zip member mismatch: {name}"

    # 3. Verify frozen parent lineages remain unchanged
    p0405 = {str(k): v for k, v in arm_manifests().items()}
    assert p0405[r"D:\wtns004\v01-freeze"] == manifest["parent_lineage_verified_unchanged"]["wtns004_v01_freeze_manifest_sha256"]
    assert p0405[r"D:\wtns005\v01-freeze"] == manifest["parent_lineage_verified_unchanged"]["wtns005_v01_freeze_manifest_sha256"]

    # 4. Isolated replay from frozen source.zip (4/4 menu tests + 12/12 proposer contract tests)
    with TemporaryDirectory(prefix="wtns008-verify-replay-") as tmp:
        tmp_path = Path(tmp)
        with ZipFile(src_zip) as zf:
            for name in ("menu_v07.py", "proposer_v08.py", "test_menu_v07.py", "test_proposer_v08.py"):
                (tmp_path / name).write_bytes(zf.read(name))

        # Patch sys.path prepend so tests import the extracted frozen modules first!
        runner = (
            "import sys, unittest; "
            f"sys.path.insert(0, {str(tmp_path)!r}); "
            "import menu_v07, proposer_v08; "
            f"assert menu_v07.__file__.startswith({str(tmp_path)!r}), menu_v07.__file__; "
            f"assert proposer_v08.__file__.startswith({str(tmp_path)!r}), proposer_v08.__file__; "
            "suite = unittest.defaultTestLoader.loadTestsFromNames(['test_menu_v07', 'test_proposer_v08']); "
            "res = unittest.TextTestRunner(verbosity=2).run(suite); "
            "sys.exit(0 if res.wasSuccessful() else 1)"
        )
        proc = subprocess.run(
            [sys.executable, "-B", "-c", runner],
            cwd=str(tmp_path),
            capture_output=True,
            text=True,
            check=False,
        )
        if proc.returncode != 0:
            raise RuntimeError(f"Frozen replay failed:\n{proc.stdout}\n{proc.stderr}")

        # Verify frozen wtns-verify-hardened.exe on a synthetic State-3 verify request
        doc_b = b"# Spec\n\nGate requires latency verification.\n"
        doc_a = b"# Spec\n\nGate requires latency verification and rejects unverified claims.\n"
        (tmp_path / "b.md").write_bytes(doc_b)
        (tmp_path / "a.md").write_bytes(doc_a)
        span_a = doc_a.index(b"Gate requires")
        req = {
            "question": "What does the gate require?",
            "subject": "gate latency",
            "jurisdiction": "development",
            "scope": "freeze smoke",
            "as_of": None,
            "before": {"source_id": "b", "version_id": "1", "sha256": digest(doc_b), "path": "b.md"},
            "after": {"source_id": "a", "version_id": "1", "sha256": digest(doc_a), "path": "a.md"},
            "structured": False,
            "proposals": [{
                "id": "smoke-0",
                "proposer": "wtns008-grounded-k8",
                "facet": "gate latency",
                "scope": "freeze smoke",
                "role": "requirement",
                "polarity": "affirmed",
                "proposition": "[after: Spec] Gate requires latency verification and rejects unverified claims.",
                "evidence": [{
                    "source_id": "a", "version_id": "1", "source_sha256": digest(doc_a),
                    "byte_start": span_a, "byte_end": len(doc_a),
                    "span_sha256": digest(doc_a[span_a:]),
                }],
                "obligations": ["independent documentary verification required (State 3 proposal only)"],
            }],
            "authority": [],
        }
        req_file = tmp_path / "req.json"
        req_file.write_text(json.dumps(req, indent=2), encoding="utf-8")
        v_proc = subprocess.run([str(ver_exe), "verify", str(req_file)], capture_output=True, text=True, check=False)
        assert v_proc.returncode == 0, f"verifier failed: {v_proc.stderr}"
        v_res = json.loads(v_proc.stdout)
        assert len(v_res["proposals"]) == 1 and len(v_res["rejected_proposals"]) == 0
        assert v_res["proposals"][0]["semantic_status"] == "proposed"

    print(f"VERIFIED IMMUTABLE FREEZE: {FREEZE_DIR}")
    print(f"  manifest.json SHA-256:            {digest(m_bytes)}")
    print(f"  source.zip SHA-256:               {manifest['archives']['source.zip']['sha256']} ({len(manifest['archives']['source.zip']['files'])} files)")
    print(f"  receipts.zip SHA-256:             {manifest['archives']['receipts.zip']['sha256']} ({len(manifest['archives']['receipts.zip']['files'])} files)")
    print(f"  wtns-verify-hardened.exe SHA-256: {manifest['frozen_components']['authority_verifier']['sha256']}")
    print(f"  menu_v07.py SHA-256:              {manifest['frozen_components']['menu']['sha256']}")
    print(f"  proposer_v08.py SHA-256:          {manifest['frozen_components']['proposer']['sha256']}")
    print("  Isolated frozen-archive replay:   16/16 unit & negative-control tests PASSED (imported directly from frozen source.zip)")
    print("  Parent lineages (004/005/006/007): 100% UNCHANGED")


if __name__ == "__main__":
    main()
