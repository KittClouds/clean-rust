import hashlib
import json
from pathlib import Path

ROOT = Path(r"C:\code land\clean-rust\Orraea-Odin")
RUN = Path(r"C:\orraea-odin-target\pantheon\runs\zeta-a001")

REFS = [
    ("arithmetica-a001", ROOT / "arithmetica-a001" / "src" / "ar1_a3_a4_primes.odin"),
    ("arithmetica-a001", ROOT / "arithmetica-a001" / "src" / "ar1_a5_a6_zeta.odin"),
    ("bionic_metasurface_ocellus", ROOT / "orraea-eyes" / "bionic_metasurface_ocellus" / "src" / "bareiss_kernel.odin"),
    ("palindromia", ROOT / "palindromia" / "src" / "pal_retrodict.odin"),
    ("grimoire-trace-ad", ROOT / "grimoire-trace-ad" / "receipts" / "f3b-anamnesis.json"),
]

def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()

def main():
    items = []
    for tree, p in REFS:
        if p.exists():
            b = p.read_bytes()
            items.append({"tree": tree, "path": str(p), "bytes": len(b), "sha256": sha256_bytes(b), "available": True})
        else:
            items.append({"tree": tree, "path": str(p), "available": False})
    obj = {
        "schema": "ZETA-A001-SOURCE-LOCK-V01",
        "gematria_standalone_dir": "UNAVAILABLE_ON_DISK",
        "prior_art_notes": {
            "arithmetica-a001": "Owns GF(257) BM, mod 6/30/210 prime wheels, Mobius {4,9,25} sieve, Hardy Z(t) Hankel-2, ar1_div_i128_pos.",
            "bionic_metasurface_ocellus": "Owns pure-i128 Bareiss-Jordan RREF + GCD kernel basis (bareiss_kernel.odin).",
            "palindromia_and_grimoire": "Own Boolean VAULT_4X4 retrodiction fibers and rope-key F3-B ANAMNESIS wakes.",
        },
        "refs": items,
    }
    RUN.mkdir(parents=True, exist_ok=True)
    (RUN / "SOURCE-LOCK.json").write_text(json.dumps(obj, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"locked_refs": len(items), "all_ok": all(x["available"] for x in items)}, indent=2))

if __name__ == "__main__":
    main()
