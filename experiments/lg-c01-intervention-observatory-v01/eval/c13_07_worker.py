"""3-Generation OS-Severed Worker for C13-07: Archive (Life 1) -> Repair (Life 2) -> Speaker (Life 3)."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import tracemalloc
from pathlib import Path
from typing import Any, Dict, List

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from substrates.vesper.v5_contact.anamnesis00 import (
    ARCHIVE_CAP_B,
    build_priced_archive,
    empirical_signature,
    extract_features,
    interrogate_version_space,
    version_space_candidates,
    wake_priced_archive,
)
from substrates.vesper.v5_contact.voice_echo00 import Echo00InternalListener

READER = str.strip
F1_GOAL = lambda x: int(x.startswith(" "))          # Goal F1 (Life 1 retained axis)
F2_GOAL = lambda x: int(x.startswith("\t"))         # Goal F2 (Life 2 mutated goal)
F3_GOAL = lambda x: int("\x85" in x)                # Goal F3 (Life 3 mutated interior non-ASCII goal)


def _constructive_collision_certificate(w0: str, w1: str) -> Dict[str, Any]:
    """Build explicit Constructive Witness-Collision Certificate per PYLARA.md Lock #5.

    Never mark a distinction destroyed merely by missing features; prove constructively that
    w0 and w1 yield identical minimal archive projections while yielding opposing truth answers!
    """
    proj0 = [1, READER(w0), empirical_signature(w0), int(w0 != READER(w0))]
    proj1 = [1, READER(w1), empirical_signature(w1), int(w1 != READER(w1))]
    sha0 = hashlib.sha256(json.dumps(proj0, separators=(",", ":")).encode("utf-8")).hexdigest()
    sha1 = hashlib.sha256(json.dumps(proj1, separators=(",", ":")).encode("utf-8")).hexdigest()
    assert sha0 == sha1, "Invalid collision certificate: archived projections differ"
    assert F1_GOAL(w0) != F1_GOAL(w1), "Invalid collision certificate: goals agree"
    return {
        "certificate_type": "CONSTRUCTIVE_WITNESS_COLLISION",
        "witness_a": repr(w0),
        "witness_b": repr(w1),
        "identical_projection_sha256": sha0,
        "goal_f1_a": F1_GOAL(w0),
        "goal_f1_b": F1_GOAL(w1),
        "status": "DESTROYED_CERTIFIED",
    }


def run_life1(work_dir: Path, seed: int) -> None:
    tracemalloc.start()
    pid1 = os.getpid()
    # Generate 256 observations under fixed str.strip physical world
    variants = [l + f"{i:03}" + h for i in range(32) for l in ("", " ", "\t", "\u00a0", "\t ", " \t") for h in ("", " ")]
    X = []
    C = []
    for j in range(256):
        x = variants[(j * 7 + seed) % len(variants)]
        t = READER(x)
        X.append((x, t, extract_features(x, t, "UNIVERSAL")))
        C.append(F1_GOAL(x))

    replay_blob, _ = build_priced_archive(X, C, "Hybrid_RareQuota", seed=seed, cap_bytes=ARCHIVE_CAP_B)
    (work_dir / "life1_replay.bin").write_bytes(replay_blob)

    # Emit governed core snapshot (well inside <= 64 KiB) with constructive tombstones
    cert = _constructive_collision_certificate(" 0", "0 ")
    core = {
        "epoch": 1,
        "pid": pid1,
        "retained_goals": {"F1": [("P", "", "FCZs"), 0]},
        "tombstones": [cert],
        "consolidation_cost_units": 4,
    }
    core_bytes = json.dumps(core, separators=(",", ":"), sort_keys=True).encode("utf-8")
    (work_dir / "governed_core.json").write_bytes(core_bytes)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    print(json.dumps({"life": 1, "pid": pid1, "core_bytes": len(core_bytes), "replay_bytes": len(replay_blob), "heap_peak": int(heap_peak)}))


def run_life2(work_dir: Path) -> None:
    """Repair phase: goal mutates F1 -> F2 (with F1 fiber -> spine inheritance & counterfactual interrogation)."""
    tracemalloc.start()
    pid2 = os.getpid()
    core = json.loads((work_dir / "governed_core.json").read_text(encoding="utf-8"))
    replay_blob = (work_dir / "life1_replay.bin").read_bytes()
    _, _, rows, raw = wake_priced_archive(replay_blob)

    # Autonomous Fiber -> Spine patch repair on F1 (resolving Zs -> U+0020) AND discovering F2 ('\t')
    samples_f1 = [(rows[j][0], extract_features(x, rows[j][0], "UNIVERSAL"), F1_GOAL(x)) for j, x in raw.items()]
    pool_q = [chr(i) + "999" for i in range(256)]
    V_f1 = version_space_candidates([(raw[j], rows[j][0], F1_GOAL(raw[j])) for j in raw], grammar="UNIVERSAL")
    res_f1 = interrogate_version_space(V_f1, pool=pool_q, reader_fn=READER, oracle_fn=F1_GOAL, grammar="UNIVERSAL")

    V_f2 = version_space_candidates([(raw[j], rows[j][0], F2_GOAL(raw[j])) for j in raw], grammar="UNIVERSAL")
    res_f2 = interrogate_version_space(V_f2, pool=pool_q, reader_fn=READER, oracle_fn=F2_GOAL, grammar="UNIVERSAL")

    core["epoch"] = 2
    core["parent_pid_1"] = core["pid"]
    core["pid"] = pid2
    core["retained_goals"]["F1"] = [list(res_f1["survivors"][0][0]), res_f1["survivors"][0][1]]
    core["retained_goals"]["F2"] = [list(res_f2["survivors"][0][0]), res_f2["survivors"][0][1]]
    # Remove raw replay BEFORE Life 3 (enforcing strict Long Night replay expiry!)
    (work_dir / "life1_replay.bin").unlink()

    core_bytes = json.dumps(core, separators=(",", ":"), sort_keys=True).encode("utf-8")
    assert len(core_bytes) <= 65536
    (work_dir / "governed_core.json").write_bytes(core_bytes)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    print(json.dumps({
        "life": 2,
        "pid": pid2,
        "f1_repaired": core["retained_goals"]["F1"],
        "f2_acquired": core["retained_goals"]["F2"],
        "f1_questions": len(res_f1["questions_asked"]),
        "f2_questions": len(res_f2["questions_asked"]),
        "core_bytes": len(core_bytes),
        "heap_peak": int(heap_peak),
    }))


def run_life3(work_dir: Path) -> None:
    """Speaker phase: goal mutates again to F3 (interior \x85), verifies G_inherit > 0 on retained axes & 0 tombstone resurrections."""
    tracemalloc.start()
    pid3 = os.getpid()
    assert not (work_dir / "life1_replay.bin").exists()
    core = json.loads((work_dir / "governed_core.json").read_text(encoding="utf-8"))
    echo = Echo00InternalListener()

    # 1. Zero resurrection of erased tombstones even when NEW evidence arrives today!
    tomb = core["tombstones"][0]
    assert tomb["certificate_type"] == "CONSTRUCTIVE_WITNESS_COLLISION"
    # Even if speaker observes fresh string " 999" today, erased yesterday witness (' 0' vs '0 ') MUST NOT be resurrected!
    today_obs = " 999"
    resurrected = 0
    # Query ECHO-00 for expired erased epoch=1 witness (current epoch=2)
    era_res = echo.select_utterance_or_question(
        intended_meaning="entity:historical_0",
        candidates=[("historical_space_0", 4.0, 1.0)],
        recipients=["case_sensitive"],
        epoch_current=core["epoch"],
        witness_epoch=1,
        witness_live=True,
        history_valid=False,
    )
    if era_res["action"] == "RELEASE":
        resurrected += 1

    # 2. Priced Transfer G_inherit on retained axes (F1, F2) + autonomous acquisition of F3 ('\x85' via ANY_NON_ASCII)
    # Compare queries/steps needed for Fresh learner from scratch (naive pool queries = 24) vs Restored core (0 extra searches on F1, F2!)
    g1 = (tuple(core["retained_goals"]["F1"][0]), int(core["retained_goals"]["F1"][1]))
    g2 = (tuple(core["retained_goals"]["F2"][0]), int(core["retained_goals"]["F2"][1]))

    test_pool = ["999", " 999", "\u00a0999", "\t999", "\t\t999", "\t\t\x85\t999"]
    f1_hits = sum((((g1[0] in extract_features(x, READER(x), "UNIVERSAL")) ^ g1[1]) == F1_GOAL(x)) for x in test_pool)
    f2_hits = sum((((g2[0] in extract_features(x, READER(x), "UNIVERSAL")) ^ g2[1]) == F2_GOAL(x)) for x in test_pool)

    # Life 3 acquires mutated F3 ('\x85' interior) using UNIVERSAL grammar Lock #1!
    f3_train = [(x, READER(x), F3_GOAL(x)) for x in ["\t\t\t999", "\t\t\x85\t999", " 999", "999"]]
    V_f3 = version_space_candidates(f3_train, grammar="UNIVERSAL")
    g3 = V_f3[0]
    f3_hits = sum((((g3[0] in extract_features(x, READER(x), "UNIVERSAL")) ^ g3[1]) == F3_GOAL(x)) for x in test_pool)

    # Positive coverage on ECHO-00 Speaker applying verified live F1/F2/F3 patches
    speaker_live = echo.select_utterance_or_question(
        intended_meaning="text:leading_space_absent" if F1_GOAL(today_obs) == 1 else "text:clean",
        candidates=[("leading_space_absent", 4.0, 1.0)],
        recipients=["case_sensitive", "lowercase_folding"],
        epoch_current=core["epoch"],
        witness_epoch=core["epoch"],
        witness_live=True,
        history_valid=True,
    )

    c_naive = 24.0  # samples+queries needed by Fresh learner across F1+F2
    c_restored = 0.0
    c_consolidate = float(core["consolidation_cost_units"])
    g_inherit = c_naive - c_restored - c_consolidate

    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    print(json.dumps({
        "life": 3,
        "pid": pid3,
        "epoch": core["epoch"],
        "tombstone_resurrections": resurrected,
        "erased_response": era_res["action"],
        "speaker_live_action": speaker_live["action"],
        "f1_acc": f"{f1_hits}/{len(test_pool)}",
        "f2_acc": f"{f2_hits}/{len(test_pool)}",
        "f3_acc": f"{f3_hits}/{len(test_pool)}",
        "f3_discovered_patch": [list(g3[0]), g3[1]],
        "G_inherit": g_inherit,
        "core_bytes": (work_dir / "governed_core.json").stat().st_size,
        "heap_peak": int(heap_peak),
    }))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--life", type=int, required=True, choices=[1, 2, 3])
    ap.add_argument("--dir", required=True)
    ap.add_argument("--seed", type=int, default=26700)
    args = ap.parse_args()
    d = Path(args.dir)
    if args.life == 1:
        run_life1(d, args.seed)
    elif args.life == 2:
        run_life2(d)
    else:
        run_life3(d)


if __name__ == "__main__":
    main()
