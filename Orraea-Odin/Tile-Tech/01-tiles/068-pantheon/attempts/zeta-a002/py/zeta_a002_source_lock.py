"""
PANTHEON · ZETA-a002 · Source Lock & Custody Snapshot
Locks immutable ZETA-a001 manifest + receipt + read-only donor refs (incl. grimoire-trace-ad
and CBWA v2.5 Cold-H continuation_envelope.odin). Gematria standalone dir remains UNAVAILABLE_ON_DISK.
"""

import hashlib
import json
from pathlib import Path

RUN = Path(r"C:\orraea-odin-target\pantheon\runs\zeta-a002")

LOCKED_FILES = [
    ("zeta-a001", Path(r"C:\orraea-odin-target\pantheon\runs\zeta-a001\ARTIFACT-MANIFEST.json")),
    ("zeta-a001", Path(r"C:\orraea-odin-target\pantheon\runs\zeta-a001\WORKBENCH-RECEIPT.json")),
    ("zeta-a001", Path(r"C:\code land\clean-rust\Orraea-Odin\pantheon\attempts\zeta-a001\zeta_tile\src\zeta_character.odin")),
    ("zeta-a001", Path(r"C:\code land\clean-rust\Orraea-Odin\pantheon\attempts\zeta-a001\zeta_tile\src\zeta_valuation.odin")),
    ("zeta-a001", Path(r"C:\code land\clean-rust\Orraea-Odin\pantheon\attempts\zeta-a001\zeta_tile\src\zeta_exterior.odin")),
    ("arithmetica-a001", Path(r"C:\code land\clean-rust\Orraea-Odin\arithmetica-a001\src\ar1_a3_a4_primes.odin")),
    ("arithmetica-a001", Path(r"C:\code land\clean-rust\Orraea-Odin\arithmetica-a001\src\ar1_a5_a6_zeta.odin")),
    ("bionic_metasurface_ocellus", Path(r"C:\code land\clean-rust\Orraea-Odin\orraea-eyes\bionic_metasurface_ocellus\src\bareiss_kernel.odin")),
    ("palindromia", Path(r"C:\code land\clean-rust\Orraea-Odin\palindromia\src\pal_retrodict.odin")),
    ("grimoire-trace-ad", Path(r"C:\code land\clean-rust\Orraea-Odin\grimoire-trace-ad\src\common.odin")),
    ("grimoire-trace-ad", Path(r"C:\code land\clean-rust\Orraea-Odin\grimoire-trace-ad\src\dv_trace_world.odin")),
    ("grimoire-trace-ad", Path(r"C:\code land\clean-rust\Orraea-Odin\grimoire-trace-ad\receipts\f3b-anamnesis.json")),
    ("wave2_bedrock-cbwa-v2", Path(r"C:\code land\clean-rust\Orraea-Odin\orraea-eyes\wave2_bedrock\cbwa-v2\src\continuation_envelope.odin")),
]


def sha256_file(p: Path):
    data = p.read_bytes()
    return len(data), hashlib.sha256(data).hexdigest()


def main():
    RUN.mkdir(parents=True, exist_ok=True)
    refs = []
    for tree, p in LOCKED_FILES:
        if p.exists():
            sz, dg = sha256_file(p)
            refs.append({"tree": tree, "path": str(p), "bytes": sz, "sha256": dg, "available": True})
        else:
            refs.append({"tree": tree, "path": str(p), "bytes": 0, "sha256": "", "available": False})

    doc = {
        "schema": "ZETA-A002-SOURCE-LOCK-V01",
        "campaign": "pantheon-zeta",
        "attempt": "a002",
        "inherited_reference": {
            "attempt": "a001",
            "library_run_key": "research:run:pantheon-zeta:a001:860c521989b03c296239",
            "commit_id": "c-lib-860c521989b03c2962395690ff3046c18da4b5af906f6de6575510455bd38853",
            "qualification": "HOLD",
            "historical_scope_deviation": "a001 Owner GO text stated no native tile construction in that phase, while user prefix explicitly directed building an Odin tile; both Python research and greenfield zeta_tile were executed and preserved immutably in a001.",
        },
        "gematria_standalone_dir": "UNAVAILABLE_ON_DISK",
        "grimoire_available": True,
        "cold_h_abi_ref": "CBWA_ABI_V2_5 (0x00020500) via wave2_bedrock/cbwa-v2/src/continuation_envelope.odin (read-only)",
        "refs": refs,
    }
    out = RUN / "SOURCE-LOCK.json"
    out.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")
    avail = sum(1 for r in refs if r["available"])
    print(f"SOURCE-LOCK written: {avail}/{len(refs)} available -> {out}")


if __name__ == "__main__":
    main()
