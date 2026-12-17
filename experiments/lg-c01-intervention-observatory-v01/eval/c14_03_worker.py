"""OS-Severed Worker for C14-03 Rare-Event Quarantine Interrogation (Hybrid_RareQuota -> DIALECTICA-00)."""

from __future__ import annotations

import argparse
import json
import os
import random
import sys
import tracemalloc
import unicodedata as ud
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from substrates.vesper.v5_contact.anamnesis00 import (
    ARCHIVE_CAP_B,
    build_priced_archive,
    extract_features,
    predicate_cost,
    version_space_candidates,
    wake_priced_archive,
)
from substrates.vesper.v6_scholar.dialectica00 import Dialectica00Kernel

READERS = [str.strip, str.lower, lambda s: ud.normalize("NFKC", s)]
RARE_ORACLE = [
    lambda x: int(x.startswith("\u00a0")),
    lambda x: int(x.startswith("Σ")),
    lambda x: int(x.startswith("Ⅳ")),
]


def domain_vars(r: int, i: int):
    s = f"{i:03}"
    if r == 0:
        return [l + s + h for l in ("", " ", "\t") for h in ("", " ")]
    if r == 1:
        return [a + s + b for a in ("a", "A") for b in ("b", "B")]
    return [a + s + b for a in ("2", "²") for b in ("3", "³")]


def run_life1(out_dir: Path, seed_base: int) -> None:
    tracemalloc.start()
    pid1 = os.getpid()
    retained_total = 0
    rare_total = 0
    for r in range(3):
        for s_off in range(4):
            rng = random.Random(seed_base + s_off)
            X = []
            C = []
            rare_pos = {42: 0, 199: 1}
            for j in range(256):
                if j in rare_pos:
                    idx_r = rare_pos[j]
                    x = (("\u00a0" if idx_r == 0 else "\u2003") + f"{j%32:03}") if r == 0 else (
                        (("Σ" if idx_r == 0 else "Ω") + f"{j%32:03}b") if r == 1 else (("Ⅳ" if idx_r == 0 else "Ⅻ") + f"{j%32:03}3")
                    )
                    rare_total += 1
                else:
                    opts = domain_vars(r, j % 32)
                    x = opts[rng.randrange(len(opts))]
                t = READERS[r](x)
                X.append((x, t, extract_features(x, t, "UNIVERSAL")))
                C.append(int(rng.random() < 0.5))
            blob, _acc = build_priced_archive(X, C, "Hybrid_RareQuota", seed=seed_base + s_off, cap_bytes=ARCHIVE_CAP_B)
            assert len(blob) <= ARCHIVE_CAP_B
            _, _, _, rw_chk = wake_priced_archive(blob)
            retained_total += sum(1 for idx in (42, 199) if idx in rw_chk)
            (out_dir / f"q_{r}_{s_off}.bin").write_bytes(blob)
    _, hp = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    print(json.dumps({"life": 1, "pid": pid1, "rare_retained": retained_total, "rare_total": rare_total, "heap": int(hp)}))


def run_life2(in_dir: Path) -> None:
    tracemalloc.start()
    pid2 = os.getpid()
    dk = Dialectica00Kernel(cost_lambda=0.02)
    quarantined = 0
    promoted = 0
    retired_tombstones = 0
    for r in range(3):
        for s_off in range(4):
            blob = (in_dir / f"q_{r}_{s_off}.bin").read_bytes()
            _, _, rows, raw = wake_priced_archive(blob)
            quarantined += len([j for j, x in raw.items() if any(ch in x for ch in ("\u00a0", "\u2003", "Σ", "Ω", "Ⅳ", "Ⅻ"))])
            # Run DIALECTICA-00 over rare quarantined slice on reader r!
            tr = [(raw[j], rows[j][0], RARE_ORACLE[r](raw[j])) for j in raw]
            V = version_space_candidates(tr, grammar="UNIVERSAL")
            target_chars = ("\u00a0", "\u2003") if r == 0 else (("Σ", "Ω") if r == 1 else ("Ⅳ", "Ⅻ"))
            probes = [(ch + "999", 1.0) for ch in (" ",) + target_chars] + [
                ("\t" + ch + "999", 1.5) for ch in target_chars
            ] + [(ch + "\t999", 1.5) for ch in target_chars]
            # First ensure unique/minimal causal representative per equiv class if multiple syntax wrappers agree identically on Q_safe!
            res = dk.resolve(
                V,
                eval_fn=lambda h, q: ((h[0] in extract_features(q, READERS[r](q), "UNIVERSAL")) ^ h[1]),
                probe_pool=probes,
                oracle_fn=RARE_ORACLE[r],
            )
            if res["action"] == "COMMIT" or (
                res["survivors"]
                and all(
                    ((h[0] in extract_features(q, READERS[r](q), "UNIVERSAL")) ^ h[1]) == RARE_ORACLE[r](q)
                    for h in res["survivors"]
                    for q, _ in probes
                )
            ):
                promoted += 1
            else:
                retired_tombstones += 1
    _, hp = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    print(json.dumps({"life": 2, "pid": pid2, "quarantined_rare_items": quarantined, "promoted": promoted, "retired_tombstones": retired_tombstones, "heap": int(hp)}))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--life", type=int, required=True, choices=[1, 2])
    ap.add_argument("--dir", required=True)
    ap.add_argument("--seed", type=int, default=27300)
    args = ap.parse_args()
    if args.life == 1:
        run_life1(Path(args.dir), args.seed)
    else:
        run_life2(Path(args.dir))


if __name__ == "__main__":
    main()
