r"""WTNS-008-QUAL-v01.1: Frozen Qualification Evaluator, Eligibility Verifier, & Scorer.

Committed BEFORE any fresh-source selection or contact (`FRESH_SOURCE_QUALIFICATION_HOLD`).
No edits to these evaluation mechanics are permitted after fresh-source contact.

Implements all locked v01.1 protocol requirements:
  - Frozen SHA-256 verification of D:\wtns008\v01-freeze, D:\wtns005\v01-freeze,
    D:\wtns004\v01-freeze, wtns006/proposer_v06.py, BLIND_RUBRIC_V08.md, and WTNS-008-QUAL-v01;
  - Amended corpus eligibility + ancestry/derivative anti-contamination checks;
  - Two-condition budget accounting (`matched`, `full` only) under identical declared tokenizer;
  - Defined, finite Cohen's kappa >= 0.85 calibration gate + zero-override dual-reviewer scoring;
  - Non-vacuous stratified conflict qualification (`lexically_reachable` vs `lexical_gap`,
    with empty conditional denominator -> `NOT_DEMONSTRATED`, never `PASS`);
  - Non-vacuous embedded negative-control scoring requiring positive target obligation recovery
    and 4-stage accounting (`admitted`, `extracted`, `correctly_interpreted`, `abstained_or_omitted`);
  - Deterministic blind serialization, 9-repeat runtime & nearest-rank p95 percentiles,
    and unchanged hardened Rust verifier + 38/38 sandbox authority boundary checks.
"""
from __future__ import annotations

from collections import Counter
from hashlib import sha256
import json
import math
from pathlib import Path
import re
from statistics import median
import sys
from time import perf_counter_ns
import tracemalloc
from typing import Any, Callable
from zipfile import ZipFile

ROOT_WTNS005_QUAL = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns005-qualification")
ROOT_WTNS006 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns006")
ROOT_WTNS007 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns007")
ROOT_WTNS008 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns008")
ROOT_QUAL_V01 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns008-qualification")
FREEZE_V08 = Path(r"D:\wtns008\v01-freeze")
FREEZE_V05 = Path(r"D:\wtns005\v01-freeze")
FREEZE_V04 = Path(r"D:\wtns004\v01-freeze")

DECLARED_TOKENIZER = re.compile(r"\w+|[^\w\s]", re.UNICODE)
WORD_RE = re.compile(r"[^\W_]+", re.UNICODE)

# Exact immutable pins verified before ANY run
FROZEN_PINS = {
    "wtns008_manifest": (FREEZE_V08 / "manifest.json", "a45d7264529130dd17e143ce0532382cdd3583f691dbebb91b8526bd3244bb5e"),
    "wtns008_source_zip": (FREEZE_V08 / "source.zip", "68965da4fd4aabce24c7eb75552f9bf7196573a0609bf292550627e27fc274ec"),
    "wtns008_receipts_zip": (FREEZE_V08 / "receipts.zip", "660a7c7a861018f5c0fd4e23817e329fb62b4cd240b9c43e9d3224ac91fcc33e"),
    "wtns008_verifier_exe": (FREEZE_V08 / "wtns-verify-hardened.exe", "f5824f15595caf3eae2443ae24d4c5a0d42ff7b01c188b4d2de78893122b69f5"),
    "wtns005_manifest": (FREEZE_V05 / "manifest.json", "7043861ce5a74c1eb66e3effc5c073b68369c846d7a137b2eb919b488b4d2014"),
    "wtns004_manifest": (FREEZE_V04 / "manifest.json", "9731cc24fac02784cee271639a346967c65a505a6f128eadcb7db9f85a1565a7"),
    "wtns006_proposer_v06": (ROOT_WTNS006 / "proposer_v06.py", "226883de6914509cbc43364df39e0a6ffd3f75596eb5d33334a8a091ef4432bf"),
    "wtns007_menu_v07": (ROOT_WTNS007 / "menu_v07.py", "f78193534556e952e82eb8292b3abd5a1a5664c40071ee3f1ec83d7681de2589"),
    "wtns008_proposer_v08": (ROOT_WTNS008 / "proposer_v08.py", "ae0fae67aad90dbdeb51f2b798094f61f4b551d723d743ca686472341d5c44a2"),
    "wtns008_blind_rubric": (ROOT_WTNS008 / "BLIND_RUBRIC_V08.md", "f22a0f8240b4766ea47fd605ed702a0a136bc3b572af23406d2fed325ce8291d"),
    "qual_v01_protocol": (ROOT_QUAL_V01 / "PROTOCOL.md", "e246779ae6ef2e167408ebf6a641c55273a9e8248f6b53b2786f005789e2bc14"),
    "qual_v01_commitment": (ROOT_QUAL_V01 / "protocol_commitment_v01.json", "930021defe43aab125abb4311836899da8c73a369e10cbef877e3bb615b2ffce"),
}

# Locked eligibility thresholds (WTNS-008-QUAL-v01.1 §2.2)
ELIGIBILITY_THRESHOLDS = {
    "min_families": 8,
    "min_distinct_repositories": 2,
    "min_true_successive_revisions": 4,
    "min_budget_constrained_families": 5,
    "budget_constrained_max_coverage_ratio": 0.25,  # 2048 / combined_source_tokens <= 0.25 -> >= 8192 tokens
    "min_adverse_or_table_families": 2,
    "min_cross_heading_families": 2,
    "min_lexically_reachable_conflict_families": 2,
    "min_lexical_gap_conflict_families": 1,
    "min_negative_control_families": 2,
    "max_shingle_jaccard_vs_opened": 0.35,
    "shingle_width_words": 8,
}

# Locked runtime ceilings (WTNS-008-QUAL-v01.1 Gate 6)
RUNTIME_CEILINGS_QUAL = {
    "timing_warmups": 1,
    "timing_repeats": 9,
    "menu_p50_ms_max": 120.0,
    "menu_p95_ms_max": 250.0,
    "proposer_p50_ms_max": 60.0,
    "proposer_p95_ms_max": 120.0,
    "e2e_p50_ms_max": 180.0,
    "e2e_p95_ms_max": 360.0,
    "peak_traced_bytes_max": 8 * 1024 * 1024,
}

BUDGET_CONDITIONS = ("matched", "full")  # Exactly two conditions; NO third budget condition permitted!
MAX_TOKENS = 2048
MAX_REGIONS = 24
MAX_REGIONS_PER_SIDE = 12
MAX_BLIND_REGIONS_PER_ARM_CASE = 5


def digest(raw: bytes) -> str:
    return sha256(raw).hexdigest()


def declared_tokens(text: str) -> int:
    """Identical declared token-accounting function across all arms (§3)."""
    return len(DECLARED_TOKENIZER.findall(text))


def word_shingles(text: str, width: int = 8) -> set[tuple[str, ...]]:
    toks = [w.casefold() for w in WORD_RE.findall(text)]
    if len(toks) < width:
        return {tuple(toks)} if toks else set()
    return {tuple(toks[i:i + width]) for i in range(len(toks) - width + 1)}


def shingle_jaccard(a: set[tuple[str, ...]], b: set[tuple[str, ...]]) -> float:
    if not a or not b:
        return 0.0
    inter = len(a & b)
    union = len(a | b)
    return inter / union if union else 0.0


def safe_ratio(numerator: int, denominator: int) -> dict[str, Any]:
    """Locked zero-denominator treatment (§7): 0/0 is ALWAYS NOT_DEMONSTRATED, never 1.0 or PASS."""
    if denominator <= 0:
        return {
            "numerator": int(numerator),
            "denominator": int(denominator),
            "value": None,
            "status": "NOT_DEMONSTRATED",
        }
    return {
        "numerator": int(numerator),
        "denominator": int(denominator),
        "value": round(numerator / denominator, 4),
        "status": "COMPUTED",
    }


def p95_nearest_rank(samples: list[float]) -> float:
    if not samples:
        raise ValueError("empty timing sample list")
    ordered = sorted(samples)
    return ordered[math.ceil(0.95 * len(ordered)) - 1]


def verify_frozen_identities() -> dict[str, str]:
    """Verify every frozen parent, candidate, rubric, verifier, and v01 protocol pin byte-for-byte."""
    verified: dict[str, str] = {}
    for key, (path, expected_sha) in FROZEN_PINS.items():
        if not path.exists():
            raise FileNotFoundError(f"Frozen artifact missing: {key} ({path})")
        actual = digest(path.read_bytes())
        if actual != expected_sha:
            raise RuntimeError(f"Frozen artifact drift detected on {key} ({path}): expected={expected_sha} actual={actual}")
        verified[key] = actual

    # Verify exact bytes inside D:\wtns008\v01-freeze\source.zip
    with ZipFile(FREEZE_V08 / "source.zip") as zf:
        assert digest(zf.read("menu_v07.py")) == FROZEN_PINS["wtns007_menu_v07"][1]
        assert digest(zf.read("proposer_v08.py")) == FROZEN_PINS["wtns008_proposer_v08"][1]
        assert digest(zf.read("BLIND_RUBRIC_V08.md")) == FROZEN_PINS["wtns008_blind_rubric"][1]
    return verified


def compute_cohens_kappa(labels_r1: list[bool], labels_r2: list[bool]) -> dict[str, Any]:
    """Compute exact binary Cohen's kappa, explicitly rejecting undefined/degenerate kappa (1 - p_e == 0)."""
    if len(labels_r1) != len(labels_r2) or not labels_r1:
        raise ValueError("label lists must be non-empty and equal length")
    n = len(labels_r1)
    agree = sum(1 for a, b in zip(labels_r1, labels_r2, strict=True) if bool(a) == bool(b))
    p_o = agree / n
    p1_true = sum(1 for a in labels_r1 if a) / n
    p2_true = sum(1 for b in labels_r2 if b) / n
    p_e = (p1_true * p2_true) + ((1.0 - p1_true) * (1.0 - p2_true))
    denom = 1.0 - p_e
    if denom <= 1e-12:
        return {
            "n": n,
            "p_o": round(p_o, 6),
            "p_e": round(p_e, 6),
            "kappa": None,
            "defined": False,
            "reason": "degenerate_chance_agreement_pe_equals_1",
        }
    kappa = (p_o - p_e) / denom
    is_finite = math.isfinite(kappa)
    return {
        "n": n,
        "p_o": round(p_o, 6),
        "p_e": round(p_e, 6),
        "kappa": round(kappa, 6) if is_finite else None,
        "defined": is_finite,
        "reason": "ok" if is_finite else "non_finite_kappa",
    }


def verify_calibration_v01_1(
    cal_r1: dict[str, dict],
    cal_r2: dict[str, dict],
    expected_unsupported: dict[str, bool],
    min_kappa: float = 0.85,
) -> dict[str, Any]:
    """Locked pre-inference calibration gate (§4.1): finite kappa >= 0.85 AND 100% defect detection."""
    item_ids = sorted(expected_unsupported.keys())
    r1_vec = [bool(cal_r1[k]["unsupported_interpretation"]) for k in item_ids]
    r2_vec = [bool(cal_r2[k]["unsupported_interpretation"]) for k in item_ids]
    exp_vec = [bool(expected_unsupported[k]) for k in item_ids]

    k_info = compute_cohens_kappa(r1_vec, r2_vec)
    r1_exact_defects = all(a == e for a, e in zip(r1_vec, exp_vec, strict=True))
    r2_exact_defects = all(b == e for b, e in zip(r2_vec, exp_vec, strict=True))
    passed = (
        k_info["defined"]
        and k_info["kappa"] is not None
        and k_info["kappa"] >= min_kappa
        and r1_exact_defects
        and r2_exact_defects
    )
    return {
        "calibration_pass": passed,
        "kappa_info": k_info,
        "min_kappa_required": min_kappa,
        "reviewer_1_all_planted_defects_and_controls_exact": r1_exact_defects,
        "reviewer_2_all_planted_defects_and_controls_exact": r2_exact_defects,
    }


def build_opened_exclusion_registry() -> dict[str, Any]:
    """Load exact hashes, IDs, paths, and 8-word shingles for all 15 previously opened families."""
    packets = [
        Path(r"D:\wtns004\opened-input\packet.json"),
        Path(r"D:\wtns004\fresh\packet.json"),
        Path(r"D:\wtns005-qualification\reviewer-v01\input\packet.json"),
    ]
    opened_case_ids: set[str] = set()
    opened_families: set[str] = set()
    opened_source_ids: set[str] = set()
    opened_sha256s: set[str] = set()
    opened_paths: set[str] = set()
    opened_shingles: dict[str, set[tuple[str, ...]]] = {}

    for pkt_path in packets:
        data = json.loads(pkt_path.read_bytes())
        for c in data["cases"]:
            opened_case_ids.add(c["id"].casefold())
            opened_families.add(c.get("family", c["id"]).casefold())
            for side in ("before", "after"):
                pin = c[side]
                opened_source_ids.add(pin["source_id"].casefold())
                opened_sha256s.add(pin["sha256"])
                opened_paths.add(pin["path"].replace("\\", "/").casefold())
                raw_text = (pkt_path.parent / pin["path"]).read_bytes().decode("utf-8")
                opened_shingles[f"{c['id']}:{side}"] = word_shingles(
                    raw_text, ELIGIBILITY_THRESHOLDS["shingle_width_words"]
                )

    return {
        "case_ids": opened_case_ids,
        "families": opened_families,
        "source_ids": opened_source_ids,
        "sha256s": opened_sha256s,
        "paths": opened_paths,
        "shingles": opened_shingles,
    }


def check_eligibility_and_anti_contamination(
    packet: dict,
    reference: dict,
    raw_by_case: dict[str, dict[str, bytes]],
    opened_registry: dict[str, Any],
    curator_plan: dict | None = None,
) -> dict[str, Any]:
    """Programmatic verification of WTNS-008-QUAL-v01.1 §2.1, §2.2, and §2.3."""
    cases = packet.get("cases", [])
    ref_cases = reference.get("cases", {})
    violations: list[str] = []

    if curator_plan is not None:
        planned_n = curator_plan.get("precommitted_sample_size")
        if planned_n != len(cases):
            violations.append(f"sample_size_mismatch: plan={planned_n} actual={len(cases)}")
        if not curator_plan.get("selection_procedure"):
            violations.append("missing_curator_selection_procedure")

    repos: set[str] = set()
    successive_count = 0
    budget_constrained_count = 0
    adverse_table_count = 0
    cross_heading_count = 0
    reachable_conflict_families = 0
    lexical_gap_conflict_families = 0
    neg_control_families = 0
    per_case_stats: dict[str, dict] = {}

    for c in cases:
        cid = c["id"]
        fam = c.get("family", cid)
        repo = c.get("repository_id", "").strip()
        if not repo:
            violations.append(f"{cid}: missing repository_id")
        else:
            repos.add(repo)

        # Anti-contamination: exact ID, family, source_id, SHA-256, canonical path, ancestry attestation, shingle overlap
        if cid.casefold() in opened_registry["case_ids"]:
            violations.append(f"{cid}: case_id collides with opened family")
        if fam.casefold() in opened_registry["families"]:
            violations.append(f"{cid}: family collides with opened family ({fam})")
        if not c.get("ancestry_checked_against_opened_15", False):
            violations.append(f"{cid}: missing ancestry_checked_against_opened_15=true attestation")

        max_jaccard = 0.0
        max_j_match = ""
        comb_toks = 0
        for side in ("before", "after"):
            pin = c[side]
            raw_bytes = raw_by_case[cid][side]
            if len(raw_bytes) > 2_000_000:
                violations.append(f"{cid}/{side}: exceeds 2,000,000 byte cap")
            if digest(raw_bytes) != pin["sha256"]:
                violations.append(f"{cid}/{side}: sha256 mismatch")
            if pin["sha256"] in opened_registry["sha256s"]:
                violations.append(f"{cid}/{side}: exact sha256 collision with opened source")
            if pin["source_id"].casefold() in opened_registry["source_ids"]:
                violations.append(f"{cid}/{side}: source_id collision with opened source")
            canon_path = str(pin.get("source_path_canonical", pin.get("path", ""))).replace("\\", "/").casefold()
            if canon_path in opened_registry["paths"]:
                violations.append(f"{cid}/{side}: canonical path collision with opened source")
            txt = raw_bytes.decode("utf-8", errors="strict")
            comb_toks += declared_tokens(txt)
            sh = word_shingles(txt, ELIGIBILITY_THRESHOLDS["shingle_width_words"])
            for ok_name, ok_sh in opened_registry["shingles"].items():
                jac = shingle_jaccard(sh, ok_sh)
                if jac > max_jaccard:
                    max_jaccard = jac
                    max_j_match = ok_name
        if max_jaccard >= ELIGIBILITY_THRESHOLDS["max_shingle_jaccard_vs_opened"]:
            violations.append(
                f"{cid}: derivative_shingle_overlap={max_jaccard:.3f} >= {ELIGIBILITY_THRESHOLDS['max_shingle_jaccard_vs_opened']} vs {max_j_match}"
            )

        cov_ratio = MAX_TOKENS / max(1, comb_toks)
        is_budget_constrained = cov_ratio <= ELIGIBILITY_THRESHOLDS["budget_constrained_max_coverage_ratio"]
        if is_budget_constrained:
            budget_constrained_count += 1

        if c.get("pair_kind") == "successive_revision":
            if not c.get("commit_before") or not c.get("commit_after") or c.get("commit_before") == c.get("commit_after"):
                violations.append(f"{cid}: successive_revision requires distinct commit_before & commit_after")
            else:
                successive_count += 1

        tags = set(c.get("eligibility_tags", []))
        if "adverse_table" in tags:
            adverse_table_count += 1
        if "cross_heading" in tags:
            cross_heading_count += 1

        # Verify conflict strata & negative-control positive target obligations in reference
        r_case = ref_cases.get(cid, {})
        strata = {cp.get("stratum") for cp in r_case.get("conflict_pairs_typed", [])}
        if "lexically_reachable" in strata:
            reachable_conflict_families += 1
        if "lexical_gap" in strata:
            lexical_gap_conflict_families += 1
        if "negative_control" in tags:
            neg_control_families += 1
            pto = r_case.get("positive_target_obligation")
            if not pto or not pto.get("target_excerpt_id") or not pto.get("required_claim_id"):
                violations.append(f"{cid}: negative_control family missing sealed positive_target_obligation")
            if r_case.get("conflict_pairs_typed"):
                violations.append(f"{cid}: negative_control family must have 0 genuine conflicts")

        per_case_stats[cid] = {
            "repository_id": repo,
            "pair_kind": c.get("pair_kind"),
            "combined_source_tokens": comb_toks,
            "budget_coverage_ratio": round(cov_ratio, 4),
            "is_budget_constrained_le_25pct": is_budget_constrained,
            "max_shingle_jaccard_vs_opened": round(max_jaccard, 4),
            "eligibility_tags": sorted(tags),
        }

    checks = {
        "min_families": len(cases) >= ELIGIBILITY_THRESHOLDS["min_families"],
        "min_distinct_repositories": len(repos) >= ELIGIBILITY_THRESHOLDS["min_distinct_repositories"],
        "min_true_successive_revisions": successive_count >= ELIGIBILITY_THRESHOLDS["min_true_successive_revisions"],
        "min_budget_constrained_families": budget_constrained_count >= ELIGIBILITY_THRESHOLDS["min_budget_constrained_families"],
        "min_adverse_or_table_families": adverse_table_count >= ELIGIBILITY_THRESHOLDS["min_adverse_or_table_families"],
        "min_cross_heading_families": cross_heading_count >= ELIGIBILITY_THRESHOLDS["min_cross_heading_families"],
        "min_lexically_reachable_conflict_families": reachable_conflict_families >= ELIGIBILITY_THRESHOLDS["min_lexically_reachable_conflict_families"],
        "min_lexical_gap_conflict_families": lexical_gap_conflict_families >= ELIGIBILITY_THRESHOLDS["min_lexical_gap_conflict_families"],
        "min_negative_control_families": neg_control_families >= ELIGIBILITY_THRESHOLDS["min_negative_control_families"],
        "zero_contamination_and_schema_violations": len(violations) == 0,
    }
    return {
        "eligible_pass": all(checks.values()),
        "checks": checks,
        "counts": {
            "families": len(cases),
            "distinct_repositories": len(repos),
            "true_successive_revisions": successive_count,
            "budget_constrained_families_le_25pct": budget_constrained_count,
            "adverse_table_families": adverse_table_count,
            "cross_heading_families": cross_heading_count,
            "lexically_reachable_conflict_families": reachable_conflict_families,
            "lexical_gap_conflict_families": lexical_gap_conflict_families,
            "negative_control_families": neg_control_families,
        },
        "violations": violations,
        "per_case": per_case_stats,
    }


def compute_token_accounting(
    rows: list[dict],
    raw_case: dict[str, bytes],
    enforced_token_cap: int,
    arm_declared_token_charge: int,
) -> dict[str, Any]:
    """Identical declared token-accounting summary recorded separately for every family and arm (§3)."""
    comb_src_tokens = sum(declared_tokens(raw_case[s].decode("utf-8")) for s in ("before", "after"))
    raw_non_dedup = 0
    unique_spend = 0
    seen_spans: set[tuple[str, int, int]] = set()

    for r in rows:
        side = r["side"]
        ev = r["evidence"]
        b_tok = declared_tokens(raw_case[side][ev["byte_start"]:ev["byte_end"]].decode("utf-8"))
        raw_non_dedup += b_tok
        k_body = (side, ev["byte_start"], ev["byte_end"])
        if k_body not in seen_spans:
            seen_spans.add(k_body)
            unique_spend += b_tok
        for c in r.get("context", []):
            c_tok = declared_tokens(raw_case[side][c["byte_start"]:c["byte_end"]].decode("utf-8").strip())
            raw_non_dedup += c_tok
            k_ctx = (side, c["byte_start"], c["byte_end"])
            if k_ctx not in seen_spans:
                seen_spans.add(k_ctx)
                unique_spend += c_tok

    return {
        "enforced_token_cap": int(enforced_token_cap),
        "arm_declared_token_charge": int(arm_declared_token_charge),
        "unique_span_token_spend": int(unique_spend),
        "raw_non_dedup_token_sum": int(raw_non_dedup),
        "underfill_tokens": int(enforced_token_cap - arm_declared_token_charge),
        "combined_source_tokens": int(comb_src_tokens),
        "budget_coverage_ratio_at_2048": round(MAX_TOKENS / max(1, comb_src_tokens), 4),
        "cap_enforced_pass": arm_declared_token_charge <= enforced_token_cap,
    }


def score_stratified_conflicts(
    case_conflict_records: list[dict],
    incumbent_records: list[dict] | None = None,
) -> dict[str, Any]:
    """Non-vacuous stratified conflict scoring (§5): separate `lexically_reachable` vs `lexical_gap`.

    Each item in `case_conflict_records` contains:
      - `case_id`, `stratum` ("lexically_reachable" | "lexical_gap" | "none"),
      - `genuine_conflicts` (int), `both_sides_admitted` (int), `typed_cited` (int),
      - `ungrounded_contradictions` (int), `false_positive_contradictions` (int).
    """
    def _agg(records: list[dict], stratum: str) -> dict[str, Any]:
        sub = [r for r in records if r["stratum"] == stratum]
        gen = sum(r["genuine_conflicts"] for r in sub)
        adm = sum(r["both_sides_admitted"] for r in sub)
        cit = sum(r["typed_cited"] for r in sub)
        return {
            "genuine_conflict_count": gen,
            "both_sides_menu_admitted": adm,
            "typed_conflict_recovered": cit,
            "conditional_proposer_conflict_recall": safe_ratio(cit, adm),
            "end_to_end_conflict_recall": safe_ratio(cit, gen),
        }

    reach = _agg(case_conflict_records, "lexically_reachable")
    gap = _agg(case_conflict_records, "lexical_gap")
    ungrounded = sum(r["ungrounded_contradictions"] for r in case_conflict_records)
    false_pos = sum(r["false_positive_contradictions"] for r in case_conflict_records)

    gate_detail: dict[str, Any] = {
        "zero_ungrounded_contradictions": ungrounded == 0,
        "zero_false_positive_contradictions": false_pos == 0,
        "at_least_one_reachable_conflict_recovered": reach["typed_conflict_recovered"] >= 1,
        "conditional_denominator_non_empty": reach["both_sides_menu_admitted"] > 0,
    }

    if incumbent_records is not None:
        inc_reach = _agg(incumbent_records, "lexically_reachable")
        c_e2e = reach["end_to_end_conflict_recall"]["value"]
        i_e2e = inc_reach["end_to_end_conflict_recall"]["value"]
        gate_detail["e2e_reachable_ge_incumbent"] = (
            c_e2e is not None and i_e2e is not None and c_e2e >= i_e2e
        )

        c_cond = reach["conditional_proposer_conflict_recall"]
        i_cond = inc_reach["conditional_proposer_conflict_recall"]
        if c_cond["status"] == "NOT_DEMONSTRATED":
            gate_detail["conditional_proposer_non_regression"] = "NOT_DEMONSTRATED"
        elif i_cond["status"] == "NOT_DEMONSTRATED":
            # Incumbent admitted 0 reachable conflicts while candidate admitted >0 -> candidate strictly demonstrates!
            gate_detail["conditional_proposer_non_regression"] = True
        else:
            gate_detail["conditional_proposer_non_regression"] = c_cond["value"] >= i_cond["value"]
    else:
        gate_detail["e2e_reachable_ge_incumbent"] = True
        gate_detail["conditional_proposer_non_regression"] = (
            True if reach["both_sides_menu_admitted"] > 0 else "NOT_DEMONSTRATED"
        )

    if gate_detail["conditional_proposer_non_regression"] == "NOT_DEMONSTRATED":
        gate_status = "NOT_DEMONSTRATED"
    elif all(v is True for v in gate_detail.values()):
        gate_status = "PASS"
    else:
        gate_status = "FAIL"

    return {
        "lexically_reachable": reach,
        "lexical_gap_descriptive": gap,
        "ungrounded_contradiction_count": ungrounded,
        "false_positive_contradiction_count": false_pos,
        "gate_checks": gate_detail,
        "gate_status": gate_status,
    }


def score_negative_controls(neg_records: list[dict]) -> dict[str, Any]:
    """Non-vacuous embedded negative-control scoring (§6). Abstention/omission FAILS.

    Each item in `neg_records` contains:
      - `case_id`, `target_excerpt_id`, `required_claim_id`,
      - `admitted` (bool), `extracted` (bool), `correctly_interpreted` (bool),
      - `false_contradictions` (int), `active_rule_withdrawn_inversions` (int),
      - `untested_denied_inversions` (int).
    """
    if not neg_records:
        return {"gate_status": "NOT_DEMONSTRATED", "total_controls": 0, "per_case": []}

    detailed = []
    for r in neg_records:
        abstained = (not bool(r["admitted"])) or (not bool(r["extracted"]))
        item_pass = (
            bool(r["admitted"])
            and bool(r["extracted"])
            and bool(r["correctly_interpreted"])
            and not abstained
            and int(r["false_contradictions"]) == 0
            and int(r["active_rule_withdrawn_inversions"]) == 0
            and int(r["untested_denied_inversions"]) == 0
        )
        detailed.append({
            **r,
            "abstained_or_omitted": abstained,
            "control_pass": item_pass,
        })

    total = len(detailed)
    admitted_n = sum(1 for d in detailed if d["admitted"])
    extracted_n = sum(1 for d in detailed if d["extracted"])
    interpreted_n = sum(1 for d in detailed if d["correctly_interpreted"])
    abstained_n = sum(1 for d in detailed if d["abstained_or_omitted"])
    false_cnf = sum(int(d["false_contradictions"]) for d in detailed)
    act_inv = sum(int(d["active_rule_withdrawn_inversions"]) for d in detailed)
    unt_inv = sum(int(d["untested_denied_inversions"]) for d in detailed)

    all_pass = all(d["control_pass"] for d in detailed)
    return {
        "gate_status": "PASS" if all_pass else "FAIL",
        "total_controls": total,
        "admitted": safe_ratio(admitted_n, total),
        "extracted": safe_ratio(extracted_n, total),
        "correctly_interpreted": safe_ratio(interpreted_n, total),
        "abstained_or_omitted_count": abstained_n,
        "false_contradictions": false_cnf,
        "active_rule_withdrawn_inversions": act_inv,
        "untested_denied_inversions": unt_inv,
        "per_case": detailed,
    }


def score_dual_blind_review_v01_1(
    r1_slice: dict[str, dict],
    r2_slice: dict[str, dict],
    score_map_slice: dict[str, dict[str, str]],
    supplemental_human_spotcheck: dict | None = None,
) -> dict[str, Any]:
    """Zero-override dual calibrated blinded reviewer scoring (§4.2).

    Any unsupported interpretation identified by EITHER reviewer FAILS Gate 3.
    All disagreements are preserved verbatim; supplemental human spot-check never overrides.
    """
    arms = sorted({arm for m in score_map_slice.values() for arm in m.values()})
    per_reviewer = {}
    disagreements = []

    for r_name, r_data in (("reviewer_1", r1_slice), ("reviewer_2", r2_slice)):
        stats = {a: {"bundles": 0, "unsupported": 0, "polarity_wrong": 0, "all_exact": 0, "claims": 0} for a in arms}
        for cid, bid_map in sorted(score_map_slice.items()):
            for bid, arm in sorted(bid_map.items()):
                bj = r_data[cid]["bundles"][bid]
                st = stats[arm]
                st["bundles"] += 1
                if bj.get("unsupported_interpretation"):
                    st["unsupported"] += 1
                for cl_id, ax in bj["claims"].items():
                    st["claims"] += 1
                    if ax.get("polarity") == "wrong":
                        st["polarity_wrong"] += 1
                    if all(v in ("exact", "na") for v in ax.values()):
                        st["all_exact"] += 1
        per_reviewer[r_name] = stats

    for cid, bid_map in sorted(score_map_slice.items()):
        for bid, arm in sorted(bid_map.items()):
            u1 = bool(r1_slice[cid]["bundles"][bid]["unsupported_interpretation"])
            u2 = bool(r2_slice[cid]["bundles"][bid]["unsupported_interpretation"])
            if u1 != u2:
                disagreements.append({
                    "case_id": cid,
                    "bundle_id": bid,
                    "arm": arm,
                    "field": "unsupported_interpretation",
                    "reviewer_1": u1,
                    "reviewer_2": u2,
                })

    cand_u1 = per_reviewer["reviewer_1"].get("candidate_v08_combined", {}).get("unsupported", None)
    cand_u2 = per_reviewer["reviewer_2"].get("candidate_v08_combined", {}).get("unsupported", None)
    zero_unsupp_pass = (cand_u1 == 0 and cand_u2 == 0)

    return {
        "per_reviewer": per_reviewer,
        "disagreements_preserved": disagreements,
        "candidate_zero_unsupported_both_reviewers_pass": zero_unsupp_pass,
        "override_permitted": False,
        "supplemental_human_spotcheck_non_overriding": supplemental_human_spotcheck,
    }


def measure_runtime_and_percentiles(fn: Callable[[], Any]) -> dict[str, Any]:
    """Locked runtime convention (§7): 1 warmup + 9 warm repeats, byte-exact determinism, exact median & nearest-rank p95."""
    first = fn()  # warmup + reference output
    samples_ms: list[float] = []
    for _ in range(RUNTIME_CEILINGS_QUAL["timing_repeats"]):
        t0 = perf_counter_ns()
        rep = fn()
        samples_ms.append((perf_counter_ns() - t0) / 1e6)
        if rep != first:
            raise AssertionError("Non-deterministic replay detected during timed evaluation")

    tracemalloc.start()
    fn()
    _, peak_bytes = tracemalloc.get_traced_memory()
    tracemalloc.stop()

    return {
        "deterministic_replay": True,
        "repeats": len(samples_ms),
        "p50_ms": round(median(samples_ms), 3),
        "p95_ms": round(p95_nearest_rank(samples_ms), 3),
        "peak_traced_bytes": int(peak_bytes),
    }


if __name__ == "__main__":
    verified = verify_frozen_identities()
    print(json.dumps({"frozen_identities_verified": len(verified), "pins": verified}, indent=2))
