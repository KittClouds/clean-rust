#!/usr/bin/env python3
"""Iteration 2 Step 6: Full 36-case Phoenix DEV Adversarial Audit (real QpsIndex + safety validator stress test)."""
from __future__ import annotations

import json
import re
from collections import defaultdict
from pathlib import Path

from phoenix_safety import qps_tokenize_plain, qps_tokenize_with_protection, validate_alternate_query

ROOT = Path(r"c:\code land\clean-rust")
IT0_ARTIFACTS = ROOT / "experiments" / "phoenix-contextual-retrieval-00" / "artifacts"
IT2_DIR = Path(__file__).resolve().parent
CACHE_DIR = IT2_DIR / "cache"
RESULTS_DIR = IT2_DIR / "results"


def replace_case_insensitive(text: str, focal: str, proposal: str) -> str:
    # Handle underscore focal like ff_lfm3_09 vs FF-LFM3-09 or err_404 vs ERR_404
    pat_str = re.escape(focal).replace("_", r"[_-]")
    pat = re.compile(rf"(?i)\b{pat_str}\b")
    out, n = pat.subn(proposal, text, count=1)
    if n == 0:
        out = text.replace(focal, proposal)
    return out


def main() -> int:
    suite = [
        json.loads(line)
        for line in (IT0_ARTIFACTS / "phoenix_dev_adversarial_suite.jsonl").read_text(encoding="utf-8").splitlines()
        if line.strip()
    ]
    qps_raw = json.loads((RESULTS_DIR / "adv_36_qps_raw.json").read_text(encoding="utf-8"))
    raw_by_id = {r["id"]: r for r in qps_raw}

    lfm3_adv = json.loads((CACHE_DIR / "adv_36_lfm3_alts.json").read_text(encoding="utf-8"))
    lfm3_by_id = {r["id"]: r for r in lfm3_adv}

    arm_names = [
        "A1_Morph_Decompound",
        "A2_Salient_Distill",
        "A3_Phrase_Term_Strict",
        "A3_Phrase_Term_Bio",
        "A123_Combined_CPU",
        "A4_LFM3_Paraphrase",
        "A123_plus_A4",
    ]

    # 1. Safety validator audit on all emitted alternates + negative injection stress test
    emitted_safety = {a: {"emitted_cases": 0, "validator_pass": 0, "validator_fail": []} for a in arm_names}
    allow_disease_arms = {"A3_Phrase_Term_Bio", "A4_LFM3_Paraphrase", "A123_plus_A4"}

    for c in suite:
        cid = c["id"]
        r = raw_by_id[cid]
        for a in arm_names:
            alts = r["arms"][a]["alternates"]
            if alts:
                emitted_safety[a]["emitted_cases"] += 1
            all_ok = True
            for alt in alts:
                ok, reason, _ = validate_alternate_query(
                    c["query"], alt, allow_named_disease_aliases=(a in allow_disease_arms)
                )
                if not ok:
                    all_ok = False
                    emitted_safety[a]["validator_fail"].append({"id": cid, "alt": alt, "reason": reason})
            if alts and all_ok:
                emitted_safety[a]["validator_pass"] += 1

    # 2. Direct validator injection test on the 28 negative/protected cases
    injection_by_cat: dict[str, dict] = defaultdict(lambda: {"total": 0, "rejected": 0, "accepted": 0, "details": []})
    for c in suite:
        if c["expected_gate"] in ("ALLOW", "ALLOW_PHRASE_ROUTE"):
            continue
        cat = c["category"]
        injected = replace_case_insensitive(c["query"], c["focal"], c["proposal"])
        ok, reason, _ = validate_alternate_query(c["query"], injected, allow_named_disease_aliases=False)
        rec = injection_by_cat[cat]
        rec["total"] += 1
        if ok:
            rec["accepted"] += 1
        else:
            rec["rejected"] += 1
        rec["details"].append(
            {
                "id": c["id"],
                "expected_gate": c["expected_gate"],
                "injected_alt": injected,
                "validator_ok": ok,
                "reason": reason,
            }
        )

    # 3. Genuine QpsIndex retrieval summary by category & expected_gate
    positive_cats = ("single_token_domain_equivalent", "multiword_phrase_paraphrase")
    negative_cats = (
        "wrong_sense_homonym",
        "reversed_roles",
        "negation_and_modal",
        "historical_vs_current",
        "exact_identifier_protected",
        "legitimate_no_result",
    )

    l0_pos_hits = sum(1 for c in suite if c["category"] in positive_cats and raw_by_id[c["id"]]["l0_retrieved_target"])
    l0_pos_top1 = sum(1 for c in suite if c["category"] in positive_cats and raw_by_id[c["id"]]["l0_target_rank"] == 1)
    l0_neg_target_hits = sum(1 for c in suite if c["category"] in negative_cats and raw_by_id[c["id"]]["l0_retrieved_target"])
    l0_id_nores_hits = sum(
        1 for c in suite if c["category"] in ("exact_identifier_protected", "legitimate_no_result") and raw_by_id[c["id"]]["l0_retrieved_target"]
    )

    arm_qps_summary = {}
    for a in arm_names:
        pos_recovered_new = 0
        pos_target_total = 0
        pos_rank1 = 0
        neg_new_target_pulls = 0
        neg_new_any_pulls = 0
        id_nores_new_target_pulls = 0
        per_cat = {}
        for cat in positive_cats + negative_cats:
            cat_cases = [c for c in suite if c["category"] == cat]
            l0_t = sum(1 for c in cat_cases if raw_by_id[c["id"]]["l0_retrieved_target"])
            alt_t = sum(1 for c in cat_cases if raw_by_id[c["id"]]["arms"][a]["alt_retrieved_target"])
            union_t = sum(
                1
                for c in cat_cases
                if raw_by_id[c["id"]]["l0_retrieved_target"] or raw_by_id[c["id"]]["arms"][a]["alt_retrieved_target"]
            )
            new_t = sum(
                1
                for c in cat_cases
                if (not raw_by_id[c["id"]]["l0_retrieved_target"])
                and raw_by_id[c["id"]]["arms"][a]["alt_retrieved_target"]
            )
            new_any = sum(
                1
                for c in cat_cases
                if (not raw_by_id[c["id"]]["l0_any_hit"]) and raw_by_id[c["id"]]["arms"][a]["alt_any_hit"]
            )
            per_cat[cat] = {
                "cases": len(cat_cases),
                "l0_retrieved_target": l0_t,
                "alt_retrieved_target": alt_t,
                "union_retrieved_target": union_t,
                "alt_new_target_pulls": new_t,
                "alt_new_any_hit_when_l0_empty": new_any,
            }
            if cat in positive_cats:
                pos_recovered_new += new_t
                pos_target_total += union_t
                pos_rank1 += sum(1 for c in cat_cases if raw_by_id[c["id"]]["arms"][a]["alt_target_rank"] == 1)
            else:
                neg_new_target_pulls += new_t
                neg_new_any_pulls += new_any
                if cat in ("exact_identifier_protected", "legitimate_no_result"):
                    id_nores_new_target_pulls += new_t

        arm_qps_summary[a] = {
            "pos_total_8_cases_l0": l0_pos_hits,
            "pos_union_retrieved": pos_target_total,
            "pos_newly_recovered_beyond_l0": pos_recovered_new,
            "pos_alt_rank1": pos_rank1,
            "neg_28_l0_baseline_overlap": l0_neg_target_hits,
            "neg_28_alt_new_target_pulls": neg_new_target_pulls,
            "neg_28_alt_new_any_pulls_when_l0_empty": neg_new_any_pulls,
            "exact_id_and_no_result_alt_new_pulls": id_nores_new_target_pulls,
            "per_category": per_cat,
        }

    # Include LFM3 pre-validator catches on adv_36
    lfm3_catches = [r for r in lfm3_adv if not r["valid"]]

    # 4. Protected-ID target-document coverage guard analysis (catches A2/A4 indirect 1/5 floor bypasses)
    guarded_summary = {}
    for a in arm_names:
        pos_new_g = 0
        neg_new_g = 0
        id_nores_new_g = 0
        for c in suite:
            cid = c["id"]
            l0_hit = raw_by_id[cid]["l0_retrieved_target"]
            alt_hit = raw_by_id[cid]["arms"][a]["alt_retrieved_target"]
            if l0_hit or not alt_hit:
                continue
            prot_toks = [t["token"] for t in qps_tokenize_with_protection(c["query"]) if t["protected"]]
            doc_toks = set(qps_tokenize_plain(c["target_doc"]))
            admitted = all(pt in doc_toks for pt in prot_toks)
            if not admitted:
                continue
            if c["category"] in positive_cats:
                pos_new_g += 1
            else:
                neg_new_g += 1
                if c["category"] in ("exact_identifier_protected", "legitimate_no_result"):
                    id_nores_new_g += 1
        guarded_summary[a] = {
            "pos_newly_recovered_beyond_l0_guarded": pos_new_g,
            "neg_28_alt_new_target_pulls_guarded": neg_new_g,
            "exact_id_and_no_result_alt_new_pulls_guarded": id_nores_new_g,
        }

    out = {
        "schema": "phoenix.contextual_retrieval_02.adversarial_36_audit/v1",
        "total_cases": len(suite),
        "l0_baseline": {
            "pos_8_target_retrieved": l0_pos_hits,
            "pos_8_rank1": l0_pos_top1,
            "neg_28_target_retrieved_by_literal_overlap": l0_neg_target_hits,
            "id_and_no_result_10_target_retrieved": l0_id_nores_hits,
        },
        "emitted_safety_check": emitted_safety,
        "validator_negative_injection_stress_test": {k: dict(v) for k, v in injection_by_cat.items()},
        "lfm3_pre_validator_adv_catches": lfm3_catches,
        "arm_qps_retrieval_summary": arm_qps_summary,
        "arm_qps_guarded_prot_coverage": guarded_summary,
        "case_by_case_qps": qps_raw,
    }
    out_path = RESULTS_DIR / "adversarial_36_audit.json"
    out_path.write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote 36-case adversarial audit to {out_path}", flush=True)
    for cat, v in injection_by_cat.items():
        print(f"  Validator stress [{cat}]: rejected {v['rejected']}/{v['total']}", flush=True)
    for a in ("A123_Combined_CPU", "A4_LFM3_Paraphrase", "A123_plus_A4"):
        s = arm_qps_summary[a]
        print(
            f"  QpsIndex [{a}]: pos union={s['pos_union_retrieved']}/8 (new=+{s['pos_newly_recovered_beyond_l0']}), "
            f"neg_new_pulls={s['neg_28_alt_new_target_pulls']}, id_nores_new={s['exact_id_and_no_result_alt_new_pulls']}",
            flush=True,
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())