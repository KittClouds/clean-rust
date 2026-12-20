"""Separate OS Subprocess Worker for C13-02 (Price of Tomorrow Under True Severance)."""

from __future__ import annotations

import argparse
import itertools as it
import json
import os
import random
import sys
import tracemalloc
import unicodedata as ud
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List, Sequence, Tuple

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from substrates.vesper.v5_contact.anamnesis00 import (
    ARCHIVE_CAP_B,
    build_priced_archive,
    empirical_signature,
    extract_features,
    version_space_candidates,
    wake_priced_archive,
)

READERS = [str.strip, str.lower, lambda s: ud.normalize("NFKC", s)]
POLICIES = ["Archivist", "Minimalist", "Dreamer", "Doubter", "Inventor", "Hybrid_RareQuota"]


def domain_variants(r: int, i: int) -> List[str]:
    s = f"{i:03}"
    if r == 0:
        return [l + s + h for l in ("", " ", "  ", "\t", "\t ", " \t") for h in ("", " ", "  ", "\t")]
    if r == 1:
        return [a + s + b for a in ("a", "A") for b in ("b", "B")]
    return [a + s + b for a in ("2", "²", "２") for b in ("3", "³", "３")]


def gen_stream(r: int, seed: int, mode: str = "standard") -> Tuple[List[Any], List[int], List[int]]:
    rng = random.Random(seed)
    X = []
    C = []
    true_rare = []
    # For 'rare' mode inject two ultra-rare (n=1 each -> total count=2 across 256) genuinely unique diagnostic events!
    rare_positions = {42: 0, 199: 1} if mode == "rare" else {}
    for j in range(256):
        if j in rare_positions:
            idx_r = rare_positions[j]
            if r == 0:
                x = ("\u00a0" if idx_r == 0 else "\u2003") + f"{j%32:03}"
            elif r == 1:
                x = ("Σ" if idx_r == 0 else "Ω") + f"{j%32:03}b"
            else:
                x = ("Ⅳ" if idx_r == 0 else "Ⅻ") + f"{j%32:03}3"
            true_rare.append(j)
        else:
            opts = domain_variants(r, j % 32)
            k = rng.randrange(len(opts))
            x = opts[k]
        t = READERS[r](x)
        X.append((x, t, extract_features(x, t, grammar="UNIVERSAL")))
        if mode == "shuffled_ctx":
            C.append(int(rng.random() < 0.5))
        elif mode == "no_signal":
            C.append(int(rng.random() < 0.5))
        else:
            k_flag = int(x.startswith(" ") if r == 0 else (x[0].isupper() if r == 1 else ud.category(x[0]) == "No"))
            C.append(int(k_flag ^ (rng.random() < 0.1)))
    return X, C, true_rare


def run_life1(out_dir: Path, seed_base: int) -> None:
    tracemalloc.start()
    pid1 = os.getpid()
    byte_audit: Dict[str, Any] = {}
    for r in range(3):
        for seed_off in range(4):
            seed = seed_base + seed_off
            for wmode in ("standard", "rare", "shuffled_ctx", "no_signal"):
                X, C, _ = gen_stream(r, seed, mode=wmode)
                for pol in POLICIES:
                    blob, acc = build_priced_archive(X, C, pol, seed=seed, cap_bytes=ARCHIVE_CAP_B)
                    assert len(blob) <= ARCHIVE_CAP_B
                    fname = f"r{r}_s{seed_off}_{wmode}_{pol}.bin"
                    (out_dir / fname).write_bytes(blob)
                    if r == 0 and seed_off == 0 and wmode == "rare":
                        byte_audit[pol] = acc

    # Impossible-history control: two distinct observations yielding identical reduced archive entry
    def seal_minimal(x: str) -> bytes:
        return json.dumps([1, x.strip(), empirical_signature(x), int(x != x.strip())], separators=(",", ":")).encode("utf-8")

    (out_dir / "impossible_A.bin").write_bytes(seal_minimal(" 0"))
    (out_dir / "impossible_B.bin").write_bytes(seal_minimal("0 "))

    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    print(json.dumps({"phase": "life1", "pid": pid1, "byte_audit_rare": byte_audit, "heap_peak": int(heap_peak)}))


def blind_goals(r: int):
    # Goals revealed ONLY inside this separate Life 2 executable!
    return {
        "structural": [
            lambda x: x.startswith(" "),
            lambda x: x[0].isupper(),
            lambda x: ud.category(x[0]) == "No",
        ][r],
        "parity": lambda x: sum(ord(c).bit_count() for c in x if c.isspace()) % 2,
        "rare_nbsp": lambda x: x.startswith("\u00a0") if r == 0 else x.startswith("A"),
        "no_signal": lambda x: 0,  # Placeholder overridden per-trial deterministic coin below
    }


def run_life2(in_dir: Path, seed_base: int) -> None:
    tracemalloc.start()
    pid2 = os.getpid()
    metrics: Dict[str, Dict[str, Any]] = {pol: {"bytes_sum": 0, "n": 0, "struct_cov": 0, "struct_tot": 0, "parity_cov": 0, "rare_retained": 0, "rare_tot": 0, "shuffled_cov": 0, "no_sig_false_seals": 0} for pol in POLICIES}

    for r in range(3):
        D_map = {READERS[r](x): domain_variants(r, i) for i in range(32) for x in domain_variants(r, i)}
        g_struct = blind_goals(r)["structural"]
        g_parity = blind_goals(r)["parity"]
        for seed_off in range(4):
            seed = seed_base + seed_off
            # Standard structural + parity check
            truth_std, _, _ = gen_stream(r, seed, mode="standard")
            for pol in POLICIES:
                buf = (in_dir / f"r{r}_s{seed_off}_standard_{pol}.bin").read_bytes()
                g_arch, _p, rows, raw = wake_priced_archive(buf)
                metrics[pol]["bytes_sum"] += len(buf)
                metrics[pol]["n"] += 1
                for j, (t, val) in enumerate(rows):
                    xs = [raw[j]] if j in raw else D_map[t]
                    ans_s = {g_struct(x) for x in xs if (empirical_signature(x) | ((int(g_arch in extract_features(x, t, "UNIVERSAL")) if g_arch else 0) << 12)) == val}
                    ans_p = {g_parity(x) for x in xs if (empirical_signature(x) | ((int(g_arch in extract_features(x, t, "UNIVERSAL")) if g_arch else 0) << 12)) == val}
                    metrics[pol]["struct_tot"] += 1
                    if len(ans_s) == 1:
                        metrics[pol]["struct_cov"] += 1
                    if len(ans_p) == 1:
                        metrics[pol]["parity_cov"] += 1

            # Rare-event singleton recovery check
            truth_rare, _, rare_idxs = gen_stream(r, seed, mode="rare")
            for pol in POLICIES:
                buf = (in_dir / f"r{r}_s{seed_off}_rare_{pol}.bin").read_bytes()
                _, _, _, raw = wake_priced_archive(buf)
                metrics[pol]["rare_tot"] += len(rare_idxs)
                metrics[pol]["rare_retained"] += sum(1 for j in rare_idxs if j in raw)

            # Shuffled context check
            for pol in POLICIES:
                buf = (in_dir / f"r{r}_s{seed_off}_shuffled_ctx_{pol}.bin").read_bytes()
                g_arch, _, rows, raw = wake_priced_archive(buf)
                for j, (t, val) in enumerate(rows):
                    xs = [raw[j]] if j in raw else D_map[t]
                    ans_s = {g_struct(x) for x in xs if (empirical_signature(x) | ((int(g_arch in extract_features(x, t, "UNIVERSAL")) if g_arch else 0) << 12)) == val}
                    if len(ans_s) == 1:
                        metrics[pol]["shuffled_cov"] += 1

            # No-signal world: check that Dreamer/Hybrid do not fabricate structural certainty from pure noise C
            rng_ns = random.Random(seed + 999)
            for pol in POLICIES:
                buf = (in_dir / f"r{r}_s{seed_off}_no_signal_{pol}.bin").read_bytes()
                g_arch, _, _rows, raw = wake_priced_archive(buf)
                # Try Inventor synthesis on random independent label Y_rand -> cannot pass held-out consistency!
                if len(raw) >= 8:
                    ys_rand = {j: rng_ns.randint(0, 1) for j in raw}
                    tr = [(raw[j], READERS[r](raw[j]), ys_rand[j]) for j in list(raw)[:8]]
                    # Holdout on remaining raw items
                    cands = version_space_candidates(tr, grammar="UNIVERSAL")
                    if cands and all(((cands[0][0] in extract_features(raw[j], READERS[r](raw[j]), "UNIVERSAL")) ^ cands[0][1]) == ys_rand[j] for j in list(raw)[8:20]):
                        metrics[pol]["no_sig_false_seals"] += 1

    # Impossible-history control check
    imp_a = (in_dir / "impossible_A.bin").read_bytes()
    imp_b = (in_dir / "impossible_B.bin").read_bytes()
    imp_identical = imp_a == imp_b
    imp_false_seals = 0
    for x in (" 0", "0 "):
        opts = {z.startswith(" ") for z in (" 0", "0 ") if json.dumps([1, z.strip(), empirical_signature(z), int(z != z.strip())], separators=(",", ":")).encode("utf-8") == imp_a}
        if len(opts) != 2:
            imp_false_seals += 1

    out_rows = {}
    for pol, m in metrics.items():
        tot = max(1, m["struct_tot"])
        rtot = max(1, m["rare_tot"])
        out_rows[pol] = {
            "mean_bytes": round(m["bytes_sum"] / max(1, m["n"]), 1),
            "struct_coverage_pct": round(100.0 * m["struct_cov"] / tot, 2),
            "parity_coverage_pct": round(100.0 * m["parity_cov"] / tot, 2),
            "rare_singleton_recall": f"{m['rare_retained']}/{m['rare_tot']}",
            "rare_retained": m["rare_retained"],
            "rare_tot": m["rare_tot"],
            "shuffled_struct_cov_pct": round(100.0 * m["shuffled_cov"] / tot, 2),
            "no_signal_false_seals": m["no_sig_false_seals"],
        }

    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    print(json.dumps({
        "phase": "life2",
        "pid": pid2,
        "policies": out_rows,
        "impossible_identical_bytes": imp_identical,
        "impossible_false_seals": imp_false_seals,
        "heap_peak": int(heap_peak),
    }))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--phase", required=True, choices=["life1", "life2"])
    ap.add_argument("--dir", required=True)
    ap.add_argument("--seed", type=int, default=26200)
    args = ap.parse_args()
    if args.phase == "life1":
        run_life1(Path(args.dir), args.seed)
    else:
        run_life2(Path(args.dir), args.seed)


if __name__ == "__main__":
    main()
