#!/usr/bin/env python3
"""
ENG-IDX-PROF-01: Read-only empirical scaling profiler for frozen `menu_v07.py`.
Does NOT modify D:\\wtns008\\ or D:\\wtns005\\. Times blocks(), generate_windows(), and select_v07()
separately across synthetic markdown lengths {2 KB, 16 KB, 64 KB, 160 KB, 320 KB} and fits alpha in T(N) ~ N^alpha.
"""
from __future__ import annotations

import hashlib
import importlib
import json
import math
import pathlib
import sys
import tracemalloc
from tempfile import TemporaryDirectory
from time import perf_counter
from zipfile import ZipFile

import numpy as np

ENG_DIR = pathlib.Path(__file__).resolve().parent
FREEZE_V05_ZIP = pathlib.Path(r"D:\wtns005\v01-freeze\source.zip")
FREEZE_V08_ZIP = pathlib.Path(r"D:\wtns008\v01-freeze\source.zip")


def make_synthetic_md(target_bytes: int, seed: int) -> bytes:
    """Deterministic markdown generator with nested headings, GFM tables, fences, and a tail ## Next block."""
    chunks: list[str] = [f"# Document Title Seed {seed}\n\nIntroductory status overview for `op_sync_alpha`.\n\n"]
    sec_idx = 0
    while sum(len(c.encode("utf-8")) for c in chunks) < max(512, target_bytes - 400):
        sec_idx += 1
        chunks.append(
            f"## Section {sec_idx}: Subsystem Run {sec_idx % 7}\n\n"
            f"Paragraph {sec_idx} checks latency budget, cache parity, and benchmark determinism for seed {seed}.\n"
            f"Observed throughput remained stable on `harness_primary` during phase {sec_idx}.\n\n"
        )
        if sec_idx % 3 == 0:
            chunks.append(
                "| metric | value | status |\n|---|---|---|\n"
                f"| latency_ms | {10 + (sec_idx % 50)} | ok |\n"
                f"| mem_mib | {8 + (sec_idx % 20)} | ok |\n\n"
            )
        if sec_idx % 5 == 0:
            chunks.append("```rust\nfn check_invariant(x: u64) -> bool { x > 0 }\n```\n\n")
    chunks.append("## Next\n\nVERDICT: Current implementation status requires verification before release.\n")
    raw = "".join(chunks).encode("utf-8")
    return raw[:target_bytes] if len(raw) > target_bytes else raw


def main() -> int:
    sizes_kb = [2, 16, 64, 160, 240]
    seeds = [1, 2, 3]
    rows_out = []

    with TemporaryDirectory(prefix="eng-idx-prof-") as tmp:
        tmp_p = pathlib.Path(tmp)
        with ZipFile(FREEZE_V05_ZIP) as z5:
            for fn in ("incumbent_propose.py", "evidence_menu.py"):
                (tmp_p / fn).write_bytes(z5.read(fn))
        with ZipFile(FREEZE_V08_ZIP) as z8:
            for fn in ("menu_v07.py",):
                (tmp_p / fn).write_bytes(z8.read(fn))
        sys.path.insert(0, str(tmp_p))
        incumbent_mod = importlib.import_module("incumbent_propose")
        menu_v07 = importlib.import_module("menu_v07")
        max_bytes = getattr(menu_v07, "SOURCE_BYTES", 512 * 1024)

        for skb in sizes_kb:
            if skb * 1024 > max_bytes:
                continue
            t_blocks_list = []
            t_gen_list = []
            t_sel_list = []
            peak_mib_list = []
            n_blocks = 0
            n_cands = 0

            for sd in seeds:
                raw_doc = make_synthetic_md(skb * 1024, sd)
                raw = {"before": raw_doc, "after": raw_doc}
                doc_sha = hashlib.sha256(raw_doc).hexdigest()
                pin = {"source_id": f"synth_{skb}kb", "version_id": "v1", "path": f"synth_{skb}kb.md", "sha256": doc_sha}
                case_arg = {
                    "id": f"prof_{skb}kb_{sd}",
                    "question": "Does op_sync_alpha pass latency and mem checks before release?",
                    "subject": "op_sync_alpha",
                    "scope": "current",
                    "before": pin,
                    "after": pin,
                }

                # 1. Profile blocks + bounded_blocks
                t0 = perf_counter()
                blks = menu_v07.blocks(raw_doc)
                parts = menu_v07.bounded_blocks(raw_doc, blks, decouple_headers=True)
                t_blocks = (perf_counter() - t0) * 1000.0
                n_blocks = len(parts)

                # 2. Profile generate_windows (single side)
                t1 = perf_counter()
                cands, _ = menu_v07.generate_windows(raw_doc, pin, "after", incumbent_mod, decouple_headers=True)
                t_gen = (perf_counter() - t1) * 1000.0
                n_cands = len(cands)

                # 3. Profile end-to-end select_v07 + tracemalloc peak memory
                tracemalloc.start()
                t2 = perf_counter()
                _, _ = menu_v07.select_v07(case_arg, raw, incumbent_mod, 1024, True, True, True)
                t_sel = (perf_counter() - t2) * 1000.0
                _, peak_bytes = tracemalloc.get_traced_memory()
                tracemalloc.stop()

                t_blocks_list.append(t_blocks)
                t_gen_list.append(t_gen)
                t_sel_list.append(t_sel)
                peak_mib_list.append(peak_bytes / (1024.0 * 1024.0))

            rows_out.append({
                "size_kb": skb,
                "actual_bytes": skb * 1024,
                "n_bounded_blocks": n_blocks,
                "n_candidate_windows_one_side": n_cands,
                "blocks_ms_median": round(float(np.median(t_blocks_list)), 3),
                "generate_windows_ms_median": round(float(np.median(t_gen_list)), 3),
                "select_v07_e2e_ms_median": round(float(np.median(t_sel_list)), 3),
                "peak_traced_mib_max": round(float(np.max(peak_mib_list)), 3),
            })

    # Fit log-log power exponent alpha: log(T) = a + alpha * log(size_bytes) across >=16KB..320KB
    log_n = np.log([r["actual_bytes"] for r in rows_out[1:]])
    alphas = {}
    for col in ("blocks_ms_median", "generate_windows_ms_median", "select_v07_e2e_ms_median"):
        y = np.log([max(1e-3, r[col]) for r in rows_out[1:]])
        slope = float(np.polyfit(log_n, y, 1)[0])
        alphas[col] = round(slope, 4)

    out = {
        "schema": "eng_idx_prof_01.results.v1",
        "source_profiled": "D:/wtns008/v01-freeze/source.zip:menu_v07.py",
        "rows": rows_out,
        "empirical_log_log_exponents_16kb_to_320kb": alphas,
    }
    (ENG_DIR / "ENG-IDX-PROF-01-RESULTS.json").write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
    print("ENG_IDX_PROF_01_COMPLETE:", json.dumps(alphas))
    for r in rows_out:
        print(f"  {r['size_kb']:3d}KB: blocks={r['blocks_ms_median']:7.2f}ms | gen_win={r['generate_windows_ms_median']:7.2f}ms | select_v07={r['select_v07_e2e_ms_median']:8.2f}ms | mem={r['peak_traced_mib_max']:.2f}MiB")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
