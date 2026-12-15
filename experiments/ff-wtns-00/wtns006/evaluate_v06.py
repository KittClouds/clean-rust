"""WTNS-006: Matched-Menu Ablation Evaluator, Verifier Boundary Check, & Blind Review Packet Generator.

Evaluates 5 arms on strictly separated DEVELOPMENT slices:
  - Slice 1A: `wtns005_primary_matched` (6 newly opened WTNS-005 families, matched-spend menu)
  - Slice 1B: `wtns005_primary_full`    (6 newly opened WTNS-005 families, full-budget menu)
  - Slice 2:  `wtns003_full`            (5 earlier opened WTNS-003 families, full-budget menu)
  - Slice 3:  `wtns004_full`            (4 earlier opened WTNS-004 families, full-budget menu)
  - Slice 4:  `wtns005_oracle_diag`     (Oracle-menu diagnostic on all 15/15 WTNS-005 claims;
                                         supplies reference spans WITHOUT answer labels or roles;
                                         strictly separate from normal-input qualification)
"""
from __future__ import annotations

from collections import Counter
import json
import math
from pathlib import Path
from statistics import median
import subprocess
import sys
from tempfile import TemporaryDirectory
from time import perf_counter_ns
import tracemalloc
from zipfile import ZipFile

ROOT_WTNS005_QUAL = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns005-qualification")
ROOT_WTNS006 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns006")
sys.path.insert(0, str(ROOT_WTNS005_QUAL))
sys.path.insert(0, str(ROOT_WTNS006))

from contract import CANDIDATE, MAX_TOKENS, arm_manifests, cases_from, covers, digest, load, sources_for  # noqa: E402
from proposer_v06 import (  # noqa: E402
    ADVERSE_ROLES, TYPED_ROLES, count_tokens, run_arm, make_span,
)

ARMS_V06 = (
    "frozen_lexical",
    "whole_region_echo",
    "selection_plus_bundles",
    "obligation_ranked_k8",
    "obligation_inventory_bundles",
)
TIMING_REPEATS = 9
FROZEN_VERIFIER_EXE = Path(r"D:\wtns005\v01-freeze\wtns-verify-hardened.exe")


def load_frozen_wtns005(temp_dir: Path):
    arm_manifests()
    with ZipFile(CANDIDATE / "source.zip") as zf:
        for name in ("incumbent_propose.py", "evidence_menu.py"):
            (temp_dir / name).write_bytes(zf.read(name))
    sys.path.insert(0, str(temp_dir))
    import importlib
    return importlib.import_module("incumbent_propose"), importlib.import_module("evidence_menu")


def union_byte_length(intervals: list[tuple[int, int]]) -> int:
    if not intervals:
        return 0
    ordered = sorted(intervals)
    total = 0
    cur_lo, cur_hi = ordered[0]
    for lo, hi in ordered[1:]:
        if lo <= cur_hi:
            cur_hi = max(cur_hi, hi)
        else:
            total += cur_hi - cur_lo
            cur_lo, cur_hi = lo, hi
    total += cur_hi - cur_lo
    return total


def overlap_len(a1: int, b1: int, a2: int, b2: int) -> int:
    return max(0, min(b1, b2) - max(a1, a2))


def byte_union_intersection_len(iv_a: list[tuple[int, int]], iv_b: list[tuple[int, int]]) -> int:
    """Exact byte length of the intersection between two unions of intervals."""
    def merge(ivs):
        if not ivs:
            return []
        s = sorted(ivs)
        out = [s[0]]
        for lo, hi in s[1:]:
            if lo <= out[-1][1]:
                out[-1] = (out[-1][0], max(out[-1][1], hi))
            else:
                out.append((lo, hi))
        return out
    ma, mb = merge(iv_a), merge(iv_b)
    inter = 0
    for a0, a1 in ma:
        for b0, b1 in mb:
            inter += overlap_len(a0, a1, b0, b1)
    return inter


def build_oracle_unlabeled_menu(case: dict, raw: dict[str, bytes], ref_record: dict, menu_mod, incumbent_mod) -> list[dict]:
    """Construct an UNLABELED oracle-menu diagnostic from reference spans (NO answer labels, NO roles!).

    Supplies only raw byte spans + auto-detected enclosing Markdown heading context from the document,
    recomputing scores/facets/roles strictly from text via the frozen menu & lexical functions.
    """
    rows = []
    q_terms = incumbent_mod.terms(case["question"])
    s_terms = incumbent_mod.terms(case["subject"])
    for side in ("before", "after"):
        doc_blocks = menu_mod.blocks(raw[side])
        side_refs = sorted([e for e in ref_record["excerpts"] if e["side"] == side], key=lambda x: x["start"])
        for ex in side_refs:
            lo, hi = ex["start"], ex["end"]
            body_text = " ".join(raw[side][lo:hi].decode("utf-8").split())
            # Find enclosing headings preceding lo without peeking at any reference labels
            enclosing_headings = []
            for blk in doc_blocks:
                if blk.start >= lo:
                    enclosing_headings = [h for h in blk.headings if h[2] <= lo]
                    break
            heading_str = " / ".join(h[3] for h in enclosing_headings if h[0] <= 6)
            ctx_spans = [make_span(case[side], raw[side], h[1], h[2]) for h in enclosing_headings if h[2] <= lo]
            role = incumbent_mod.lexical_role(body_text, "prose")
            hits = incumbent_mod.terms(body_text)
            head_hits = q_terms & incumbent_mod.terms(heading_str)
            score = 4 * len(q_terms & hits) + 2 * len(head_hits) + len(s_terms & hits)
            if role in {"adverse", "requirement", "contradiction"}:
                score += 3 if score else 1
            focus = sorted((q_terms & hits) | head_hits, key=lambda t: (-len(t), t))[:3]
            cost = count_tokens(body_text) + sum(count_tokens(raw[side][c["byte_start"]:c["byte_end"]].decode("utf-8")) for c in ctx_spans)
            rows.append({
                "text": body_text,
                "side": side,
                "heading": heading_str,
                "presentation": "prose",
                "role": role,
                "score": score,
                "facet": " ".join(focus) or (heading_str[:80] if heading_str else "documentary scope"),
                "evidence": make_span(case[side], raw[side], lo, hi),
                "context": ctx_spans,
                "cost": cost,
                "cues": [],
            })
    return rows


def normalize_wtns003_004_ref_record(case: dict, raw: dict[str, bytes]) -> dict:
    """Adapt WTNS-003 / WTNS-004 reference schemas into the unified scoring record."""
    excerpts = [
        {
            "id": r["id"],
            "side": r["side"],
            "start": r["start"],
            "end": r["end"],
            "sha256": r["sha256"],
            "adverse": bool(r["adverse"]),
        }
        for r in case["references"]
    ]
    # Reconstruct exact conflict pairs from wtns005/evaluate.py!
    conflict_pairs = []
    if case["id"] == "cache-failover-control":
        conflict_pairs = [[["platform-enable"], ["reliability-disable"]]]
    elif case["id"] == "desktop-build-targets":
        # e3 contains both G: instruction and D: command inside the same reference excerpt!
        conflict_pairs = [[["e3"], ["e3"]]]

    # One claim per reference excerpt (standard WTNS-003/004 mapping)
    claims = [
        {
            "id": f"{case['id']}-{r['id']}",
            "excerpt_ids": [r["id"]],
            "adverse": bool(r["adverse"]),
            "polarity": "adverse" if r["adverse"] else "affirmed",
        }
        for r in case["references"]
    ]
    return {
        "excerpts": excerpts,
        "witness_sets": [[r["id"] for r in case["references"]]],
        "conflict_pairs": conflict_pairs,
        "claims": claims,
    }


def verify_with_frozen_rust_verifier(case: dict, packet_root: Path, arm_out: dict) -> dict:
    """Invoke the UNCHANGED frozen `wtns-verify-hardened.exe` to verify State 3 boundaries."""
    with TemporaryDirectory(prefix="wtns006-verify-") as tmp:
        req_path = Path(tmp) / "request.json"
        # Resolve paths relative to packet_root by symlinking/copying or passing absolute?
        # wtns-verify-hardened resolves before/after paths relative to request.json's directory!
        # Copy the two pinned source files into tmp with matching filenames so path confinement passes.
        req_before_name = "before.md"
        req_after_name = "after.md"
        (Path(tmp) / req_before_name).write_bytes((packet_root / case["before"]["path"]).read_bytes())
        (Path(tmp) / req_after_name).write_bytes((packet_root / case["after"]["path"]).read_bytes())

        verifier_proposals = [p["verifier_proposal"] for p in arm_out["proposals"]]
        req_payload = {
            "question": case["question"],
            "subject": case["subject"],
            "jurisdiction": case.get("jurisdiction", "development"),
            "scope": case["scope"],
            "as_of": None,
            "before": {**case["before"], "path": req_before_name},
            "after": {**case["after"], "path": req_after_name},
            "structured": False,
            "proposals": verifier_proposals,
            "authority": [],
        }
        req_path.write_text(json.dumps(req_payload, indent=2, ensure_ascii=False), encoding="utf-8")
        proc = subprocess.run(
            [str(FROZEN_VERIFIER_EXE), "verify", str(req_path)],
            capture_output=True,
            text=True,
            check=False,
        )
        if proc.returncode != 0:
            raise RuntimeError(f"frozen verifier failed on {case['id']}: {proc.stderr}\n{proc.stdout}")
        res = json.loads(proc.stdout)
        rejected = res.get("rejected_proposals", [])
        proposed = res.get("proposals", [])
        doc_findings = res.get("documentary", [])
        gov = res.get("governing", {})

        all_state3 = all(item.get("semantic_status") == "proposed" for item in proposed)
        zero_state4 = all(f.get("outcome") == "unresolved" for f in doc_findings)
        zero_state5 = gov.get("status") != "governing" and gov.get("outcome") != "governing"
        return {
            "verifier_exit_code": proc.returncode,
            "accepted_proposals": len(proposed),
            "rejected_proposals": len(rejected),
            "all_proposals_state3_proposed": all_state3,
            "zero_state4_documentary_promotions": zero_state4,
            "zero_state5_governing_promotions": zero_state5,
        }


def score_case_arm(
    case: dict,
    raw: dict[str, bytes],
    ref_record: dict,
    menu_rows: list[dict],
    arm_out: dict,
) -> dict:
    """Compute strict raw-byte, typed-role, tightness/IoU, and cost metrics for one case & arm."""
    excerpts = ref_record["excerpts"]
    ex_by_id = {e["id"]: e for e in excerpts}
    adverse_ids = {e["id"] for e in excerpts if e["adverse"]}

    # 1. Verify EVERY constituent span in every proposal bundle against raw pinned bytes!
    cited_all_iv: dict[str, list[tuple[int, int]]] = {"before": [], "after": []}
    cited_typed_adverse_iv: dict[str, list[tuple[int, int]]] = {"before": [], "after": []}
    cited_typed_conflict_iv: dict[str, list[tuple[int, int]]] = {"before": [], "after": []}
    non_header_spans = []
    emitted_evidence_tokens = 0
    verified_span_count = 0

    for prop in arm_out["proposals"]:
        side = prop["side"]
        is_conflict_prop = prop["role"] == "contradiction"
        for item in prop["evidence_bundle"]:
            sp = item["span"]
            t_role = item["typed_role"]
            assert t_role in TYPED_ROLES, f"invalid typed role: {t_role}"
            # Identify side from source pin
            sp_side = next(
                s for s in ("before", "after")
                if sp["source_id"] == case[s]["source_id"]
                and sp["version_id"] == case[s]["version_id"]
                and sp["source_sha256"] == case[s]["sha256"]
            )
            lo, hi = sp["byte_start"], sp["byte_end"]
            assert 0 <= lo < hi <= len(raw[sp_side]), "span bounds out of range"
            chunk = raw[sp_side][lo:hi]
            assert digest(chunk) == sp["span_sha256"], "span sha256 mismatch"
            text = chunk.decode("utf-8", errors="strict")
            verified_span_count += 1
            emitted_evidence_tokens += count_tokens(text)

            cited_all_iv[sp_side].append((lo, hi))
            if t_role in ADVERSE_ROLES:
                cited_typed_adverse_iv[sp_side].append((lo, hi))
            if t_role == "contradicting_claim" or (is_conflict_prop and t_role != "structural_header"):
                cited_typed_conflict_iv[sp_side].append((lo, hi))
            if t_role != "structural_header":
                non_header_spans.append((sp_side, lo, hi, t_role))

    # Menu admission baseline (primary + context)
    menu_iv: dict[str, list[tuple[int, int]]] = {"before": [], "after": []}
    for r in menu_rows:
        s = r["side"]
        menu_iv[s].append((r["evidence"]["byte_start"], r["evidence"]["byte_end"]))
        for c in r.get("context", []):
            menu_iv[s].append((c["byte_start"], c["byte_end"]))

    menu_covered = {
        e["id"] for e in excerpts
        if covers(raw[e["side"]], menu_iv[e["side"]], e["start"], e["end"])
    }
    raw_cited = {
        e["id"] for e in excerpts
        if covers(raw[e["side"]], cited_all_iv[e["side"]], e["start"], e["end"])
    }

    # Typed-role matched adverse coverage:
    # An adverse excerpt earns typed-role credit ONLY if:
    #   (a) all its non-whitespace bytes are covered in `raw_cited`, AND
    #   (b) at least one span explicitly typed in ADVERSE_ROLES (`adverse_qualifier`,
    #       `scope_limit`, `temporal_bound`, `contradicting_claim`) covers >= 25% of its bytes
    #       (so dumping a caveat passively inside a broad `support` blob earns 0!).
    typed_adverse_cited = set()
    for eid in adverse_ids & raw_cited:
        ex = ex_by_id[eid]
        adv_ov = byte_union_intersection_len(cited_typed_adverse_iv[ex["side"]], [(ex["start"], ex["end"])])
        if adv_ov / max(1, ex["end"] - ex["start"]) >= 0.25:
            typed_adverse_cited.add(eid)

    # Typed-role matched non-adverse excerpts: any raw_cited non-adverse excerpt
    typed_complete_cited = (raw_cited - adverse_ids) | typed_adverse_cited

    # Witness-set coverage
    witness_sets = [set(ws) for ws in ref_record["witness_sets"]]
    menu_witness_complete = any(ws <= menu_covered for ws in witness_sets)
    raw_witness_complete = any(ws <= raw_cited for ws in witness_sets)
    typed_witness_complete = any(ws <= typed_complete_cited for ws in witness_sets)

    # Conflict pair coverage (unconditional & admission-conditioned, raw & typed!)
    conflict_pairs = ref_record["conflict_pairs"]
    conflict_admitted = 0
    conflict_raw_cited = 0
    conflict_typed_cited = 0
    for side_a_ids, side_b_ids in conflict_pairs:
        pair_set = set(side_a_ids) | set(side_b_ids)
        if pair_set <= menu_covered:
            conflict_admitted += 1
        if pair_set <= raw_cited:
            conflict_raw_cited += 1
            # Typed conflict check: BOTH sides must have explicit contradicting_claim typed spans!
            a_typed = any(
                byte_union_intersection_len(
                    cited_typed_conflict_iv[ex_by_id[eid]["side"]],
                    [(ex_by_id[eid]["start"], ex_by_id[eid]["end"])],
                ) >= 20
                for eid in side_a_ids
            )
            b_typed = any(
                byte_union_intersection_len(
                    cited_typed_conflict_iv[ex_by_id[eid]["side"]],
                    [(ex_by_id[eid]["start"], ex_by_id[eid]["end"])],
                ) >= 20
                for eid in side_b_ids
            )
            if a_typed and b_typed:
                conflict_typed_cited += 1

    # Claim-level complete coverage (raw & typed)
    claims_total = len(ref_record["claims"])
    claims_menu_admitted = 0
    claims_raw_cited = 0
    claims_typed_cited = 0
    for cl in ref_record["claims"]:
        req = set(cl["excerpt_ids"])
        if req <= menu_covered:
            claims_menu_admitted += 1
        if req <= raw_cited:
            claims_raw_cited += 1
        if req <= typed_complete_cited:
            claims_typed_cited += 1

    # Citation precision, span tightness, and token-level IoU!
    gold_all_iv = {"before": [], "after": []}
    gold_covered_iv = {"before": [], "after": []}
    for e in excerpts:
        gold_all_iv[e["side"]].append((e["start"], e["end"]))
        if e["id"] in raw_cited:
            gold_covered_iv[e["side"]].append((e["start"], e["end"]))

    total_cited_unique_bytes = sum(union_byte_length(cited_all_iv[s]) for s in ("before", "after"))
    total_gold_all_bytes = sum(union_byte_length(gold_all_iv[s]) for s in ("before", "after"))
    total_gold_covered_bytes = sum(union_byte_length(gold_covered_iv[s]) for s in ("before", "after"))
    inter_all_bytes = sum(byte_union_intersection_len(cited_all_iv[s], gold_all_iv[s]) for s in ("before", "after"))
    union_all_bytes = total_cited_unique_bytes + total_gold_all_bytes - inter_all_bytes
    extraneous_bytes = max(0, total_cited_unique_bytes - inter_all_bytes)

    spans_overlapping_ref = sum(
        1 for s, lo, hi, _ in non_header_spans
        if any(overlap_len(lo, hi, e["start"], e["end"]) > 0 for e in excerpts if e["side"] == s)
    )

    return {
        "counts": {
            "cases": 1,
            "excerpts_total": len(excerpts),
            "excerpts_menu_admitted": len(menu_covered),
            "excerpts_raw_cited": len(raw_cited),
            "excerpts_typed_cited": len(typed_complete_cited),
            "adverse_total": len(adverse_ids),
            "adverse_menu_admitted": len(adverse_ids & menu_covered),
            "adverse_raw_cited": len(adverse_ids & raw_cited),
            "adverse_typed_cited": len(typed_adverse_cited),
            "witness_menu_complete": int(menu_witness_complete),
            "witness_raw_cited": int(raw_witness_complete),
            "witness_typed_cited": int(typed_witness_complete),
            "conflict_total": len(conflict_pairs),
            "conflict_menu_admitted": conflict_admitted,
            "conflict_raw_cited": conflict_raw_cited,
            "conflict_typed_cited": conflict_typed_cited,
            "claims_total": claims_total,
            "claims_menu_admitted": claims_menu_admitted,
            "claims_raw_cited": claims_raw_cited,
            "claims_typed_cited": claims_typed_cited,
            "emitted_proposals": len(arm_out["proposals"]),
            "verified_spans": verified_span_count,
            "emitted_evidence_tokens": emitted_evidence_tokens,
            "cited_unique_bytes": total_cited_unique_bytes,
            "gold_all_bytes": total_gold_all_bytes,
            "gold_covered_bytes": total_gold_covered_bytes,
            "intersection_bytes": inter_all_bytes,
            "union_bytes": union_all_bytes,
            "extraneous_bytes": extraneous_bytes,
            "non_header_spans": len(non_header_spans),
            "spans_overlapping_ref": spans_overlapping_ref,
        },
        "raw_cited_ids": sorted(raw_cited),
        "typed_cited_ids": sorted(typed_complete_cited),
        "typed_adverse_ids": sorted(typed_adverse_cited),
    }


def aggregate_slice(case_scores: dict[str, dict], timings_ms: list[float], peak_bytes: int) -> dict:
    sums = Counter()
    for sc in case_scores.values():
        sums.update(sc["counts"])
    timings_sorted = sorted(timings_ms)
    med_ms = median(timings_sorted) if timings_sorted else 0.0
    p95_ms = timings_sorted[math.ceil(len(timings_sorted) * 0.95) - 1] if timings_sorted else 0.0

    cited_b = sums["cited_unique_bytes"]
    inter_b = sums["intersection_bytes"]
    union_b = sums["union_bytes"]
    gold_cov_b = sums["gold_covered_bytes"]
    ext_b = sums["extraneous_bytes"]
    nh_spans = sums["non_header_spans"]
    ov_spans = sums["spans_overlapping_ref"]

    return {
        **dict(sums),
        "span_iou": round(inter_b / max(1, union_b), 4),
        "byte_precision": round(inter_b / max(1, cited_b), 4),
        "extraneous_byte_rate": round(ext_b / max(1, cited_b), 4),
        "span_tightness_vs_covered_gold": round(cited_b / max(1, gold_cov_b), 2) if gold_cov_b > 0 else None,
        "non_header_span_precision": round(ov_spans / max(1, nh_spans), 4),
        "median_ms": round(med_ms, 3),
        "p95_ms": round(p95_ms, 3),
        "peak_python_traced_bytes": peak_bytes,
    }


def main():
    out_dir = ROOT_WTNS006 / "artifacts"
    out_dir.mkdir(parents=True, exist_ok=True)

    with TemporaryDirectory(prefix="wtns006-eval-") as tmp:
        incumbent_mod, menu_mod = load_frozen_wtns005(Path(tmp))

        # Load all 3 data packets
        p005 = Path(r"D:\wtns005-qualification\reviewer-v01\input\packet.json")
        r005 = load(Path(r"D:\wtns005-qualification\reviewer-v01\reference.json"))["cases"]
        pred005 = load(Path(r"D:\wtns005-qualification\run-v01\predictions.json"))["cases"]
        cases005 = cases_from(p005)
        raw005 = {cid: sources_for(c, p005.parent.resolve()) for cid, c in cases005.items()}

        p003 = Path(r"D:\wtns004\opened-input\packet.json")
        cases003_list = json.loads(p003.read_bytes())["cases"]
        cases003 = {c["id"]: c for c in cases003_list}
        raw003 = {cid: menu_mod.read_sources(c, p003.parent.resolve()) for cid, c in cases003.items()}
        r003 = {cid: normalize_wtns003_004_ref_record(c, raw003[cid]) for cid, c in cases003.items()}

        p004 = Path(r"D:\wtns004\fresh\packet.json")
        cases004_list = json.loads(p004.read_bytes())["cases"]
        cases004 = {c["id"]: c for c in cases004_list}
        raw004 = {cid: menu_mod.read_sources(c, p004.parent.resolve()) for cid, c in cases004.items()}
        r004 = {cid: normalize_wtns003_004_ref_record(c, raw004[cid]) for cid, c in cases004.items()}

        # Build fixed menus for every slice (NEVER modifying WTNS-005 menu code!)
        menus_by_slice = {
            "wtns005_primary_matched": (
                cases005, raw005, r005, p005.parent.resolve(),
                {cid: pred005[cid]["matched"]["regions"] for cid in cases005},
            ),
            "wtns005_primary_full": (
                cases005, raw005, r005, p005.parent.resolve(),
                {cid: pred005[cid]["full"]["regions"] for cid in cases005},
            ),
            "wtns003_full": (
                cases003, raw003, r003, p003.parent.resolve(),
                {cid: menu_mod.select(cases003[cid], raw003[cid], "context", MAX_TOKENS)[0] for cid in cases003},
            ),
            "wtns004_full": (
                cases004, raw004, r004, p004.parent.resolve(),
                {cid: menu_mod.select(cases004[cid], raw004[cid], "context", MAX_TOKENS)[0] for cid in cases004},
            ),
            "wtns005_oracle_diag": (
                cases005, raw005, r005, p005.parent.resolve(),
                {cid: build_oracle_unlabeled_menu(cases005[cid], raw005[cid], r005[cid], menu_mod, incumbent_mod) for cid in cases005},
            ),
        }

        full_report = {"slices": {}, "verifier_boundary_checks": {}}
        stored_outputs_for_blind_review = {}

        for slice_name, (s_cases, s_raw, s_refs, s_root, s_menus) in menus_by_slice.items():
            slice_res = {"arms": {}, "case_details": {}}
            for arm in ARMS_V06:
                case_scores = {}
                timings = []
                peak_mem = 0
                arm_outputs = {}

                for cid, case in s_cases.items():
                    menu_rows = s_menus[cid]
                    raw = s_raw[cid]

                    # Determinism & timing measurement
                    first_out = run_arm(arm, case, raw, menu_rows, incumbent_mod, menu_mod)
                    for _ in range(TIMING_REPEATS):
                        t0 = perf_counter_ns()
                        replay_out = run_arm(arm, case, raw, menu_rows, incumbent_mod, menu_mod)
                        timings.append((perf_counter_ns() - t0) / 1e6)
                        assert replay_out == first_out, f"non-deterministic replay on {slice_name}/{arm}/{cid}"

                    tracemalloc.start()
                    run_arm(arm, case, raw, menu_rows, incumbent_mod, menu_mod)
                    _, peak = tracemalloc.get_traced_memory()
                    tracemalloc.stop()
                    peak_mem = max(peak_mem, peak)

                    arm_outputs[cid] = first_out
                    case_scores[cid] = score_case_arm(case, raw, s_refs[cid], menu_rows, first_out)

                    # Run unchanged frozen Rust verifier on primary_full & oracle_diag for our experimental arms
                    if slice_name in ("wtns005_primary_full", "wtns005_oracle_diag") and arm in (
                        "whole_region_echo", "selection_plus_bundles", "obligation_ranked_k8", "obligation_inventory_bundles"
                    ):
                        v_check = verify_with_frozen_rust_verifier(case, s_root, first_out)
                        assert v_check["rejected_proposals"] == 0, f"verifier rejected proposal on {slice_name}/{arm}/{cid}"
                        assert v_check["all_proposals_state3_proposed"]
                        assert v_check["zero_state4_documentary_promotions"]
                        assert v_check["zero_state5_governing_promotions"]
                        full_report["verifier_boundary_checks"].setdefault(slice_name, {}).setdefault(arm, {})[cid] = v_check

                slice_res["arms"][arm] = aggregate_slice(case_scores, timings, peak_mem)
                slice_res["case_details"][arm] = case_scores
                if slice_name in ("wtns005_primary_full", "wtns005_oracle_diag"):
                    stored_outputs_for_blind_review.setdefault(slice_name, {})[arm] = arm_outputs

            full_report["slices"][slice_name] = slice_res

    # Write main ablation comparison receipt
    eval_path = out_dir / "wtns006_ablation_results_v01.json"
    eval_path.write_text(json.dumps(full_report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    # Build Anonymized Blinded Semantic Review Packet (Tightening #3)
    # Compare all 5 arms anonymously (frozen_lexical, whole_region_echo, selection_plus_bundles,
    # obligation_ranked_k8, obligation_inventory_bundles) with opaque per-case SHA-256 IDs.
    blind_arms = ARMS_V06
    blind_salt = "wtns006-dev-blind-review-v01-20261123"
    blind_input = {"schema": "wtns006.blind_review_input.v1", "slices": {}}
    blind_map = {"schema": "wtns006.blind_score_map.v1", "slices": {}}

    for slice_name in ("wtns005_primary_full", "wtns005_oracle_diag"):
        blind_input["slices"][slice_name] = {}
        blind_map["slices"][slice_name] = {}
        for cid, case in cases005.items():
            bundles = {}
            arm_map = {}
            for arm in blind_arms:
                opaque_id = digest(f"{blind_salt}/{slice_name}/{cid}/{arm}".encode())[:10]
                arm_out = stored_outputs_for_blind_review[slice_name][arm][cid]
                sanitized_props = []
                for p_idx, p in enumerate(arm_out["proposals"]):
                    sanitized_props.append({
                        "proposal_idx": p_idx,
                        "side": p["side"],
                        "role": p["role"],
                        "polarity": p["polarity"],
                        "extended_polarity": p["extended_polarity"],
                        "proposition": p["proposition"],
                        "obligations": p["obligations"],
                        "evidence_bundle": [
                            {
                                "typed_role": b["typed_role"],
                                "byte_start": b["span"]["byte_start"],
                                "byte_end": b["span"]["byte_end"],
                                "text": b["text"],
                            }
                            for b in p["evidence_bundle"]
                        ],
                    })
                bundles[opaque_id] = sanitized_props
                arm_map[opaque_id] = arm
            blind_input["slices"][slice_name][cid] = {
                "family": case["family"],
                "question": case["question"],
                "scope": case["scope"],
                "claim_ids": [c["id"] for c in r005[cid]["claims"]],
                "bundles": dict(sorted(bundles.items())),
            }
            blind_map["slices"][slice_name][cid] = arm_map

    blind_input_path = out_dir / "blind_review_input_v01.json"
    blind_map_path = out_dir / "blind_score_map_v01.json"
    blind_input_bytes = (json.dumps(blind_input, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    blind_map_bytes = (json.dumps(blind_map, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    blind_input_path.write_bytes(blind_input_bytes)
    blind_map_path.write_bytes(blind_map_bytes)

    commitment_path = out_dir / "blind_review_commitment_v01.json"
    commitment_path.write_text(
        json.dumps({
            "blind_review_input_sha256": digest(blind_input_bytes),
            "blind_score_map_sha256": digest(blind_map_bytes),
            "references_sha256": digest(Path(r"D:\wtns005-qualification\reviewer-v01\reference.json").read_bytes()),
        }, indent=2) + "\n",
        encoding="utf-8",
    )

    # Print crisp console comparison table
    for s_name, s_data in full_report["slices"].items():
        print(f"\n==================== SLICE: {s_name} ====================")
        header = f"{'Arm':30s} | {'Ex(Raw/Typ)':11s} | {'Adv(Raw/Typ)':12s} | {'Clm(Raw/Typ)':12s} | {'Conf(R/T/Adm)':13s} | {'IoU':6s} | {'Prec':6s} | {'Tight':5s} | {'Tok':5s} | {'p50ms':6s}"
        print(header)
        print("-" * len(header))
        for arm in ARMS_V06:
            a = s_data["arms"][arm]
            ex_s = f"{a['excerpts_raw_cited']}/{a['excerpts_typed_cited']}/{a['excerpts_total']}"
            adv_s = f"{a['adverse_raw_cited']}/{a['adverse_typed_cited']}/{a['adverse_total']}"
            clm_s = f"{a['claims_raw_cited']}/{a['claims_typed_cited']}/{a['claims_total']}"
            cnf_s = f"{a['conflict_raw_cited']}/{a['conflict_typed_cited']}/{a['conflict_menu_admitted']}(/{a['conflict_total']})"
            tight = f"{a['span_tightness_vs_covered_gold']:.2f}" if a["span_tightness_vs_covered_gold"] is not None else "N/A"
            print(f"{arm:30s} | {ex_s:11s} | {adv_s:12s} | {clm_s:12s} | {cnf_s:13s} | {a['span_iou']:6.3f} | {a['byte_precision']:6.3f} | {tight:5s} | {a['emitted_evidence_tokens']:5d} | {a['median_ms']:6.2f}")

    print("\nFrozen Rust Verifier Boundary Checks: ALL PASSED (0 rejected, 100% State 3, 0 State 4/5 promotions)")
    print(f"Blind Review Input committed: {blind_input_path} (SHA-256: {digest(blind_input_bytes)})")


if __name__ == "__main__":
    main()
