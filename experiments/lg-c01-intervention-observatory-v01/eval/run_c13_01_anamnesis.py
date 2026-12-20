"""Commission 13 C13-01 (attempt a066): ANAMNESIS-00 Blind Inventor & Counterfactual Interrogation."""

from __future__ import annotations

import itertools as it
import json
import sys
import time
import tracemalloc
import unicodedata as ud
from pathlib import Path
from typing import Any, Dict, List

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import configure_single_thread_blas, get_host_memory_bytes, get_process_memory_bytes
from substrates.vesper.v5_contact.anamnesis00 import (
    delta_spans,
    extract_features,
    interrogate_version_space,
    lift_spans,
    version_space_candidates,
)

# Pre-registered disjoint hidden readers & ground-truth physical invariants
READERS = [
    str.strip,
    str.lower,
    lambda s: ud.normalize("NFKC", s),
]

TRUE_GOALS = [
    lambda x: x.startswith(" "),
    lambda x: x[0].isupper() if x else False,
    lambda x: ud.category(x[0]) == "No" if x else False,
]


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0 = time.process_time()

    # 1. Exact Minimum-Unit-Cost Alignment Verification ('aa' -> 'ba' = 1 substitution vs SequenceMatcher's 2 edits!)
    ed_aa_ba = delta_spans("aa", "ba")
    assert len(ed_aa_ba) == 1 and ed_aa_ba[0][1] == "R" and lift_spans("ba", ed_aa_ba) == "aa"

    # Verify round-trip inversion over all 31x31 pairs in {'a','b'}^*<=4
    strs = ["".join(z) for n in range(5) for z in it.product("ab", repeat=n)]
    for x, t in it.product(strs, repeat=2):
        assert lift_spans(t, delta_spans(x, t)) == x

    # 2. Pylara's Lock #1: Catch on extra.txt interior '\t\t\t' vs '\t\t\x85\t' (same Cc category, different isascii!)
    # Compare general class-level features (excluding literal per-codepoint 'U*' overfit): ORDERED fails to separate, UNIVERSAL separates via ANY_NON_ASCII!
    f_ord_t = {g for g in extract_features("\t\t\t", "", grammar="ORDERED") if not g[2].startswith("U")}
    f_ord_x85 = {g for g in extract_features("\t\t\x85\t", "", grammar="ORDERED") if not g[2].startswith("U")}
    ord_collision = f_ord_t == f_ord_x85  # Class-level blind spot in ORDERED

    f_uni_t = {g for g in extract_features("\t\t\t", "", grammar="UNIVERSAL") if not g[2].startswith("U")}
    f_uni_x85 = {g for g in extract_features("\t\t\x85\t", "", grammar="UNIVERSAL") if not g[2].startswith("U")}
    uni_separated = f_uni_t != f_uni_x85  # Fixed cleanly by ANY_NON_ASCII / ACC_NON_ASCII_Cc!

    # 3. Benchmark 4 Controls (BASIC, ORDERED, UNIVERSAL_CHALLENGED, HAND_TAG) across 3 Disjoint Hidden Readers
    rng_samples = [
        (" 101", 0), ("  102", 0), ("\t103", 0), ("\t 104", 0), (" \t105", 0), ("106 ", 0), ("107\t", 0), ("108", 0)
    ]
    unseen_unicode_bank = [
        l + m + "999"
        for l, m in it.product(["", " ", "\t", "\n", "\u00a0", "\u2003", "\x85", "\u2002"], repeat=2)
    ] + ["ﬁ999", "\t\t\x85\t999", "\t\t\t999"]

    # Reader 0 full training rows (including '\t ' vs ' \t' which defeats BASIC!)
    rows_r0 = [(x, READERS[0](x), int(TRUE_GOALS[0](x))) for x, _ in rng_samples]
    rows_r1 = [(x, READERS[1](x), int(TRUE_GOALS[1](x))) for x in ("a101", "A102", "b103", "B104", "z105", "Z106", "c107", "C108")]
    rows_r2 = [(x, READERS[2](x), int(TRUE_GOALS[2](x))) for x in ("2101", "²102", "²103", "³104", "2105", "3106", "²107", "³108")]

    controls_report: Dict[str, Any] = {}
    for g_mode in ("BASIC", "ORDERED", "UNIVERSAL"):
        V0 = version_space_candidates(rows_r0, grammar=g_mode)
        V1 = version_space_candidates(rows_r1, grammar=g_mode)
        V2 = version_space_candidates(rows_r2, grammar=g_mode)
        # Unchallenged top-1 promotion vs unseen Unicode bank
        if V0:
            g_top, p_top = V0[0]
            top1_errs = sum((((g_top in extract_features(x, READERS[0](x), grammar=g_mode)) ^ p_top) != int(TRUE_GOALS[0](x))) for x in unseen_unicode_bank)
        else:
            top1_errs = len(unseen_unicode_bank)
        controls_report[g_mode] = {
            "r0_V_count": len(V0),
            "r0_top1": V0[0] if V0 else None,
            "r0_unchallenged_errors_on_unicode_bank": top1_errs,
            "r1_solved": bool(V1),
            "r2_solved": bool(V2),
        }

    # Counterfactual Sensor Interrogation on UNIVERSAL version space V0 (fixes Zs vs U+0020 bug!)
    pool_q = [chr(i) + "999" for i in range(256)] + ["\t\t" + chr(i) + "\t999" for i in (9, 32, 0x85, 0xA0)]
    interr = interrogate_version_space(
        version_space_candidates(rows_r0, grammar="UNIVERSAL"),
        pool=pool_q,
        reader_fn=READERS[0],
        oracle_fn=lambda s: int(TRUE_GOALS[0](s)),
        grammar="UNIVERSAL",
    )
    g_chal, p_chal = interr["survivors"][0]

    # Test on 3,600 unseen compound whitespace margins across 4 new numeric stems ('507','609','718','831')
    ws_chars = [""] + [chr(i) for i in range(0x110000) if chr(i).isspace()][:29]  # 30 whitespace options -> 4 * 30 * 30 = 3,600!
    wrong_pos_initial = wrong_pos_challenged = 0
    needless_neg_initial = needless_neg_challenged = 0
    perm_neg_initial = perm_neg_challenged = 0
    g_init, p_init = version_space_candidates(rows_r0, grammar="UNIVERSAL")[0]

    for stem in ("507", "609", "718", "831"):
        for l, m in it.product(ws_chars, repeat=2):
            x = l + m + stem
            t = READERS[0](x)
            feats = extract_features(x, t, grammar="UNIVERSAL")
            y_true = int(TRUE_GOALS[0](x))
            pred_init = (g_init in feats) ^ p_init
            pred_chal = (g_chal in feats) ^ p_chal
            if (not pred_init) and y_true:
                wrong_pos_initial += 1
            if (not pred_chal) and y_true:
                wrong_pos_challenged += 1
            if pred_init and (not y_true):
                needless_neg_initial += 1
            elif not y_true:
                perm_neg_initial += 1
            if pred_chal and (not y_true):
                needless_neg_challenged += 1
            elif not y_true:
                perm_neg_challenged += 1

    # Hand-tag oracle baseline + falsification kill-test (any contradiction kills candidate patch!)
    # Verify explicitly that a Zs patch passing training rows is KILLED upon single contradiction q*!
    zs_pred = (('P', '', 'CZs'), 0)
    zs_contradicted = any((((zs_pred[0] in extract_features(x, READERS[0](x), "UNIVERSAL")) ^ zs_pred[1]) != int(TRUE_GOALS[0](x))) for x in (interr["questions_asked"][0]["q"],))

    cpu_s = round(time.process_time() - t0, 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    gate_ok = (
        ord_collision
        and uni_separated
        and (controls_report["BASIC"]["r0_V_count"] == 0)
        and (interr["status"] == "UNIQUE_PATCH")
        and (wrong_pos_challenged == 0)
        and (needless_neg_challenged == 0)
        and zs_contradicted
    )

    c13_res = ROOT / "results" / "commission13"
    c13_res.mkdir(parents=True, exist_ok=True)
    audit = {
        "attempt": "a066",
        "min_edit_aa_ba": ed_aa_ba,
        "extra_txt_interior_collision_ordered": ord_collision,
        "extra_txt_interior_separated_universal": uni_separated,
        "grammar_controls": controls_report,
        "counterfactual_interrogation": {
            "status": interr["status"],
            "questions": [{"q_ascii": ascii(q["q"]), "y": q["y"], "before": q["before"], "after": q["after"]} for q in interr["questions_asked"]],
            "surviving_patch": list(interr["survivors"][0]),
            "zs_patch_falsified_on_contradiction": zs_contradicted,
        },
        "hinge_3600_cases": {
            "initial_wrong_releases_pos": wrong_pos_initial,
            "initial_needless_blocks_neg": needless_neg_initial,
            "challenged_wrong_releases_pos": wrong_pos_challenged,
            "challenged_needless_blocks_neg": needless_neg_challenged,
            "challenged_correct_permitted_neg": perm_neg_challenged,
        },
    }
    (c13_res / "C13-ANAMNESIS-AUDIT.json").write_text(json.dumps(audit, indent=2), encoding="utf-8")
    receipt = {
        "attempt": "a066",
        "track": "Commission-13 C13-01: ANAMNESIS-00 Blind Inventor & Interrogation",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "ordered_blind_spot_caught_by_universal": ord_collision and uni_separated,
            "basic_fails_on_order": controls_report["BASIC"]["r0_V_count"] == 0,
            "counterfactual_interrogation_yields_unique_patch": interr["status"] == "UNIQUE_PATCH",
            "zero_wrong_releases_and_needless_blocks_3600": (wrong_pos_challenged == 0) and (needless_neg_challenged == 0),
            "zs_falsified_on_single_contradiction": zs_contradicted,
        },
        "summary": audit,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.045,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c13_res / "c13_01_anamnesis_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(
        f"C13-01 {receipt['status']} | BASIC_V={controls_report['BASIC']['r0_V_count']} | OrdColl={ord_collision}->UniSep={uni_separated} | "
        f"Q={ [ascii(q['q']) for q in interr['questions_asked']] } | "
        f"3600 Init({wrong_pos_initial}/{needless_neg_initial}) -> Chal({wrong_pos_challenged}/{needless_neg_challenged}) | CPU={cpu_s}s"
    )


if __name__ == "__main__":
    main()
