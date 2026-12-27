#!/usr/bin/env python3
"""
Independent Python Verification Oracle for TILEWIRES-A003 (TileWires V3).
Verifies:
  1. Ultra-strict static hygiene on src/*.odin: 0 floats, 0 `do`, 0 `/` division, 0 `%` modulo, 0 heap allocs.
  2. Non-clobbering custody check across ALL 5 frozen imported donor trees
     (`tilewires`, `tilewires-a002`, `chiralia-a001`, `holonomia-a001`, `gmn-a001`).
  3. Dual-run byte-for-byte SHA-256 determinism (run1 == run2).
  4. Quantitative invariants across all 7 confirmation crucibles (V2 exact parity, 7/7 DRC, live Chiralia,
     live Holonomia, live GOOnomics clad/pore/trunk with lerr==0, and unified V3 hybrid organism).
"""

import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def check_src_hygiene(src_dir: Path) -> dict:
    float_re = re.compile(r"\b(f16|f32|f64|float)\b")
    do_re = re.compile(r"(?:^|[\s;)])do\b")
    alloc_re = re.compile(r"\b(make|new|append|delete)\s*\(")
    div_re = re.compile(r"(?<![/\"'])\s/\s")
    mod_re = re.compile(r"%")
    float_hits, do_hits, div_hits, mod_hits, alloc_hits = [], [], [], [], []
    files = sorted(src_dir.glob("*.odin"))
    assert len(files) >= 5, f"Expected >= 5 src/*.odin files, got {len(files)}"
    for fp in files:
        for lineno, raw in enumerate(fp.read_text(encoding="utf-8").splitlines(), 1):
            code = raw.split("//", 1)[0]
            # Strip string literals before scanning for / or %
            code_nostr = re.sub(r'"[^"]*"', '""', code)
            if float_re.search(code_nostr):
                float_hits.append(f"{fp.name}:{lineno}")
            if do_re.search(code_nostr):
                do_hits.append(f"{fp.name}:{lineno}")
            if div_re.search(code_nostr):
                div_hits.append(f"{fp.name}:{lineno}")
            if mod_re.search(code_nostr):
                mod_hits.append(f"{fp.name}:{lineno}")
            if alloc_re.search(code_nostr):
                alloc_hits.append(f"{fp.name}:{lineno}")
    return {
        "files": len(files),
        "float_hits": len(float_hits),
        "do_hits": len(do_hits),
        "src_div_hits": len(div_hits),
        "src_mod_hits": len(mod_hits),
        "alloc_hits": len(alloc_hits),
    }


def check_donors_untouched(repo_root: Path) -> dict:
    donors = ["tilewires", "tilewires-a002", "chiralia-a001", "holonomia-a001", "gmn-a001"]
    # Verify none of the tracked frozen donor trees have modified files in git status
    out = subprocess.check_output(
        ["git", "-C", str(repo_root), "status", "--short", "--"] + [f"Orraea-Odin/{d}" for d in donors],
        text=True,
    )
    modified = [ln for ln in out.splitlines() if ln.strip() and not ln.startswith("??")]
    assert len(modified) == 0, f"FROZEN DONOR MODIFIED: {modified}"
    return {"donors_checked": len(donors), "modified_tracked_files": len(modified)}


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    repo_root = root.parent.parent
    out_dir = Path(r"C:\orraea-odin-target\tilewires-a003")
    r1 = out_dir / "tilewires_a003_run1.json"
    r2 = out_dir / "tilewires_a003_run2.json"

    hyg = check_src_hygiene(root / "src")
    print(f"[ORACLE] Source hygiene: {hyg}")
    assert hyg["float_hits"] == 0 and hyg["do_hits"] == 0 and hyg["src_div_hits"] == 0 and hyg["src_mod_hits"] == 0 and hyg["alloc_hits"] == 0

    cust = check_donors_untouched(repo_root)
    print(f"[ORACLE] Frozen donor custody: {cust}")

    h1 = sha256_file(r1)
    h2 = sha256_file(r2)
    print(f"[ORACLE] Dual-run SHA-256: run1={h1}  run2={h2}")
    assert h1 == h2, "NON-DETERMINISM DETECTED!"

    data = json.loads(r1.read_text(encoding="utf-8"))
    assert data["abi"]["axon_packet_bytes"] == 64
    assert data["abi"]["tw3_receipt_bytes"] == 128

    assert data["c1_v2_exact_parity"]["chips_matched"] == 5
    assert data["c2_v3_static_drc"]["illegal_caught"] == 7

    c3 = data["c3_live_chiral_wire"]
    assert c3["delivered_sub_guillotine"] == 8
    assert c3["sensed_d0"] == 0 and c3["sensed_d6"] == 6 and c3["sensed_d12"] == 12 and c3["sensed_d15"] == 15
    assert c3["guillotine_uturns"] == 2

    c4 = data["c4_live_holonomia_bus"]
    assert c4["exact_payloads"] == 12 and c4["mean_ram_mutated"] > 2000
    assert c4["forgeries_healed"] == 8 and c4["stokes_crater_reads"] == 4

    c5 = data["c5_live_goo_clad_and_pore"]
    assert c5["clad_delivered"] == 8 and c5["clad_scars"] == 0 and c5["clad_lerr"] == 0
    assert c5["pore_supra_passed"] == 4 and c5["pore_sub_blocked"] == 4 and c5["pore_lerr"] == 0

    c6 = data["c6_live_goo_relay_trunk"]
    assert c6["delivered"] == 4 and c6["warm_promotions"] == 1 and c6["warm_latency"] < c6["cold_latency"] and c6["lerr"] == 0

    c7 = data["c7_unified_v3_organism"]
    assert c7["drc_ok"] is True and c7["chiral_delivered"] > 0 and c7["chiral_sensed_d"] == 5
    assert c7["gauge_delivered"] > 0 and c7["gauge_healed"] == 1
    assert c7["goo_delivered"] > 0 and c7["goo_lerr"] == 0
    assert c7["holonomia_ep_exact"] is True and c7["v2_freeze_ablation_ok"] is True

    print("[ORACLE] ALL TILEWIRES-A003 (V3) INDEPENDENT CHECKS PASSED (0 mismatches, 0/0/0/0/0 hygiene).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
