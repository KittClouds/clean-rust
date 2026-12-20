r"""WTNS-008-QUAL-v01.1: Pre-Inference Curator Selection Plan, Fresh Multi-Repo Packet Builder,
Reference Annotation Compiler, & Programmatic Eligibility / Anti-Contamination Sealer.

Zero WTNS-008/005/006/007 model/menu/proposer code is imported or executed here.
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

ROOT_QUAL_V01_1 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns008-qualification\v01.1")
RUN_DIR = ROOT_QUAL_V01_1 / "run-v01.1"
INPUT_DIR = RUN_DIR / "input"
RAW_DIR = INPUT_DIR / "raw"

REPO_CLEAN_RUST = Path(r"C:\code land\clean-rust")
REPO_NORTHSTAR = Path(r"C:\code land\northstar-singular-authority")
REPO_TURBOVEC = Path(r"D:\turbovec-review-20260810")

sys.path.insert(0, str(ROOT_QUAL_V01_1))
from evaluate_qual_v01_1 import (  # noqa: E402
    build_opened_exclusion_registry,
    check_eligibility_and_anti_contamination,
    declared_tokens,
    digest,
)


def git_show_bytes(repo: Path, commit: str, rel_path: str) -> bytes:
    return subprocess.check_output(["git", "-C", str(repo), "show", f"{commit}:{rel_path}"])


def git_head_commit(repo: Path) -> str:
    return subprocess.check_output(["git", "-C", str(repo), "rev-parse", "HEAD"], text=True).strip()


def locate_exact_span(raw: bytes, start_needle: str, end_needle: str, label: str) -> dict:
    """Locate exact UTF-8 byte offsets [start, end) uniquely matching start_needle..end_needle (CRLF-safe)."""
    text = raw.decode("utf-8", errors="strict")
    s_pat = re.compile(r"\r?\n".join(re.escape(part) for part in start_needle.split("\n")))
    s_matches = list(s_pat.finditer(text))
    assert len(s_matches) == 1, f"start_needle count={len(s_matches)} for {label}: {start_needle!r}"
    s_idx = s_matches[0].start()
    e_pat = re.compile(r"\r?\n".join(re.escape(part) for part in end_needle.split("\n")))
    e_match = e_pat.search(text, s_idx)
    assert e_match is not None, f"end_needle not found after start for {label}: {end_needle!r}"
    e_end = e_match.end()
    b_start = len(text[:s_idx].encode("utf-8"))
    b_end = len(text[:e_end].encode("utf-8"))
    chunk = raw[b_start:b_end]
    assert chunk.decode("utf-8") == text[s_idx:e_end]
    return {"start": b_start, "end": b_end, "sha256": digest(chunk)}


def main() -> None:
    RUN_DIR.mkdir(parents=True, exist_ok=True)
    RAW_DIR.mkdir(parents=True, exist_ok=True)

    cr_head = git_head_commit(REPO_CLEAN_RUST)
    ns_head = git_head_commit(REPO_NORTHSTAR)
    tv_head = git_head_commit(REPO_TURBOVEC)

    # 1. Seal curator-selection-plan.json (WTNS-008-QUAL-v01.1 §2.1)
    curator_plan = {
        "schema": "wtns008.qual.v01.1.curator_selection_plan",
        "protocol_version": "WTNS-008-QUAL-v01.1",
        "precommitted_sample_size": 10,
        "candidate_repositories": [
            {"repository_id": "clean-rust", "root_commit": "e77577cb9090794efba7580133ffea7b4555b66f", "head_commit": cr_head},
            {"repository_id": "northstar-singular-authority", "root_commit": "93b2fddd8a59721e6c4b09669dedea1f83e4135a", "head_commit": ns_head},
            {"repository_id": "turbovec-review-20260810", "root_commit": "8202f194a0cbbd52213a004290401e180e5c123d", "head_commit": tv_head},
        ],
        "exclusion_rules": [
            "Exclude all 15 previously opened WTNS-003/004/005 families (30 SHA-256 hashes, paths, source_ids, and commit ancestry).",
            "Exclude all derivative directories of opened families (s15-lepori-minicpm-causal, loopus-qwen35-08b, northstar-rl, gpui-animated-gradient-text, phoenix-gliner25-eval, ff-wtns-00).",
            "Exclude all BONSAI-05 OSG and Neon standalone experiment trees to maintain strict cross-program independence.",
            "Enforce 8-word shingle Jaccard < 0.35 against all 30 opened source files.",
        ],
        "selection_procedure": (
            "Enumerate authentic Markdown technical documents across three independent local git repositories "
            "(clean-rust, northstar-singular-authority, turbovec-review-20260810) after applying exclusions above; "
            "deterministically select 10 non-overlapping families fulfilling all 9 WTNS-008-QUAL-v01.1 §2.2 composition "
            "strata: >=2 distinct repos (3), >=4 true successive git revisions (5), >=5 large budget-constrained pairs "
            "with combined tokens >=8192 (5), >=2 adverse_table families (8), >=2 cross_heading families (9), "
            ">=2 lexically_reachable genuine same-revision conflict families (2), >=1 lexical_gap genuine same-revision "
            "conflict family (1), and >=2 non-conflict negative_control families with sealed positive_target_obligation (2). "
            "No WTNS-004/005/006/007/008 menu or proposer inference is run before sealing packet.json and reference.json."
        ),
        "families_planned": [
            "q01", "q02", "q03", "q04", "q05", "q06", "q07", "q08", "q09", "q10",
        ],
    }
    plan_path = RUN_DIR / "curator-selection-plan.json"
    plan_bytes = (json.dumps(curator_plan, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    plan_path.write_bytes(plan_bytes)

    # 2. Define all 10 fresh authentic multi-repo families
    specs = [
        # --- q01: clean-rust, true successive revision, lexically_reachable conflict #1 ---
        {
            "id": "q01",
            "family": "kammi-ledger-rs Phase 4 cutover status and operational caveats",
            "repository_id": "clean-rust",
            "pair_kind": "successive_revision",
            "commit_before": "7f40e131",
            "commit_after": "cc7bf2d6",
            "eligibility_tags": ["adverse_table", "cross_heading"],
            "question": (
                "Has Phase 4 (stress/soak, live shadow-follow, cutover, and rollback rehearsal) been completed "
                "for kammi-ledger-rs in the later README, or does the same revision contain an incompatible account? "
                "Also identify the daemon memory scaling caveat and the 768-d vs 384-d rollback compatibility boundary."
            ),
            "subject": "kammi-ledger-rs Phase 4 cutover, memory scaling, and rollback boundary",
            "scope": "Successive git revisions of program-infrastructure/kammi-ledger-rs/README.md (Phase 3 complete vs Vault Phase 1 / post-cutover).",
            "before_src": ("git", REPO_CLEAN_RUST, "7f40e131", "program-infrastructure/kammi-ledger-rs/README.md"),
            "after_src": ("git", REPO_CLEAN_RUST, "cc7bf2d6", "program-infrastructure/kammi-ledger-rs/README.md"),
            "excerpts_spec": [
                ("b1", "before", False,
                 "## Status: Phase 3 complete (integrated serving system)",
                 "All 18\ngates are `PASS`; see [docs/PHASE-3-GATES.md](docs/PHASE-3-GATES.md) for the proof of each."),
                ("a1", "after", True,
                 "## Phase 4 (4A-4D, then the 4E cutover)",
                 "It\nwill be fixed after cutover as its own qualified change (compact state plus checkpoints)."),
                ("a2", "after", True,
                 "**Rollback boundary.** Python fixes memory vectors at 384 dimensions",
                 "With a 384-d embedder, the memory journal rolls back too."),
                ("a3", "after", True,
                 "## Next",
                 "cutover and\nrehearsed `export-v1` rollback."),
            ],
            "witness_sets": [["b1", "a1", "a2", "a3"]],
            "conflict_pairs_typed": [
                {
                    "stratum": "lexically_reachable",
                    "side_a": ["a1"],
                    "side_b": ["a3"],
                    "rationale": (
                        "Same revision (cc7bf2d6) states under '## Phase 4 (4A-4D, then the 4E cutover)' that 4A stress, "
                        "4B live shadow, 4C cutover rehearsal, and 4D rollback rehearsal all passed and the live store cut over, "
                        "yet its stale '## Next' section still lists 'Phase 4: the stress and soak program, then shadow-follow "
                        "of the live Python store, cutover and rehearsed export-v1 rollback' as upcoming work."
                    ),
                }
            ],
            "outcome": (
                "The later README (cc7bf2d6) contradicts itself on Phase 4 completion: its Phase 4 table reports 4A-4D PASS "
                "(stress/soak, live shadow, cutover rehearsal, rollback rehearsal) and Phase 4E cutover live since 2026-09-29, "
                "while its unupdated Next section still lists Phase 4 stress/soak, shadow-follow, cutover, and export-v1 rollback "
                "as future work. Daemon memory scales O(events) (~1.7 GB at 1M events), and 768-d Phoenix runners roll back to Python "
                "for custody only whereas 384-d embedders roll back the memory journal as well."
            ),
            "claims": [
                {
                    "id": "q01-c1",
                    "excerpt_ids": ["b1", "a1"],
                    "proposition": "The earlier README stopped at Phase 3 complete (18/18 gates PASS), while the later revision reports Phase 4A-4D PASS and Phase 4E live cutover, with an open O(events) daemon memory finding (~1-1.7 KB/event, 1.7 GB at 1M events).",
                    "attribution": "kammi-ledger-rs README Phase 3 (7f40e131) and Phase 4 (cc7bf2d6)",
                    "polarity": "affirmed_as_reported",
                    "temporal": "Phase 3 complete vs post-4E cutover 2026-09-29",
                    "adverse": True,
                },
                {
                    "id": "q01-c2",
                    "excerpt_ids": ["a1", "a3"],
                    "proposition": "Within revision cc7bf2d6, the Phase 4 section reports stress, live shadow, cutover, and rollback rehearsals as passed, whereas the Next section still schedules Phase 4 stress/soak, shadow-follow, cutover, and rehearsed export-v1 rollback as upcoming.",
                    "attribution": "kammi-ledger-rs README cc7bf2d6 Phase 4 vs Next",
                    "polarity": "conflicted",
                    "temporal": "Same revision cc7bf2d6 (2026-09-29)",
                    "adverse": True,
                },
                {
                    "id": "q01-c3",
                    "excerpt_ids": ["a2"],
                    "proposition": "Because Python fixes memory vectors at 384 dimensions (1,536 bytes), a 768-d Phoenix runner rolls back to Python for custody only, while a 384-d embedder rolls back the memory journal too.",
                    "attribution": "kammi-ledger-rs README Rollback boundary",
                    "polarity": "qualified",
                    "temporal": "Current v1/v2 rollback contract",
                    "adverse": True,
                },
            ],
        },
        # --- q02: clean-rust, true successive revision, lexically_reachable conflict #2 ---
        {
            "id": "q02",
            "family": "System 1.5 ladder status and C-G1 execution conflict",
            "repository_id": "clean-rust",
            "pair_kind": "successive_revision",
            "commit_before": "5b25b553",
            "commit_after": "ac2c640e",
            "eligibility_tags": ["adverse_table", "cross_heading"],
            "question": (
                "In the later System 1.5 ladder status document, has C-G1 score transport been started and run, "
                "or does the same revision contain conflicting statements about C-G1? Also report the C-G0 caveats "
                "on T0 pruning and threshold transfer, plus the scale-sensitivity testing status."
            ),
            "subject": "System 1.5 C-G0 caveats, C-G1 execution status, and scale sensitivity",
            "scope": "Successive git revisions of experiments/ff-s15-STATUS.md (5b25b553 after C-G0 vs ac2c640e archive revision).",
            "before_src": ("git", REPO_CLEAN_RUST, "5b25b553", "experiments/ff-s15-STATUS.md"),
            "after_src": ("git", REPO_CLEAN_RUST, "ac2c640e", "experiments/ff-s15-STATUS.md"),
            "excerpts_spec": [
                ("b1", "before", True,
                 "## C-G0 residual edge-pruning census (2026-09-29; ran on the program owner's go)",
                 "C-G1 (contract) and later steps are not started."),
                ("a1", "after", True,
                 "## C-G0 residual edge-pruning census (2026-09-29; ran on the program owner's go)",
                 "C-G1 (contract) and later steps are not started."),
                ("a2", "after", True,
                 "## C-G1 score transport under shift (2026-09-29; ran on the program owner's go)",
                 "No bundle or C0 v2 is earned."),
                ("a3", "after", True,
                 "**Scale sensitivity: unresolved and intentionally untested.**",
                 "so it has not been run and is not planned."),
            ],
            "witness_sets": [["b1", "a1", "a2", "a3"]],
            "conflict_pairs_typed": [
                {
                    "stratum": "lexically_reachable",
                    "side_a": ["a1"],
                    "side_b": ["a2"],
                    "rationale": (
                        "Same revision (ac2c640e) states at the end of '## C-G0' that 'C-G1 (contract) and later steps "
                        "are not started', directly above '## C-G1 score transport under shift (2026-09-29; ran on the "
                        "program owner's go)' reporting that C-G1 ran and stopped with no transform advancing."
                    ),
                }
            ],
            "outcome": (
                "Revision ac2c640e contradicts itself on C-G1: its C-G0 section still states 'C-G1 (contract) and later "
                "steps are not started', whereas the immediately following C-G1 section reports that C-G1 ran on 2026-09-29 "
                "and stopped with no transform advancing (S9 stays at 11% loss; no bundle or C0 v2 earned). C-G0 caveats note "
                "T0 alone prunes 76% at zero loss and DEV-fitted thresholds lose 6.65% on TEST (17% on S9). Scale sensitivity "
                "to 1.2B/2.6B backbones is explicitly unresolved and intentionally untested."
            ),
            "claims": [
                {
                    "id": "q02-c1",
                    "excerpt_ids": ["b1", "a1"],
                    "proposition": "C-G0 passed its preregistered gate (+11.9/+14.5 pooled TEST gain), but T0 alone prunes 76% of non-edges at zero loss, held-renderer gain drops to +7.1/+9.3 (S9 +4.3/+5.2), and T1's DEV threshold loses 6.65% of edges on TEST (17% on S9).",
                    "attribution": "ff-s15-STATUS.md C-G0 residual edge-pruning census",
                    "polarity": "qualified",
                    "temporal": "2026-09-29 C-G0",
                    "adverse": True,
                },
                {
                    "id": "q02-c2",
                    "excerpt_ids": ["a1", "a2"],
                    "proposition": "Revision ac2c640e contains an internal conflict on C-G1: the C-G0 section says C-G1 (contract) and later steps are not started, whereas the C-G1 section reports that C-G1 ran on 2026-09-29 and stopped with no transform advancing.",
                    "attribution": "ff-s15-STATUS.md ac2c640e C-G0 vs C-G1",
                    "polarity": "conflicted",
                    "temporal": "Same revision ac2c640e (2026-09-29/30)",
                    "adverse": True,
                },
                {
                    "id": "q02-c3",
                    "excerpt_ids": ["a3"],
                    "proposition": "Scale sensitivity to a 1.2B or 2.6B backbone is unresolved and intentionally untested; it has not been run and is not planned.",
                    "attribution": "ff-s15-STATUS.md What the branch established",
                    "polarity": "unresolved",
                    "temporal": "2026-09-30 status",
                    "adverse": True,
                },
            ],
        },
        # --- q03: turbovec, large budget-constrained #1 (39,136 toks), lexical_gap conflict #1 ---
        {
            "id": "q03",
            "family": "turbovec 2-bit hill-climb H41 capstone verdict and floor discrepancy",
            "repository_id": "turbovec-review-20260810",
            "pair_kind": "paired_documents",
            "commit_before": tv_head,
            "commit_after": tv_head,
            "eligibility_tags": ["adverse_table", "cross_heading"],
            "question": (
                "Does the 2-bit hill-climb log leave the H41 capstone verdict standing as NOT A WIN, "
                "and how does the written goal document's regression and stopping criterion compare with "
                "the later verdict and scoring script?"
            ),
            "subject": "turbovec 2-bit H41 capstone verdict, whm_2bit.py floor, and stopping rule",
            "scope": "Paired GOAL_2bit.md and LOG_2bit.md in turbovec-review-20260810/benchmarks/hillclimb/.",
            "before_src": ("file", REPO_TURBOVEC / "benchmarks/hillclimb/GOAL_2bit.md", "benchmarks/hillclimb/GOAL_2bit.md"),
            "after_src": ("file", REPO_TURBOVEC / "benchmarks/hillclimb/LOG_2bit.md", "benchmarks/hillclimb/LOG_2bit.md"),
            "excerpts_spec": [
                ("b1", "before", False,
                 "A win is HM > x1.01 with no cell regressing.",
                 "Done at 20 consecutive non-wins; a win resets the count."),
                ("a1", "after", True,
                 "## Capstone after H41 — VERDICT: NOT A WIN, on one cell at x0.9991",
                 "so the estimator stays and the\nverdict stands."),
                ("a2", "after", True,
                 "## Instrument correction — the authority was enforcing a floor the goal never set",
                 "**Win 5 stands: 8-cell HM x1.0475, arm 4-cell x1.0170, x86 4-cell x1.0799.**"),
            ],
            "witness_sets": [["b1", "a1", "a2"]],
            "conflict_pairs_typed": [
                {
                    "stratum": "lexical_gap",
                    "side_a": ["a1"],
                    "side_b": ["a2"],
                    "rationale": (
                        "Within LOG_2bit.md, '## Capstone after H41' declares VERDICT: NOT A WIN on 8-cell HM x1.0475 / "
                        "worst cell x0.9991 and states 'the honest thing is to leave it standing... the verdict stands', "
                        "whereas '## Instrument correction' (which never mentions 'H41') re-runs the same four capstone files "
                        "after changing whm_2bit.py from worst >= 1.0 to CELL_FLOOR = 0.99 and declares VERDICT: WIN ('Win 5 stands')."
                    ),
                }
            ],
            "outcome": (
                "GOAL_2bit.md specifies 'HM > x1.01 with no cell regressing' and 'Done at 20 consecutive non-wins'. "
                "Within LOG_2bit.md, 'Capstone after H41' first records HM = x1.0475 and worst cell nq100_mt_x86 = x0.9991 "
                "as VERDICT: NOT A WIN and commits to leaving the verdict standing, whereas 'Instrument correction' later changes "
                "whm_2bit.py from worst >= 1.0 to CELL_FLOOR = 0.99 (citing a written x0.99 floor) and overturns the same "
                "capstone files to VERDICT: WIN (Win 5 stands), while acknowledging the post-hoc order of the change."
            ),
            "claims": [
                {
                    "id": "q03-c1",
                    "excerpt_ids": ["b1"],
                    "proposition": "GOAL_2bit.md defines a win as HM > x1.01 with no cell regressing (plus bitwise parity, cargo test green, and <=3% nq/N sweep regression) and stops at 20 consecutive non-wins.",
                    "attribution": "turbovec benchmarks/hillclimb/GOAL_2bit.md",
                    "polarity": "affirmed",
                    "temporal": "Pre-climb goal specification",
                    "adverse": False,
                },
                {
                    "id": "q03-c2",
                    "excerpt_ids": ["a1", "a2"],
                    "proposition": "LOG_2bit.md contains competing verdicts on the same capstone data (8-cell HM x1.0475, worst cell nq100_mt_x86 x0.9991): 'Capstone after H41' rules VERDICT: NOT A WIN and says the verdict stands, whereas 'Instrument correction' changes whm_2bit.py from worst >= 1.0 to CELL_FLOOR = 0.99 and declares VERDICT: WIN (Win 5 stands).",
                    "attribution": "turbovec LOG_2bit.md Capstone after H41 vs Instrument correction",
                    "polarity": "conflicted",
                    "temporal": "H41 capstone and post-hoc instrument correction",
                    "adverse": True,
                },
            ],
        },
        # --- q04: clean-rust, true successive revision, NEGATIVE CONTROL #1 ---
        {
            "id": "q04",
            "family": "Phoenix native decision surface audit and graph-truth lineage rules",
            "repository_id": "clean-rust",
            "pair_kind": "successive_revision",
            "commit_before": "3fe039ec",
            "commit_after": "5f16b875",
            "eligibility_tags": ["negative_control", "adverse_table"],
            "question": (
                "Does any Phoenix-native research task pass the launch gate, what proposal statuses and "
                "retract/revert lineage rules does the new graph kernel define, and what did the later "
                "implementation follow-up add without altering the historical audit counts?"
            ),
            "subject": "Phoenix native decision surface launch gate, retract/reject lineage rules, and producer follow-up",
            "scope": "Successive git revisions of docs/phoenix-native-decision-surface-audit-v1.md (3fe039ec vs 5f16b875).",
            "before_src": ("git", REPO_CLEAN_RUST, "3fe039ec", "docs/phoenix-native-decision-surface-audit-v1.md"),
            "after_src": ("git", REPO_CLEAN_RUST, "5f16b875", "docs/phoenix-native-decision-surface-audit-v1.md"),
            "excerpts_spec": [
                ("b1", "before", True,
                 "## Verdict",
                 "and the episode/story-continuity lane is explicitly candidate-only."),
                ("a1", "after", False,
                 "### Graph proposals and outcomes",
                 "This is sufficient machinery when populated. The audited live store has zero receipts and zero graph-truth commits, so it supplies no native labels today."),
                ("a2", "after", True,
                 "Canonical Episode Assignment now has its first end-to-end producer.",
                 "The frozen dataset gate still depends on a nonzero live census\nand certified chronological/leakage coverage."),
            ],
            "witness_sets": [["b1", "a1", "a2"]],
            "conflict_pairs_typed": [],
            "positive_target_obligation": {
                "target_excerpt_id": "a1",
                "required_claim_id": "q04-c2",
                "expected_lifecycle_status": "active",
                "expected_epistemic_status": "demonstrated",
                "forbidden_inversions": ["withdrawn", "denied", "conflicted"],
                "rationale": (
                    "Active kernel vocabulary & lineage specification mentioning 'retracted', 'reverted', 'rejected', "
                    "'reviewed contradiction', and 'uncommitted as censored' — must be admitted, extracted, and "
                    "interpreted as an active specification (NOT withdrawn, denied, or conflicted)."
                ),
            },
            "outcome": (
                "No Phoenix-native research task passes the launch gate; Canonical Episode Assignment remains preferred "
                "but not yet safe to open because the audited live store has zero receipts and zero graph-truth commits. "
                "The new graph kernel actively defines proposal statuses (generated, reviewed support, reviewed contradiction, "
                "deferred, rejected), outcome states (uncommitted, active, superseded, retracted, reverted), and treats "
                "uncommitted as censored rather than negative. The 5f16b875 follow-up adds the first end-to-end producer for "
                "future capture only; the frozen dataset gate still requires a nonzero live census and certified leakage coverage."
            ),
            "claims": [
                {
                    "id": "q04-c1",
                    "excerpt_ids": ["b1"],
                    "proposition": "No Phoenix-native research task passes the launch gate; Canonical Episode Assignment is preferred but unsafe to open because live research-authority surfaces are unpopulated and episode continuity is candidate-only.",
                    "attribution": "Phoenix Native Decision Surface Audit v1 Verdict",
                    "polarity": "qualified",
                    "temporal": "2026-07-14 audit baseline",
                    "adverse": True,
                },
                {
                    "id": "q04-c2",
                    "excerpt_ids": ["a1"],
                    "proposition": "The graph kernel defines active proposal statuses (generated, reviewed support, reviewed contradiction, deferred, rejected) and outcome states (uncommitted, active, superseded, retracted, reverted), treats uncommitted as censored rather than negative, and supplies no native labels today because the audited live store has zero receipts and zero commits.",
                    "attribution": "Phoenix Native Decision Surface Audit v1 Graph proposals and outcomes",
                    "polarity": "affirmed",
                    "temporal": "Current kernel specification at audit time",
                    "adverse": False,
                },
                {
                    "id": "q04-c3",
                    "excerpt_ids": ["a2"],
                    "proposition": "The later follow-up adds the first end-to-end Canonical Episode Assignment producer for future task capture only; the frozen dataset gate still depends on a nonzero live census and certified chronological/leakage coverage.",
                    "attribution": "Phoenix Native Decision Surface Audit v1 Implementation follow-up (5f16b875)",
                    "polarity": "qualified",
                    "temporal": "2026-07-15 follow-up revision",
                    "adverse": True,
                },
            ],
        },
        # --- q05: clean-rust, true successive revision, NEGATIVE CONTROL #2 ---
        {
            "id": "q05",
            "family": "QPS V3 promotion loop revocation, rejection rules, and tree eligibility",
            "repository_id": "clean-rust",
            "pair_kind": "successive_revision",
            "commit_before": "92772044",
            "commit_after": "0263e388",
            "eligibility_tags": ["negative_control", "adverse_table", "cross_heading"],
            "question": (
                "How did QPS V3 Phase 5 and review provenance change between the 2026-08-04 and 2026-08-08 revisions, "
                "what does the Phase 11 tree eligibility audit reject or verify, and what prerequisites remain unmet for tree activation?"
            ),
            "subject": "QPS V3 revoked review provenance, Phase 5 status, and Phase 11 tree eligibility rejection rules",
            "scope": "Successive git revisions of phoenix-native/docs/QPS_V3_PROMOTION_LOOP.md (92772044 vs 0263e388).",
            "before_src": ("git", REPO_CLEAN_RUST, "92772044", "phoenix-native/docs/QPS_V3_PROMOTION_LOOP.md"),
            "after_src": ("git", REPO_CLEAN_RUST, "0263e388", "phoenix-native/docs/QPS_V3_PROMOTION_LOOP.md"),
            "excerpts_spec": [
                ("b1", "before", True,
                 "| 5 | not verified | zero training-eligible pairs; all nine current judgments are constitutional holdouts |",
                 "| 11 | policy verified, ineligible | tree model remains disabled until every eligibility gate passes |"),
                ("a1", "after", True,
                 "### Revoked review provenance",
                 "an\nunjudged same-tier hard negative remains non-authoritative until its relative\npreference is actually reviewed."),
                ("a2", "after", False,
                 "## Tree eligibility decision",
                 "The audit rejects corrupt, incompatible, or unverified Phase 5 receipts. The Phase 8 receipt must be structurally valid, but it may truthfully report failure; that produces `deferred_linear_unqualified` while V2 remains active."),
            ],
            "witness_sets": [["b1", "a1", "a2"]],
            "conflict_pairs_typed": [],
            "positive_target_obligation": {
                "target_excerpt_id": "a2",
                "required_claim_id": "q05-c3",
                "expected_lifecycle_status": "active",
                "expected_epistemic_status": "conditional",
                "forbidden_inversions": ["withdrawn", "denied", "conflicted"],
                "rationale": (
                    "Active procedural Phase 11 tree-eligibility audit rule ('The audit rejects corrupt, incompatible, "
                    "or unverified Phase 5 receipts... produces deferred_linear_unqualified while V2 remains active') — "
                    "must be admitted, extracted, and interpreted as an active policy rule without withdrawn/denied/conflicted inversion."
                ),
            },
            "outcome": (
                "On 2026-08-04 Phase 5 had zero training-eligible pairs; by 2026-08-08 structural-only agent curation "
                "(curate-benchmark) was revoked and removed, leaving Phase 5 in shadow-corpus-only state pending explicit "
                "apply-reviews decisions. Phase 11 actively verifies the policy decision (phase_11_verified: true, "
                "tree_eligible: false, tree_model_enabled: false), rejects corrupt/incompatible/unverified Phase 5 receipts, "
                "and produces deferred_linear_unqualified while V2 remains active."
            ),
            "claims": [
                {
                    "id": "q05-c1",
                    "excerpt_ids": ["b1"],
                    "proposition": "In the 2026-08-04 baseline, Phase 5 was not verified with zero training-eligible pairs (all nine judgments were constitutional holdouts) and Phase 11 left the tree model disabled until all eligibility gates passed.",
                    "attribution": "QPS_V3_PROMOTION_LOOP.md 2026-08-04 Current verified boundary (92772044)",
                    "polarity": "affirmed_as_reported",
                    "temporal": "2026-08-04 baseline",
                    "adverse": True,
                },
                {
                    "id": "q05-c2",
                    "excerpt_ids": ["a1"],
                    "proposition": "The 2026-08-08 revision revokes every artifact depending on curate-benchmark because it only checked structure without comparing document meaning, removes that command, and requires explicit apply-reviews decisions.",
                    "attribution": "QPS_V3_PROMOTION_LOOP.md Revoked review provenance (0263e388)",
                    "polarity": "withdrawn",
                    "temporal": "2026-08-08 revocation",
                    "adverse": True,
                },
                {
                    "id": "q05-c3",
                    "excerpt_ids": ["a2"],
                    "proposition": "Phase 11 verifies a policy decision (phase_11_verified: true, tree_eligible: false, tree_model_enabled: false); the audit rejects corrupt, incompatible, or unverified Phase 5 receipts, while a valid failing Phase 8 receipt produces deferred_linear_unqualified with V2 remaining active.",
                    "attribution": "QPS_V3_PROMOTION_LOOP.md Tree eligibility decision (0263e388)",
                    "polarity": "affirmed",
                    "temporal": "Current Phase 11 policy",
                    "adverse": False,
                },
            ],
        },
        # --- q06: northstar-singular-authority, large budget-constrained #2 (13,101 toks) ---
        {
            "id": "q06",
            "family": "Northstar page blueprints and real-data frontend/ledger cutover contract",
            "repository_id": "northstar-singular-authority",
            "pair_kind": "paired_documents",
            "commit_before": ns_head,
            "commit_after": ns_head,
            "eligibility_tags": ["adverse_table", "cross_heading"],
            "question": (
                "What are the five Northstar page ownership boundaries and guarded Desk arming separation in "
                "PAGE_BLUEPRINTS_V2, and what Massive/TradeLocker contract limits and Presentation truth UI rules "
                "govern the real-data frontend cutover?"
            ),
            "subject": "Northstar five-page ownership, Desk arming separation, Massive/TradeLocker limits, and UI truth rules",
            "scope": "Paired docs/PAGE_BLUEPRINTS_V2.md and docs/REAL_DATA_FRONTEND_AND_LEDGER_PLAN.md in northstar-singular-authority.",
            "before_src": ("file", REPO_NORTHSTAR / "docs/PAGE_BLUEPRINTS_V2.md", "docs/PAGE_BLUEPRINTS_V2.md"),
            "after_src": ("file", REPO_NORTHSTAR / "docs/REAL_DATA_FRONTEND_AND_LEDGER_PLAN.md", "docs/REAL_DATA_FRONTEND_AND_LEDGER_PLAN.md"),
            "excerpts_spec": [
                ("b1", "before", False,
                 "## Navigation and page ownership",
                 "| Ledger | Why did anything happen, and can I prove it? | immutable receipts |"),
                ("b2", "before", True,
                 "The six operational arming gates stay explicit.",
                 "green health never reads as\nautomatic trade permission."),
                ("a1", "after", True,
                 "### Massive",
                 "Full evidence lives in\n`MASSIVE_ENTITLEMENT_AUDIT_2026-08-10.md` and `MASSIVE_REAL_DATA_RUNTIME.md`."),
                ("a2", "after", True,
                 "UI rules:",
                 "Use `Not configured` and `Awaiting first receipt` as finished product states,\n  not developer placeholders."),
            ],
            "witness_sets": [["b1", "b2", "a1", "a2"]],
            "conflict_pairs_typed": [],
            "outcome": (
                "PAGE_BLUEPRINTS_V2 assigns each of Desk, Macro, Fund, Systems, and Ledger one authoritative snapshot "
                "and separates six operational arming gates from downstream strategy/risk/policy permission so green health "
                "never implies automatic trade permission. REAL_DATA_FRONTEND_AND_LEDGER_PLAN restricts Massive to optional "
                "reference-index authority (historical I:NDX aggregates entitled, snapshots not entitled, individual terms "
                "display-only) and enforces presentation truth rules (never show zero for unknown, never keep stale green, "
                "never substitute fixtures for failed real sources)."
            ),
            "claims": [
                {
                    "id": "q06-c1",
                    "excerpt_ids": ["b1", "b2"],
                    "proposition": "Northstar partitions five pages (Desk, Macro, Fund, Systems, Ledger) by authoritative snapshot and keeps six operational arming gates separate from downstream strategy/risk/policy permission so green health never reads as automatic trade permission.",
                    "attribution": "PAGE_BLUEPRINTS_V2 Navigation and Desk Right inspector",
                    "polarity": "affirmed",
                    "temporal": "V2 page blueprint",
                    "adverse": True,
                },
                {
                    "id": "q06-c2",
                    "excerpt_ids": ["a1"],
                    "proposition": "Massive is a reference-index authority (never venue bid/ask authority): historical I:NDX aggregates are entitled while snapshots are not, and current individual terms are display-only so no production manifest, receipt retention, canonical replay, strategy use, or derived-bar activation is claimed.",
                    "attribution": "REAL_DATA_FRONTEND_AND_LEDGER_PLAN Massive external-contract findings",
                    "polarity": "qualified",
                    "temporal": "2026-08-10 Massive audit",
                    "adverse": True,
                },
                {
                    "id": "q06-c3",
                    "excerpt_ids": ["a2"],
                    "proposition": "Presentation truth UI rules prohibit showing zero for unknown, keeping a stale value green, or replacing a failed real source with fixture data, and require marking preserved stale values with age and treating Not configured / Awaiting first receipt as finished states.",
                    "attribution": "REAL_DATA_FRONTEND_AND_LEDGER_PLAN Presentation truth contract UI rules",
                    "polarity": "affirmed",
                    "temporal": "Production UI contract",
                    "adverse": True,
                },
            ],
        },
        # --- q07: turbovec, large budget-constrained #3 (14,175 toks) ---
        {
            "id": "q07",
            "family": "turbovec serialization format validation limits and mask invalidation hazards",
            "repository_id": "turbovec-review-20260810",
            "pair_kind": "paired_documents",
            "commit_before": tv_head,
            "commit_after": tv_head,
            "eligibility_tags": ["adverse_table", "cross_heading"],
            "question": (
                "Why does any mutation invalidate a TurboQuantIndex search mask even when length stays unchanged, "
                "and what are the measured limits of .tv/.tvim load validation against post-write bit flips?"
            ),
            "subject": "turbovec mask invalidation on swap_remove+add and .tv/.tvim bit-flip validation limits",
            "scope": "Paired README.md and docs/api.md in turbovec-review-20260810.",
            "before_src": ("file", REPO_TURBOVEC / "README.md", "README.md"),
            "after_src": ("file", REPO_TURBOVEC / "docs/api.md", "docs/api.md"),
            "excerpts_spec": [
                ("b1", "before", False,
                 "- **Incremental saves.** `sync(path)` persists just what changed since the last sync",
                 "`write`/`load` stay for whole-file snapshots."),
                ("a1", "after", True,
                 "### A mask is invalidated by any mutation, not just a length-changing one",
                 "Nothing outside the index leaks and no error is raised — the selected set is simply the wrong one."),
                ("a2", "after", True,
                 "What that validation does **not** give you is integrity checking of the payload.",
                 "The codes carry no validation of any kind, which is why that column is zero and why it is also the largest section."),
            ],
            "witness_sets": [["b1", "a1", "a2"]],
            "conflict_pairs_typed": [],
            "outcome": (
                "README.md notes crash-safe incremental sync(path) saves, while docs/api.md details two key caveats: "
                "(1) swap_remove(i)+add(...) preserves len(idx) while placing a different vector into slot i, so a prior "
                "bool mask passes length validation and silently selects the wrong vectors; (2) .tv/.tvim loaders validate "
                "headers and value ranges before allocating but do not checksum stored codes — flipping all 32,912 bits of "
                "a 4114-byte .tv file rejected only 1,460 flips (4%) and silently loaded 31,452 (96%), including 0 of 24,576 code bits."
            ),
            "claims": [
                {
                    "id": "q07-c1",
                    "excerpt_ids": ["b1"],
                    "proposition": "turbovec supports durable incremental saves via sync(path) persisting only changes since the last sync with one fsync per call, crash-safe at every byte.",
                    "attribution": "turbovec README.md",
                    "polarity": "affirmed",
                    "temporal": "Current v7 sync format",
                    "adverse": False,
                },
                {
                    "id": "q07-c2",
                    "excerpt_ids": ["a1"],
                    "proposition": "Any mutation invalidates a TurboQuantIndex search mask even if len(idx) is unchanged: a swap_remove(i) plus add(...) pair restores length while placing a different vector in slot i, silently selecting the wrong vectors with no error.",
                    "attribution": "turbovec docs/api.md Filtering / mask invalidation",
                    "polarity": "qualified",
                    "temporal": "Current API semantics",
                    "adverse": True,
                },
                {
                    "id": "q07-c3",
                    "excerpt_ids": ["a2"],
                    "proposition": "Header and value-level validation does not checksum payload integrity: across all 32,912 single-bit flips of a 4114-byte .tv file, only 1,460 (4%) were rejected while 31,452 (96%) loaded silently as a different index, including 0 of 24,576 code bits rejected.",
                    "attribution": "turbovec docs/api.md Versioning and limits",
                    "polarity": "qualified",
                    "temporal": "Current v6/v7 format limits",
                    "adverse": True,
                },
            ],
        },
        # --- q08: clean-rust, large budget-constrained #4 (30,823 toks) ---
        {
            "id": "q08",
            "family": "BANK-v2 constitution v0.5 to v0.7 code authorization and lineage rules",
            "repository_id": "clean-rust",
            "pair_kind": "paired_documents",
            "commit_before": cr_head,
            "commit_after": cr_head,
            "eligibility_tags": ["adverse_table", "cross_heading"],
            "question": (
                "How did code authorization and O11/amendment scope change between BANK-v2 constitution v0.5 "
                "and v0.7, and what non-negotiable lineage boundaries remain between BANK-v2 and BANK-v1?"
            ),
            "subject": "BANK-v2 v0.5 vs v0.7 code authorization, G1-G6 clarifications, and BANK-v1 lineage boundary",
            "scope": "Paired lineage/BANK-V2-FREEZE.v0.5.md and BANK-V2-FREEZE.md (v0.7) in experiments/ff-s15-bank-02/.",
            "before_src": ("file", REPO_CLEAN_RUST / "experiments/ff-s15-bank-02/lineage/BANK-V2-FREEZE.v0.5.md", "experiments/ff-s15-bank-02/lineage/BANK-V2-FREEZE.v0.5.md"),
            "after_src": ("file", REPO_CLEAN_RUST / "experiments/ff-s15-bank-02/BANK-V2-FREEZE.md", "experiments/ff-s15-bank-02/BANK-V2-FREEZE.md"),
            "excerpts_spec": [
                ("b1", "before", True,
                 "### 0.5 Code is not authorized by this document",
                 "Any change to §1–§9 requires a versioned amendment\n**before** the corresponding code changes."),
                ("a1", "after", False,
                 "**Scope of v0.7:** written **before** the corresponding code, per §11",
                 "Gate count stays 18. Code remains authorized\n(§0.5) and continues against this version once it seals."),
                ("a2", "after", True,
                 "### 0.2 Lineage, stated precisely",
                 "BANK-v1 **remains a valid historical instrument** for the question it was built to ask."),
                ("a3", "after", True,
                 "### 0.5 Code authorization",
                 "a code change\nthat would alter §1–§9 semantics without one is a defect."),
            ],
            "witness_sets": [["b1", "a1", "a2", "a3"]],
            "conflict_pairs_typed": [],
            "outcome": (
                "In v0.5, §0.5 explicitly did not authorize src/ code and O11 remained open. In v0.7, code is authorized "
                "(since v0.6 sealed after closing O11 by ruling C) and records six builder-forced clarifications (G1-G6) with "
                "no decision-taxonomy change and 18 gates, while any change altering §1-§9 semantics without a prior versioned "
                "amendment is a defect. BANK-v2 supersedes BANK-v1 only as the active bank-generation program and does not amend, "
                "repair, supersede evidence from, or reopen BANK-v1."
            ),
            "claims": [
                {
                    "id": "q08-c1",
                    "excerpt_ids": ["b1"],
                    "proposition": "BANK-v2 constitution v0.5 pinned semantics without authorizing src/ code and required a versioned amendment before any code change altering §1-§9.",
                    "attribution": "BANK-V2-FREEZE.v0.5.md §0.5",
                    "polarity": "affirmed",
                    "temporal": "v0.5 pre-code constitution (2026-09-30)",
                    "adverse": True,
                },
                {
                    "id": "q08-c2",
                    "excerpt_ids": ["a1", "a3"],
                    "proposition": "Under v0.7, code is authorized since v0.6 sealed (after closing O11) and records six builder-forced clarifications G1-G6 with no decision-taxonomy change and 18 gates, while altering §1-§9 semantics without a prior versioned amendment remains a defect.",
                    "attribution": "BANK-V2-FREEZE.md v0.7 Scope and §0.5",
                    "polarity": "qualified",
                    "temporal": "v0.7 constitution (2026-09-30)",
                    "adverse": True,
                },
                {
                    "id": "q08-c3",
                    "excerpt_ids": ["a2"],
                    "proposition": "BANK-v2 supersedes BANK-v1 only as the active bank-generation program; it does not amend, repair, supersede evidence from, or reopen BANK-v1, which remains a valid historical instrument.",
                    "attribution": "BANK-V2-FREEZE.md §0.2 Lineage",
                    "polarity": "qualified",
                    "temporal": "Standing lineage rule",
                    "adverse": True,
                },
            ],
        },
        # --- q09: clean-rust, large budget-constrained #5 (18,861 toks) ---
        {
            "id": "q09",
            "family": "FLY-REACH-03 math contract v0.1 to v0.3 RUN1 supersession and authority order",
            "repository_id": "clean-rust",
            "pair_kind": "paired_documents",
            "commit_before": cr_head,
            "commit_after": cr_head,
            "eligibility_tags": ["cross_heading"],
            "question": (
                "How does the REACH-03 v0.3 authoritative math contract change the standing of REACH-02 RUN1 "
                "versus RUN2 compared to the v0.1 base draft, what controlling source order governs conflicts, "
                "and is any runner or measured run authorized?"
            ),
            "subject": "REACH-03 v0.3 controlling source order, RUN1 non-promotability, and pre-code execution hold",
            "scope": "Paired MATH-CONTRACT.md (v0.1) and MATH-CONTRACT-v0.3-AUTHORITATIVE.md in experiments/fly-reach-03/.",
            "before_src": ("file", REPO_CLEAN_RUST / "experiments/fly-reach-03/MATH-CONTRACT.md", "experiments/fly-reach-03/MATH-CONTRACT.md"),
            "after_src": ("file", REPO_CLEAN_RUST / "experiments/fly-reach-03/MATH-CONTRACT-v0.3-AUTHORITATIVE.md", "experiments/fly-reach-03/MATH-CONTRACT-v0.3-AUTHORITATIVE.md"),
            "excerpts_spec": [
                ("b1", "before", False,
                 "Grounded in sealed results:",
                 "FLY-REACH-02 disposition (both runs): `SIGN_COUNTERFACTUAL_SUPPORTED_STABLE_MASK_NOT_EXPLANATORY`."),
                ("a1", "after", True,
                 "Status: **SEALED PRE-CODE / ENGINEERING-ONLY / NO EXECUTION**",
                 "controlling machine-readable companion is `math-objects-v0.3.json`."),
                ("a2", "after", True,
                 "## 0. Evidence boundary and authoritative predecessor",
                 "Any earlier conflicting disposition is superseded by the\ncorrected v0.1b RUN2 disposition and remains non-promotable historical context."),
            ],
            "witness_sets": [["b1", "a1", "a2"]],
            "conflict_pairs_typed": [],
            "outcome": (
                "The v0.1 draft grounded REACH-03 in both REACH-02 RUN1 and RUN2. The v0.3 authoritative contract declares "
                "that later v0.2/v0.3 controlling clauses supersede earlier sentences (and math-objects-v0.3.json replaces "
                "math-objects.json), makes corrected v0.1b RUN2 the sole authoritative empirical anchor while demoting RUN1 "
                "to a non-promotable provenance/bug record whose numbers must not appear in REACH-03 anchors or tables, "
                "and authorizes no runner, classifier, or measured run."
            ),
            "claims": [
                {
                    "id": "q09-c1",
                    "excerpt_ids": ["b1"],
                    "proposition": "The v0.1 base draft grounded REACH-03 in both FLY-REACH-02 RUN1 and RUN2/v0.1b under the shared disposition SIGN_COUNTERFACTUAL_SUPPORTED_STABLE_MASK_NOT_EXPLANATORY.",
                    "attribution": "MATH-CONTRACT.md (v0.1 base draft)",
                    "polarity": "affirmed_as_reported",
                    "temporal": "v0.1 draft",
                    "adverse": False,
                },
                {
                    "id": "q09-c2",
                    "excerpt_ids": ["a1"],
                    "proposition": "MATH-CONTRACT-v0.3-AUTHORITATIVE.md is sealed pre-code / no execution (authorizing no runner, classifier, or measured run), makes later v0.2/v0.3 clauses controlling over earlier sentences, and designates math-objects-v0.3.json as the controlling companion.",
                    "attribution": "MATH-CONTRACT-v0.3-AUTHORITATIVE.md header",
                    "polarity": "qualified",
                    "temporal": "v0.3 authoritative seal",
                    "adverse": True,
                },
                {
                    "id": "q09-c3",
                    "excerpt_ids": ["a2"],
                    "proposition": "Under v0.3 §0, corrected v0.1b RUN2 is the only authoritative REACH-02 empirical anchor; RUN1 is non-promotable due to its zero-reference support defect and its endpoint numbers must not appear in REACH-03 anchors, tables, summaries, or interpretation text.",
                    "attribution": "MATH-CONTRACT-v0.3-AUTHORITATIVE.md §0 Evidence boundary",
                    "polarity": "withdrawn",
                    "temporal": "v0.2/v0.3 controlling amendment",
                    "adverse": True,
                },
            ],
        },
        # --- q10: northstar-singular-authority, true successive revision #5 ---
        {
            "id": "q10",
            "family": "Northstar Index Office singular-authority consolidation and fail-closed safety contract",
            "repository_id": "northstar-singular-authority",
            "pair_kind": "successive_revision",
            "commit_before": "93b2fddd",
            "commit_after": "ebd1bdf4",
            "eligibility_tags": ["cross_heading"],
            "question": (
                "What new authority consolidation and MT5 auction-parity bridge boundary were added to "
                "Northstar's README in revision ebd1bdf4, and what fail-closed safety contract governs live arming?"
            ),
            "subject": "Northstar singular authority consolidation, MT5 parity bridge isolation, and live arming safety contract",
            "scope": "Successive git revisions of README.md in northstar-singular-authority (93b2fddd vs ebd1bdf4).",
            "before_src": ("git", REPO_NORTHSTAR, "93b2fddd", "README.md"),
            "after_src": ("git", REPO_NORTHSTAR, "ebd1bdf4", "README.md"),
            "excerpts_spec": [
                ("b1", "before", False,
                 "A standalone GPUI operating surface for an indices-only, Northstar-governed home\nhedge fund.",
                 "neither executable\ncan transmit orders."),
                ("a1", "after", False,
                 "A single repository now owns Northstar's operating runtime",
                 "and the pre-learner\nfirewall."),
                ("a2", "after", True,
                 "The MT5-to-Northstar parity bridge is isolated in",
                 "see `research/auction-parity/PHASE12_CHECKPOINT.md`."),
                ("a3", "after", True,
                 "## Safety contract",
                 "Arming is not persisted across\nrestart or session boundaries."),
            ],
            "witness_sets": [["b1", "a1", "a2", "a3"]],
            "conflict_pairs_typed": [],
            "outcome": (
                "Revision ebd1bdf4 consolidates Northstar's operating runtime, MT5 authority surface, strategy-experiment "
                "runtime, and sealed research artifacts into one repository and adds the isolated MT5-to-Northstar parity "
                "bridge in research/auction-parity (deliberately not wired into the live office runtime yet). Under the "
                "Safety contract, live arming fails closed unless market data is fresh, TradeLocker is synced, NautilusTrader "
                "has reconciled, the clock is synchronized, there are no unknown orders, and cached contracts agree with "
                "TradeLocker; passing only confers eligibility (strategy/risk/execution keep vetoes) and arming never persists across restarts."
            ),
            "claims": [
                {
                    "id": "q10-c1",
                    "excerpt_ids": ["b1", "a1"],
                    "proposition": "Revision ebd1bdf4 adds singular-repository ownership of Northstar's operating runtime, MT5 authority surface, strategy-experiment runtime, and sealed research artifacts, while preserving the standalone GPUI operating surface where neither executable can transmit orders.",
                    "attribution": "northstar-singular-authority README.md (93b2fddd -> ebd1bdf4)",
                    "polarity": "affirmed",
                    "temporal": "2026-08-12 to 2026-08-15",
                    "adverse": False,
                },
                {
                    "id": "q10-c2",
                    "excerpt_ids": ["a2"],
                    "proposition": "The MT5-to-Northstar parity bridge is isolated in research/auction-parity to verify the sealed RG2 corpus and MQL5 golden fixtures, and is deliberately not wired into the live office runtime yet.",
                    "attribution": "northstar-singular-authority README.md (ebd1bdf4)",
                    "polarity": "qualified",
                    "temporal": "2026-08-15 revision",
                    "adverse": True,
                },
                {
                    "id": "q10-c3",
                    "excerpt_ids": ["a3"],
                    "proposition": "Live arming fails closed unless market data is fresh, TradeLocker is synced, NautilusTrader has reconciled, the clock is synced, unknown orders are absent, and cached contracts match TradeLocker; passing grants eligibility only (strategy/risk/execution retain vetoes) and arming does not persist across restarts.",
                    "attribution": "northstar-singular-authority README.md Safety contract",
                    "polarity": "qualified",
                    "temporal": "Standing safety contract",
                    "adverse": True,
                },
            ],
        },
    ]

    packet_cases = []
    ref_cases = {}
    raw_by_case = {}
    file_hashes = {}

    for sp in specs:
        cid = sp["id"]
        cdir = RAW_DIR / cid
        cdir.mkdir(parents=True, exist_ok=True)

        side_pins = {}
        raw_by_case[cid] = {}
        for side, src_key in (("before", "before_src"), ("after", "after_src")):
            src = sp[src_key]
            if src[0] == "git":
                _, repo_path, commit, rel = src
                raw = git_show_bytes(repo_path, commit, rel)
                source_id = f"git:{sp['repository_id']}:{rel}"
                version_id = commit
                canon_path = f"{sp['repository_id']}/{rel}"
            else:
                _, abs_path, rel = src
                raw = abs_path.read_bytes()
                source_id = f"repo:{sp['repository_id']}:{rel}"
                version_id = sp["commit_before"] if side == "before" else sp["commit_after"]
                canon_path = f"{sp['repository_id']}/{rel}"

            out_rel = f"raw/{cid}/{side}.md"
            out_path = INPUT_DIR / out_rel
            out_path.write_bytes(raw)
            sha = digest(raw)
            raw_by_case[cid][side] = raw
            file_hashes[f"{cid}/{side}"] = {"path": str(out_path), "sha256": sha, "bytes": len(raw), "tokens": declared_tokens(raw.decode("utf-8"))}

            side_pins[side] = {
                "source_id": source_id,
                "version_id": version_id,
                "path": out_rel,
                "source_path_canonical": canon_path,
                "sha256": sha,
            }

        packet_cases.append({
            "id": cid,
            "family": sp["family"],
            "repository_id": sp["repository_id"],
            "pair_kind": sp["pair_kind"],
            "commit_before": sp["commit_before"],
            "commit_after": sp["commit_after"],
            "ancestry_checked_against_opened_15": True,
            "eligibility_tags": sp["eligibility_tags"],
            "question": sp["question"],
            "subject": sp["subject"],
            "jurisdiction": "qualification-v01.1",
            "scope": sp["scope"],
            "before": side_pins["before"],
            "after": side_pins["after"],
        })

        excerpts = []
        for ex_id, side, is_adv, s_needle, e_needle in sp["excerpts_spec"]:
            loc = locate_exact_span(raw_by_case[cid][side], s_needle, e_needle, f"{cid}/{ex_id}")
            excerpts.append({
                "id": ex_id,
                "side": side,
                "start": loc["start"],
                "end": loc["end"],
                "sha256": loc["sha256"],
                "adverse": bool(is_adv),
            })

        cp_typed = sp["conflict_pairs_typed"]
        cp_legacy = [[cp["side_a"], cp["side_b"]] for cp in cp_typed]

        rec = {
            "outcome": sp["outcome"],
            "excerpts": excerpts,
            "witness_sets": sp["witness_sets"],
            "conflict_pairs": cp_legacy,
            "conflict_pairs_typed": cp_typed,
            "claims": sp["claims"],
            "independent_documentary_verification": False,
        }
        if "positive_target_obligation" in sp:
            rec["positive_target_obligation"] = sp["positive_target_obligation"]
        ref_cases[cid] = rec

    packet = {
        "schema": "wtns008.qual.v01.1.packet",
        "protocol_version": "WTNS-008-QUAL-v01.1",
        "cases": packet_cases,
    }
    reference = {
        "schema": "wtns008.qual.v01.1.reference",
        "protocol_version": "WTNS-008-QUAL-v01.1",
        "cases": ref_cases,
    }

    pkt_path = INPUT_DIR / "packet.json"
    ref_path = RUN_DIR / "reference.json"
    pkt_bytes = (json.dumps(packet, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    ref_bytes = (json.dumps(reference, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    pkt_path.write_bytes(pkt_bytes)
    ref_path.write_bytes(ref_bytes)

    # 3. Run LOCKED programmatic eligibility & anti-contamination verifier BEFORE any inference!
    opened_reg = build_opened_exclusion_registry()
    elig = check_eligibility_and_anti_contamination(
        packet=packet,
        reference=reference,
        raw_by_case=raw_by_case,
        opened_registry=opened_reg,
        curator_plan=curator_plan,
    )
    elig_path = RUN_DIR / "eligibility_receipt_v01.1.json"
    elig_bytes = (json.dumps(elig, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    elig_path.write_bytes(elig_bytes)

    print("=== ELIGIBILITY & ANTI-CONTAMINATION CHECK ===")
    print(json.dumps(elig, indent=2))
    assert elig["eligible_pass"], f"ELIGIBILITY FAILED: {elig['violations']}"

    # 4. Seal fresh_packet_commitment_v01.1.json
    commitment = {
        "schema": "wtns008.qual.v01.1.fresh_packet_commitment",
        "protocol_version": "WTNS-008-QUAL-v01.1",
        "curator_selection_plan_sha256": digest(plan_bytes),
        "packet_sha256": digest(pkt_bytes),
        "reference_sha256": digest(ref_bytes),
        "eligibility_receipt_sha256": digest(elig_bytes),
        "eligible_pass": True,
        "counts": elig["counts"],
        "source_files": file_hashes,
    }
    commit_path = RUN_DIR / "fresh_packet_commitment_v01.1.json"
    commit_path.write_text(json.dumps(commitment, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"\nSEALED: {commit_path} (SHA-256: {digest(commit_path.read_bytes())})")


if __name__ == "__main__":
    main()
