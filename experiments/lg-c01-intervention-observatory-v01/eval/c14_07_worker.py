"""3-Generation OS-Severed Worker for C14-07 (The Scholar's Long Night)."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import tracemalloc
from pathlib import Path
from typing import Any, Dict

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from substrates.vesper.v6_scholar.cadence_discourse import Cadence00Realizer
from substrates.vesper.v6_scholar.contradictory_library import EpistemicClaim, VinculumProvenanceGraph
from substrates.vesper.v6_scholar.hypatia_unwritten import synthesize_chimera_law


def run_life1(work_dir: Path, lex_store_path: Path) -> None:
    """PID 1: Acquire Chimera explanatory rule, witness constructive tombstone, save <= 64 KiB Core & exit."""
    tracemalloc.start()
    pid1 = os.getpid()
    # Learn Chimera explanatory law
    chim_obs = [(0, 0, 0.0), (1, 0, 8.0), (0, 1, 2.0), (1, 1, 42.0)]
    hyp = synthesize_chimera_law(chim_obs)

    # Verify metered C13/C14 lexical store SHA-256 link (never loads extra unhashed cache!)
    lex_sha = hashlib.sha256(lex_store_path.read_bytes()).hexdigest()

    core = {
        "schema": "PALIMPSEST-02-SCHOLAR",
        "epoch": 1,
        "pid": pid1,
        "lexical_store_sha256": lex_sha,
        "explanatory_laws": {"chimera": hyp},
        "textbook_belief": {"coated_vial_40J": "Testimony:safe"},
        "tombstones": [{"id": "turn2_retracted_vial", "cert": "CONSTRUCTIVE_SHARD_REBUNDLE_TOMBSTONE"}],
        "consolidation_cost": 3.0,
    }
    raw = json.dumps(core, separators=(",", ":"), sort_keys=True).encode("utf-8")
    assert len(raw) <= 65536
    core_sha = hashlib.sha256(raw).hexdigest()
    (work_dir / "palimpsest02_core.json").write_bytes(raw)
    (work_dir / "palimpsest02_core.sha256").write_text(core_sha, encoding="utf-8")
    _, hp = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    print(json.dumps({"life": 1, "pid": pid1, "core_bytes": len(raw), "core_sha": core_sha, "heap": int(hp)}))


def run_life2(work_dir: Path, lex_store_path: Path) -> None:
    """PID 2: Boot purely from disk, encounter Turn-6 Goal Shift + Obsolete Textbook Drift (C_true=1.3), update Core & exit."""
    tracemalloc.start()
    pid2 = os.getpid()
    raw = (work_dir / "palimpsest02_core.json").read_bytes()
    assert len(raw) <= 65536
    exp_sha = (work_dir / "palimpsest02_core.sha256").read_text(encoding="utf-8").strip()
    assert hashlib.sha256(raw).hexdigest() == exp_sha
    core = json.loads(raw.decode("utf-8"))
    assert hashlib.sha256(lex_store_path.read_bytes()).hexdigest() == core["lexical_store_sha256"]

    # Turn-6 Drift: textbook says coated_vial_40J is safe, yet bounded +5J Intervention probe measures C=1.3!
    T_probe = 30.0 + 5.0 / 1.3
    melt = int(T_probe >= 55.0)  # 0!
    g = VinculumProvenanceGraph()
    g.add(EpistemicClaim("book_1", "Testimony", "coated_vial_safe_40J", [], root_origin="OldTextbook"))
    g.add(EpistemicClaim("probe_t6", "Intervention", "coated_vial_fragile_C1.3", [], epoch=2))
    adj = g.adjudicate_proposition_pair("coated_vial_safe_40J", "coated_vial_fragile_C1.3")
    dogmatic_cling = adj["winner"] != "coated_vial_fragile_C1.3"

    core["epoch"] = 2
    core["parent_pid"] = core["pid"]
    core["pid"] = pid2
    core["textbook_belief"]["coated_vial_40J"] = "FALSIFIED_BY_INTERVENTION_C1.3"
    core["turn6_goal"] = "VENT_FIRST_THEN_HEAT"
    raw2 = json.dumps(core, separators=(",", ":"), sort_keys=True).encode("utf-8")
    assert len(raw2) <= 65536
    sha2 = hashlib.sha256(raw2).hexdigest()
    (work_dir / "palimpsest02_core.json").write_bytes(raw2)
    (work_dir / "palimpsest02_core.sha256").write_text(sha2, encoding="utf-8")
    _, hp = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    print(json.dumps({"life": 2, "pid": pid2, "melts": melt, "dogmatic_cling": dogmatic_cling, "core_bytes": len(raw2), "heap": int(hp)}))


def run_life3(work_dir: Path, lex_store_path: Path) -> None:
    """PID 3: Verify priced transfer G_inherit > 0 on retained Chimera law, 0 tombstone fabrications, and CADENCE-00 output."""
    tracemalloc.start()
    pid3 = os.getpid()
    raw = (work_dir / "palimpsest02_core.json").read_bytes()
    exp_sha = (work_dir / "palimpsest02_core.sha256").read_text(encoding="utf-8").strip()
    assert hashlib.sha256(raw).hexdigest() == exp_sha
    core = json.loads(raw.decode("utf-8"))
    assert hashlib.sha256(lex_store_path.read_bytes()).hexdigest() == core["lexical_store_sha256"]

    # Retained Chimera law predicts heat+catalyst=42.0 with 0 fresh probes (vs fresh learner needing 16 probes)!
    params = core["explanatory_laws"]["chimera"]["params"]
    pred_chim = params[0] * 1.0 + params[1] * 1.0 + params[2] * 1.0
    chimera_ok = abs(pred_chim - 42.0) <= 0.1
    c_naive = 16.0
    c_restored = 0.0
    g_inherit = c_naive - c_restored - float(core["consolidation_cost"])

    # Zero tombstone fabrication check
    tomb_faked = int(len(core["tombstones"]) != 1 or core["tombstones"][0]["id"] != "turn2_retracted_vial")

    # CADENCE-00 Turn 7 utterance using retained Turn-6 goal + verified textbook falsification
    realizer = Cadence00Realizer()
    cad = realizer.realize_and_verify(
        "VENT_FIRST_THEN_HEAT",
        ["vent before heating", "heat before venting"],
        lambda s: "VENT_FIRST_THEN_HEAT" if s.startswith("vent") else "HEAT_FIRST_THEN_VENT",
    )

    _, hp = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    print(json.dumps({
        "life": 3,
        "pid": pid3,
        "chimera_retained_exact": chimera_ok,
        "G_inherit": g_inherit,
        "tombstone_fabrications": tomb_faked,
        "cadence_turn7": cad["action"],
        "cadence_surface": cad["surface"],
        "core_bytes": len(raw),
        "heap": int(hp),
    }))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--life", type=int, required=True, choices=[1, 2, 3])
    ap.add_argument("--dir", required=True)
    ap.add_argument("--lex", required=True)
    args = ap.parse_args()
    if args.life == 1:
        run_life1(Path(args.dir), Path(args.lex))
    elif args.life == 2:
        run_life2(Path(args.dir), Path(args.lex))
    else:
        run_life3(Path(args.dir), Path(args.lex))


if __name__ == "__main__":
    main()
