"""WTNS-006 Step 1: 7-Stage Evidence-Loss Path Reconstruction.

Replays the frozen WTNS-005 menu and frozen lexical proposer on the six newly opened
WTNS-005 qualification families (primary DEV slice) as well as the earlier opened
WTNS-003 and WTNS-004 slices, tracing every reference excerpt and claim through:

  Stage 1: Candidate-window generation
  Stage 2: Menu ranking
  Stage 3: Budget admission (primary evidence span only)
  Stage 4: Context attachment (primary + attached heading/table-header context)
  Stage 5: Proposer fragment extraction (lexical_adapter stripping context spans)
  Stage 6: Proposal selection (top SELECT=8, 4 per side, ranked by frozen lexical score)
  Stage 7: Final citation emission (proposal["evidence"] vs semantic blind review)

Produces exact causal taxonomy and diagnostic handoff for future menu iterations
without modifying the frozen WTNS-005 menu.
"""
from __future__ import annotations

from collections import Counter
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile

ROOT_WTNS005_QUAL = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns005-qualification")
sys.path.insert(0, str(ROOT_WTNS005_QUAL))

from contract import (  # noqa: E402
    CANDIDATE, MAX_REGIONS, MAX_TOKENS, arm_manifests, cases_from, covers, digest, load,
    sources_for,
)


def load_frozen_wtns005(temp_dir: Path):
    arm_manifests()
    with ZipFile(CANDIDATE / "source.zip") as zf:
        for name in ("incumbent_propose.py", "evidence_menu.py"):
            (temp_dir / name).write_bytes(zf.read(name))
    sys.path.insert(0, str(temp_dir))
    import importlib
    incumbent = importlib.import_module("incumbent_propose")
    menu = importlib.import_module("evidence_menu")
    return incumbent, menu


def overlap_bytes(a1: int, b1: int, a2: int, b2: int) -> int:
    lo, hi = max(a1, a2), min(b1, b2)
    return max(0, hi - lo)


def span_coverage_fraction(raw: bytes, intervals: list[tuple[int, int]], start: int, end: int) -> float:
    total = max(1, end - start)
    clipped = []
    for lo, hi in intervals:
        c_lo, c_hi = max(lo, start), min(hi, end)
        if c_lo < c_hi:
            clipped.append((c_lo, c_hi))
    if not clipped:
        return 0.0
    clipped.sort()
    covered = 0
    cur_lo, cur_hi = clipped[0]
    for lo, hi in clipped[1:]:
        if lo <= cur_hi:
            cur_hi = max(cur_hi, hi)
        else:
            covered += cur_hi - cur_lo
            cur_lo, cur_hi = lo, hi
    covered += cur_hi - cur_lo
    return round(covered / total, 4)


def single_window_covers(raw: bytes, row: dict, start: int, end: int, include_context: bool) -> bool:
    spans = [(row["evidence"]["byte_start"], row["evidence"]["byte_end"])]
    if include_context:
        spans.extend((s["byte_start"], s["byte_end"]) for s in row.get("context", []))
    return covers(raw, spans, start, end)


def intervals_for_rows(rows: list[dict], side: str, include_context: bool) -> list[tuple[int, int]]:
    out = []
    for row in rows:
        if row["side"] != side:
            continue
        out.append((row["evidence"]["byte_start"], row["evidence"]["byte_end"]))
        if include_context:
            for ctx in row.get("context", []):
                out.append((ctx["byte_start"], ctx["byte_end"]))
    return out


def diagnose_excerpt_generation(raw_side: bytes, menu_mod, generated_side: list[dict],
                                deferred_side: list[dict], start: int, end: int) -> dict:
    """Inspect why an excerpt was or was not generated as a single candidate window."""
    ex_bytes = raw_side[start:end]
    ex_tokens = menu_mod.tokens(ex_bytes.decode("utf-8"))
    parts = menu_mod.bounded_blocks(raw_side, menu_mod.blocks(raw_side))
    overlapping_blocks = [
        {
            "block_idx": idx,
            "start": blk.start,
            "end": blk.end,
            "kind": blk.kind,
            "headings": [h[3] for h in blk.headings],
            "bytes": blk.end - blk.start,
            "tokens": menu_mod.tokens(raw_side[blk.start:blk.end].decode("utf-8")),
        }
        for idx, blk in enumerate(parts)
        if overlap_bytes(blk.start, blk.end, start, end) > 0
    ]
    distinct_heading_paths = {tuple(b["headings"]) for b in overlapping_blocks}

    single_primary = any(single_window_covers(raw_side, r, start, end, False) for r in generated_side)
    single_with_ctx = any(single_window_covers(raw_side, r, start, end, True) for r in generated_side)
    union_primary = covers(raw_side, intervals_for_rows(generated_side, generated_side[0]["side"] if generated_side else "", False), start, end) if generated_side else False
    union_with_ctx = covers(raw_side, intervals_for_rows(generated_side, generated_side[0]["side"] if generated_side else "", True), start, end) if generated_side else False

    # Check if any overlapping bytes are inside deferred structural units
    deferred_hits = [
        d["reason"]
        for d in deferred_side
        if overlap_bytes(d["evidence"]["byte_start"], d["evidence"]["byte_end"], start, end) > 0
    ]

    # Check if excerpt starts with a heading line (which blocks() excludes from body and puts in context!)
    starts_with_heading = ex_bytes.lstrip().startswith(b"#")
    contains_internal_heading = b"\n#" in ex_bytes

    root_reason = None
    if not union_with_ctx:
        if deferred_hits:
            root_reason = f"deferred_structural_unit:{','.join(sorted(set(deferred_hits)))}"
        elif contains_internal_heading:
            root_reason = "heading_lines_stripped_between_blocks"
        else:
            root_reason = "never_generated_unknown"
    elif not single_with_ctx:
        if len(distinct_heading_paths) > 1:
            root_reason = "cross_heading_split"
        elif (end - start) > menu_mod.REGION_BYTES:
            root_reason = f"exceeds_region_bytes({end - start}>{menu_mod.REGION_BYTES})"
        elif ex_tokens > menu_mod.REGION_TOKENS:
            root_reason = f"exceeds_region_tokens({ex_tokens}>{menu_mod.REGION_TOKENS})"
        elif len(overlapping_blocks) > 9:
            root_reason = f"exceeds_9_block_window({len(overlapping_blocks)}>9)"
        else:
            root_reason = "multi_window_split"

    return {
        "excerpt_bytes": end - start,
        "excerpt_tokens": ex_tokens,
        "overlapping_blocks": len(overlapping_blocks),
        "distinct_heading_paths": len(distinct_heading_paths),
        "starts_with_heading": starts_with_heading,
        "contains_internal_heading": contains_internal_heading,
        "deferred_reasons": sorted(set(deferred_hits)),
        "single_window_covers_primary": single_primary,
        "single_window_covers_with_context": single_with_ctx,
        "union_generated_covers_primary": union_primary,
        "union_generated_covers_with_context": union_with_ctx,
        "generation_root_cause": root_reason,
    }


def trace_case_arm(case: dict, raw: dict[str, bytes], ref_record: dict,
                   arm_name: str, menu_rows: list[dict], proposals: list[dict],
                   blind_claim_axes: dict | None,
                   incumbent_mod, menu_mod) -> dict:
    """Trace every excerpt and every claim across all 7 stages."""
    # Stage 1: Replay candidate generation directly from frozen menu_mod.windows
    generated_by_side = {}
    deferred_by_side = {}
    for side in ("before", "after"):
        cands, defs = menu_mod.windows(raw[side], case[side], side)
        generated_by_side[side] = cands
        deferred_by_side[side] = defs

    # Stage 2: Replay menu ranking scores (identical to menu_mod.select)
    # Build lookup of best overlapping candidate rank per excerpt
    all_generated = generated_by_side["before"] + generated_by_side["after"]
    # Compute base_score ordering matching evidence_menu.select
    query = menu_mod.words(case["question"])
    subject = menu_mod.words(case["subject"])
    vocab = [menu_mod.words(item["text"]) for item in all_generated]
    freqs = Counter(t for hits in vocab for t in hits & query)
    import math
    idf = {t: math.log1p(len(all_generated) / (1 + freqs[t])) for t in query}
    scored_cands = []
    for idx, (item, hit_words) in enumerate(zip(all_generated, vocab, strict=True)):
        terms_hit = hit_words & query
        heading_hit = menu_mod.words(item["heading"]) & query
        base = math.fsum(idf[t] for t in terms_hit) + 0.45 * math.fsum(idf[t] for t in heading_hit)
        base += min(len(subject & hit_words), 4) * 0.5
        if item["presentation"] == "quotation":
            base *= 0.8
        benefit = (base + 0.1) / ((55 + item["cost"]) ** 0.48)
        scored_cands.append((benefit, base, idx, item))
    scored_cands.sort(key=lambda x: (-x[0], -x[1], x[2]))
    rank_by_key = {
        (item["side"], item["evidence"]["byte_start"], item["evidence"]["byte_end"]): rank + 1
        for rank, (_, _, _, item) in enumerate(scored_cands)
    }

    # Build Stage 5 (lexical_adapter), Stage 6 (selected proposals), Stage 7 (cited evidence)
    adapted_rows = [menu_mod.lexical_adapter(r) for r in menu_rows]
    # Selected proposal indices in menu_rows
    selected_indices = []
    for p_wrap in proposals:
        pid = p_wrap["proposal"]["id"]
        idx = int(pid.removeprefix("candidate-"))
        selected_indices.append(idx)
    selected_menu_rows = [menu_rows[i] for i in selected_indices]
    selected_proposal_rows = [
        {"side": p_wrap["side"], "evidence": p_wrap["proposal"]["evidence"][0], "context": []}
        for p_wrap in proposals
    ]

    excerpt_traces = {}
    for ex in ref_record["excerpts"]:
        eid, side, start, end = ex["id"], ex["side"], ex["start"], ex["end"]
        raw_side = raw[side]

        gen_diag = diagnose_excerpt_generation(
            raw_side, menu_mod, generated_by_side[side], deferred_by_side[side], start, end
        )

        # Find best-ranked generated window overlapping or covering excerpt
        covering_ranks = [
            rank_by_key[(side, r["evidence"]["byte_start"], r["evidence"]["byte_end"])]
            for r in generated_by_side[side]
            if single_window_covers(raw_side, r, start, end, True)
        ]
        overlapping_ranks = [
            rank_by_key[(side, r["evidence"]["byte_start"], r["evidence"]["byte_end"])]
            for r in generated_by_side[side]
            if overlap_bytes(r["evidence"]["byte_start"], r["evidence"]["byte_end"], start, end) > 0
        ]

        # Stage 3: Budget admission (primary span only, no attached context)
        menu_prim_iv = intervals_for_rows(menu_rows, side, include_context=False)
        stage3_full = covers(raw_side, menu_prim_iv, start, end)
        stage3_frac = span_coverage_fraction(raw_side, menu_prim_iv, start, end)

        # Stage 4: Context attachment (primary + attached heading/table-header context)
        menu_ctx_iv = intervals_for_rows(menu_rows, side, include_context=True)
        stage4_full = covers(raw_side, menu_ctx_iv, start, end)
        stage4_frac = span_coverage_fraction(raw_side, menu_ctx_iv, start, end)
        context_needed_for_full = stage4_full and not stage3_full

        # Which admitted menu rows overlap this excerpt?
        admitted_overlaps = []
        for m_idx, r in enumerate(menu_rows):
            if r["side"] != side:
                continue
            ov_p = overlap_bytes(r["evidence"]["byte_start"], r["evidence"]["byte_end"], start, end)
            ov_c = sum(
                overlap_bytes(c["byte_start"], c["byte_end"], start, end)
                for c in r.get("context", [])
            )
            if ov_p > 0 or ov_c > 0:
                admitted_overlaps.append({
                    "menu_idx": m_idx,
                    "byte_start": r["evidence"]["byte_start"],
                    "byte_end": r["evidence"]["byte_end"],
                    "lexical_score": r["score"],
                    "role": r["role"],
                    "cost": r["cost"],
                    "context_spans": len(r.get("context", [])),
                    "primary_overlap_bytes": ov_p,
                    "context_overlap_bytes": ov_c,
                    "selected_by_proposer": m_idx in selected_indices,
                    "single_row_covers_with_context": single_window_covers(raw_side, r, start, end, True),
                    "single_row_covers_primary_only": single_window_covers(raw_side, r, start, end, False),
                })

        # Stage 5: Proposer fragment extraction (lexical_adapter drops `context`!)
        adapted_iv = intervals_for_rows(adapted_rows, side, include_context=False)
        stage5_full = covers(raw_side, adapted_iv, start, end)
        stage5_frac = span_coverage_fraction(raw_side, adapted_iv, start, end)

        # Stage 6: Proposal selection (if context HAD been preserved on selected rows vs stripped)
        sel_with_ctx_iv = intervals_for_rows(selected_menu_rows, side, include_context=True)
        stage6_if_ctx_kept_full = covers(raw_side, sel_with_ctx_iv, start, end)
        stage6_if_ctx_kept_frac = span_coverage_fraction(raw_side, sel_with_ctx_iv, start, end)

        # Stage 7: Final citation emission (actual emitted proposal["evidence"])
        cite_iv = intervals_for_rows(selected_proposal_rows, side, include_context=False)
        stage7_full = covers(raw_side, cite_iv, start, end)
        stage7_frac = span_coverage_fraction(raw_side, cite_iv, start, end)

        # Classify exact failure stage
        if not gen_diag["union_generated_covers_with_context"]:
            classification = "evidence_never_generated"
        elif not stage4_full:
            if stage4_frac > 0.0:
                classification = "evidence_partially_admitted"
            else:
                classification = "evidence_generated_but_excluded_by_budget"
        elif not stage5_full:
            # Fully admitted at Stage 4 (with context), lost at Stage 5 when lexical_adapter stripped context!
            if not stage6_if_ctx_kept_full:
                classification = "evidence_fully_admitted_context_stripped_and_selection_dropped"
            else:
                classification = "evidence_fully_admitted_but_fragmented_at_adapter"
        elif not stage7_full:
            if stage7_frac > 0.0:
                classification = "evidence_selected_but_incompletely_cited"
            else:
                classification = "evidence_fully_admitted_but_dropped_at_selection"
        else:
            classification = "evidence_fully_cited"

        # Detailed drop diagnosis when admitted_overlaps exist
        excerpt_traces[eid] = {
            "excerpt_id": eid,
            "side": side,
            "start": start,
            "end": end,
            "adverse": ex["adverse"],
            "stage1_generation": gen_diag,
            "stage2_ranking": {
                "best_covering_rank": min(covering_ranks) if covering_ranks else None,
                "best_overlapping_rank": min(overlapping_ranks) if overlapping_ranks else None,
                "total_generated_candidates": len(all_generated),
            },
            "stage3_budget_admission_primary_only": {
                "full": stage3_full,
                "coverage_fraction": stage3_frac,
            },
            "stage4_context_attachment": {
                "full": stage4_full,
                "coverage_fraction": stage4_frac,
                "context_spans_required_for_full_coverage": context_needed_for_full,
                "admitted_overlapping_regions": admitted_overlaps,
            },
            "stage5_proposer_adapter": {
                "full": stage5_full,
                "coverage_fraction": stage5_frac,
                "context_stripped_loss": stage4_full and not stage5_full,
            },
            "stage6_proposal_selection": {
                "selected_count_overlapping": sum(1 for x in admitted_overlaps if x["selected_by_proposer"]),
                "unselected_count_overlapping": sum(1 for x in admitted_overlaps if not x["selected_by_proposer"]),
                "full_if_context_preserved_on_selected": stage6_if_ctx_kept_full,
                "coverage_if_context_preserved_on_selected": stage6_if_ctx_kept_frac,
            },
            "stage7_final_citation_emission": {
                "full": stage7_full,
                "coverage_fraction": stage7_frac,
            },
            "classification": classification,
        }

    # Claim-level 7-stage aggregation
    claim_traces = {}
    for claim in ref_record["claims"]:
        cid = claim["id"]
        req_eids = claim["excerpt_ids"]
        ex_list = [excerpt_traces[eid] for eid in req_eids]

        all_gen = all(e["stage1_generation"]["union_generated_covers_with_context"] for e in ex_list)
        all_s3 = all(e["stage3_budget_admission_primary_only"]["full"] for e in ex_list)
        all_s4 = all(e["stage4_context_attachment"]["full"] for e in ex_list)
        any_s4_partial = any(e["stage4_context_attachment"]["coverage_fraction"] > 0 for e in ex_list)
        all_s5 = all(e["stage5_proposer_adapter"]["full"] for e in ex_list)
        all_s6_ctx = all(e["stage6_proposal_selection"]["full_if_context_preserved_on_selected"] for e in ex_list)
        all_s7 = all(e["stage7_final_citation_emission"]["full"] for e in ex_list)
        any_s7_partial = any(e["stage7_final_citation_emission"]["coverage_fraction"] > 0 for e in ex_list)

        axes = blind_claim_axes.get(cid) if blind_claim_axes else None
        if not all_gen:
            claim_class = "evidence_never_generated"
        elif not all_s4:
            claim_class = "evidence_partially_admitted" if any_s4_partial else "evidence_generated_but_excluded_by_budget"
        elif not all_s5:
            claim_class = "evidence_fully_admitted_but_fragmented"
        elif not all_s7:
            claim_class = "evidence_selected_but_incompletely_cited" if any_s7_partial else "evidence_fully_admitted_but_fragmented"
        else:
            if axes and ("wrong" in axes.values() or "missing" in axes.values()):
                claim_class = "evidence_cited_but_semantically_misinterpreted"
            else:
                claim_class = "evidence_fully_cited_and_exact"

        # Specific sub-cause when all_s4 is True but all_s7 is False
        downstream_mechanism = None
        if all_s4 and not all_s7:
            lost_by_context_strip = any(e["stage5_proposer_adapter"]["context_stripped_loss"] for e in ex_list)
            lost_by_selection_drop = not all_s6_ctx
            parts = []
            if lost_by_context_strip:
                parts.append("stage5_lexical_adapter_stripped_context_spans")
            if lost_by_selection_drop:
                parts.append("stage6_proposer_top4_per_side_selection_dropped_required_region")
            downstream_mechanism = "+".join(parts) if parts else "unknown"

        claim_traces[cid] = {
            "claim_id": cid,
            "required_excerpts": req_eids,
            "adverse": claim["adverse"],
            "polarity": claim["polarity"],
            "stage_pass": {
                "1_generated": all_gen,
                "3_admitted_primary_only": all_s3,
                "4_admitted_with_context": all_s4,
                "5_adapter_preserved": all_s5,
                "6_selected_if_context_preserved": all_s6_ctx,
                "7_final_cited": all_s7,
            },
            "classification": claim_class,
            "downstream_loss_mechanism": downstream_mechanism,
            "blind_semantic_axes": axes,
            "per_excerpt_classification": {eid: excerpt_traces[eid]["classification"] for eid in req_eids},
        }

    return {
        "case_id": case["id"],
        "family": case["family"],
        "arm": arm_name,
        "menu_regions_count": len(menu_rows),
        "selected_proposals_count": len(proposals),
        "excerpts": excerpt_traces,
        "claims": claim_traces,
    }


def main():
    packet_path = Path(r"D:\wtns005-qualification\reviewer-v01\input\packet.json")
    ref_path = Path(r"D:\wtns005-qualification\reviewer-v01\reference.json")
    pred_path = Path(r"D:\wtns005-qualification\run-v01\predictions.json")
    score_path = Path(r"D:\wtns005-qualification\score-v01.json")

    cases = cases_from(packet_path)
    refs = load(ref_path)["cases"]
    preds = load(pred_path)["cases"]
    score = load(score_path)["case_results"]

    out_dir = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns006\artifacts")
    out_dir.mkdir(parents=True, exist_ok=True)

    with TemporaryDirectory(prefix="wtns006-trace-") as tmp:
        incumbent_mod, menu_mod = load_frozen_wtns005(Path(tmp))

        report = {"arms": {}}
        for arm in ("matched", "full"):
            arm_cases = {}
            excerpt_taxonomy = Counter()
            claim_taxonomy = Counter()
            adverse_taxonomy = Counter()
            menu_miss_handoff = []
            admitted_loss_handoff = []

            for cid, case in cases.items():
                raw = sources_for(case, packet_path.parent.resolve())
                arm_pred = preds[cid][arm]
                blind_axes = {
                    cl_id: cl_val["axes"]
                    for cl_id, cl_val in score[cid][arm]["claim_attribution"].items()
                }
                traced = trace_case_arm(
                    case, raw, refs[cid], arm,
                    arm_pred["regions"], arm_pred["proposals"],
                    blind_axes, incumbent_mod, menu_mod,
                )
                arm_cases[cid] = traced

                for eid, ex in traced["excerpts"].items():
                    excerpt_taxonomy[ex["classification"]] += 1
                    if ex["adverse"]:
                        adverse_taxonomy[ex["classification"]] += 1
                    if not ex["stage4_context_attachment"]["full"]:
                        menu_miss_handoff.append({
                            "case_id": cid,
                            "family": case["family"],
                            "excerpt_id": eid,
                            "side": ex["side"],
                            "adverse": ex["adverse"],
                            "classification": ex["classification"],
                            "generation_root_cause": ex["stage1_generation"]["generation_root_cause"],
                            "excerpt_bytes": ex["stage1_generation"]["excerpt_bytes"],
                            "excerpt_tokens": ex["stage1_generation"]["excerpt_tokens"],
                            "distinct_heading_paths": ex["stage1_generation"]["distinct_heading_paths"],
                            "starts_with_heading": ex["stage1_generation"]["starts_with_heading"],
                            "contains_internal_heading": ex["stage1_generation"]["contains_internal_heading"],
                            "best_covering_rank": ex["stage2_ranking"]["best_covering_rank"],
                            "stage4_coverage_fraction": ex["stage4_context_attachment"]["coverage_fraction"],
                        })
                    else:
                        admitted_loss_handoff.append({
                            "case_id": cid,
                            "family": case["family"],
                            "excerpt_id": eid,
                            "side": ex["side"],
                            "adverse": ex["adverse"],
                            "classification": ex["classification"],
                            "context_needed_for_full": ex["stage4_context_attachment"]["context_spans_required_for_full_coverage"],
                            "stage5_full_after_adapter": ex["stage5_proposer_adapter"]["full"],
                            "stage6_full_if_context_preserved": ex["stage6_proposal_selection"]["full_if_context_preserved_on_selected"],
                            "stage7_final_cited": ex["stage7_final_citation_emission"]["full"],
                            "overlapping_regions": ex["stage4_context_attachment"]["admitted_overlapping_regions"],
                        })

                for cl_id, cl in traced["claims"].items():
                    claim_taxonomy[cl["classification"]] += 1

            report["arms"][arm] = {
                "excerpt_taxonomy": dict(excerpt_taxonomy),
                "adverse_excerpt_taxonomy": dict(adverse_taxonomy),
                "claim_taxonomy": dict(claim_taxonomy),
                "menu_miss_handoff": menu_miss_handoff,
                "admitted_excerpt_loss_handoff": admitted_loss_handoff,
                "cases": arm_cases,
            }

    out_path = out_dir / "step1_7stage_loss_trace.json"
    out_path.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    # Print crisp console summary
    for arm in ("matched", "full"):
        a = report["arms"][arm]
        print(f"\n================ ARM: {arm.upper()} ================")
        print("Excerpt taxonomy (19 total):", a["excerpt_taxonomy"])
        print("Adverse excerpt taxonomy (12 total):", a["adverse_excerpt_taxonomy"])
        print("Claim taxonomy (15 total):", a["claim_taxonomy"])
        print("\n--- ADMITTED EXCERPTS (Stage 4 -> Stage 7) ---")
        for row in a["admitted_excerpt_loss_handoff"]:
            print(f"  {row['case_id']}/{row['excerpt_id']} (adverse={row['adverse']}): "
                  f"ctx_req={row['context_needed_for_full']} | s5_adapter={row['stage5_full_after_adapter']} | "
                  f"s6_if_ctx_kept={row['stage6_full_if_context_preserved']} | s7_cited={row['stage7_final_cited']} "
                  f"-> {row['classification']}")
        print("\n--- MENU MISSES (Stage 1 -> Stage 4) ---")
        for row in a["menu_miss_handoff"]:
            print(f"  {row['case_id']}/{row['excerpt_id']} (adverse={row['adverse']}): "
                  f"gen_cause={row['generation_root_cause']} | cov={row['stage4_coverage_fraction']} | "
                  f"bytes={row['excerpt_bytes']} tok={row['excerpt_tokens']} heads={row['distinct_heading_paths']} "
                  f"rank={row['best_covering_rank']} -> {row['classification']}")


if __name__ == "__main__":
    main()
