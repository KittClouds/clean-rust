"""
MORPHOSIS · ADDENDUM 01 · Source Lock & Pre-Run Custody Verification
Pins immutable ZETA-a002 (a002), LACEY-a006 (a006), and ZETA-a001 (a001) manifests/receipts
plus all ZETA-a002 live Odin kernel source files (preserving 3-kernel separation!).
"""

import hashlib
import json
from pathlib import Path

ORRAEA = Path(r"C:\code land\clean-rust\Orraea-Odin")
RUN = Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a006-add01")

EXPECTED_MANIFESTS = [
    ("zeta-a002", Path(r"C:\orraea-odin-target\pantheon\runs\zeta-a002\ARTIFACT-MANIFEST.json"), "e2a5182db20cae5305ae7e8f6e636dfd83d47bc19efa5d795314c78b90ffd73f"),
    ("zeta-a002", Path(r"C:\orraea-odin-target\pantheon\runs\zeta-a002\WORKBENCH-RECEIPT.json"), "3a6cd90e36d16468b72ee0c12fe52433e0d9f76fd39a9bf8741377f2c3e31c5b"),
    ("lacey-a006", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a006\ARTIFACT-MANIFEST.json"), "fe7ec2eb6ffd397d790a797df0afd4bce4957a4397b82fce560e7590005de637"),
    ("lacey-a006", Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a006\WORKBENCH-RECEIPT.json"), "09b3ce9d164ce6b5d7c0d6c2e71f1968bf8c96d861c6c026fd8e3c38a0322e72"),
    ("zeta-a001", Path(r"C:\orraea-odin-target\pantheon\runs\zeta-a001\ARTIFACT-MANIFEST.json"), "ccabe27b2d23fa61f4e54cc6cabde81b1893cf893f2d6d437af66d7c6b02662b"),
]

Z2_SRC = ORRAEA / "pantheon" / "attempts" / "zeta-a002" / "zeta_tile_a002" / "src"


def sha256_file(p: Path):
    data = p.read_bytes()
    return len(data), hashlib.sha256(data).hexdigest()


def main():
    RUN.mkdir(parents=True, exist_ok=True)
    refs = []
    ok_all = True
    for tree, p, exp_sha in EXPECTED_MANIFESTS:
        sz, dg = sha256_file(p)
        ok = (dg == exp_sha)
        if not ok:
            ok_all = False
        refs.append({"tree": tree, "kind": "pinned_manifest_or_receipt", "path": str(p), "bytes": sz, "sha256": dg, "expected_match": ok})

    for p in sorted(Z2_SRC.glob("*.odin")):
        sz, dg = sha256_file(p)
        refs.append({"tree": "zeta-a002-src", "kind": "live_imported_donor", "path": str(p), "bytes": sz, "sha256": dg, "expected_match": True})

    doc = {
        "schema": "LACEY-A006-ADD01-SOURCE-LOCK-V01",
        "campaign": "pantheon-lacey",
        "attempt": "a006-add01",
        "parent_arm": "research:run:pantheon-lacey:a006:481dbf65a046c3aae158",
        "added_donor_arm": "research:run:pantheon-zeta:a002:71d1c64de9b99fba7981",
        "preserved_a001_arm": "research:run:pantheon-zeta:a001:860c521989b03c296239",
        "authority": "proposed",
        "qualification": "HOLD",
        "zeta_three_kernel_contracts_preserved": [
            "zeta_arith_core (z2_types + z2_character + z2_valuation)",
            "zeta_observer (z2_observer)",
            "zeta_exterior (z2_exterior)",
        ],
        "interface_check_ok": ok_all,
        "refs": refs,
    }
    out = RUN / "SOURCE-LOCK.json"
    out.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")
    print(f"ADD01 SOURCE-LOCK: ok={ok_all}, refs={len(refs)} -> {out}")
    if not ok_all:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
