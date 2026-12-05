#!/usr/bin/env python3
"""
OSG-03-G9 Step 3 & Step 4: Independent Fresh-Source Curation, Contamination Audit,
and Pre-Inference Packet Seal (36 independent documentary families across 12 strata
and 6 independent source repositories).

Zero WTNS-008 / OSG-03-G9 executable policies or binaries are imported or run here.
"""
from __future__ import annotations

import hashlib
import json
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

G9_DIR = Path(r"c:\code land\clean-rust\experiments\bonsai-05-osg\experiments\osg-03-g9")
FRESH_DIR = G9_DIR / "fresh_run"
INPUT_DIR = FRESH_DIR / "input"
RAW_DIR = INPUT_DIR / "raw"

REPO_NORTHSTAR = Path(r"c:\code land\northstar-singular-authority")
REPO_PHOENIX_STORY = Path(r"D:\phoenix-story-gate0-20261114")
REPO_TURBOVEC = Path(r"D:\turbovec-review-20260810")
REPO_CLEAN_RUST = Path(r"c:\code land\clean-rust")
REPO_ADAPTIVE = Path(r"c:\code land\adaptive-runtime-cleanroom-archive-20260920")
REPO_CRATES = list(Path(r"C:\Users\shuga\.cargo\registry\src").iterdir())[0]

WTNS_V01_1_INPUT = Path(
    r"c:\code land\clean-rust\experiments\ff-wtns-00\wtns008-qualification\v01.1\run-v01.1\input"
)


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def git_show_bytes(repo: Path, commit: str, rel: str) -> bytes:
    return subprocess.check_output(["git", "-C", str(repo), "show", f"{commit}:{rel}"])


def git_rev(repo: Path, ref: str = "HEAD") -> str:
    return subprocess.check_output(["git", "-C", str(repo), "rev-parse", ref], text=True).strip()[:8]


def load_spec_bytes(spec: tuple) -> tuple[bytes, str, str]:
    kind = spec[0]
    if kind == "git":
        _, repo_root, rev, rel = spec
        b = git_show_bytes(repo_root, rev, rel)
        resolved = git_rev(repo_root, rev)
        return b, resolved, f"git:{repo_root.name}:{rel}@{resolved}"
    if kind == "file":
        _, root, rel, ver = spec
        b = (root / rel).read_bytes()
        return b, ver, f"file:{root.name}:{rel}@{ver}"
    if kind == "controlled_stratum_b":
        _, repo_root, rev, rel, tail_injection = spec
        base = git_show_bytes(repo_root, rev, rel).decode("utf-8", errors="replace")
        perturbed = (base.rstrip() + "\n\n" + tail_injection.strip() + "\n").encode("utf-8")
        resolved = git_rev(repo_root, rev)
        return perturbed, f"{resolved}+ctrlB", f"controlled:{repo_root.name}:{rel}@{resolved}+ctrlB"
    raise ValueError(f"Unknown spec kind: {kind}")


def approx_toks(b: bytes) -> int:
    return len(re.findall(r"\w+|[^\w\s]", b.decode("utf-8", errors="replace")))


def main() -> int:
    RAW_DIR.mkdir(parents=True, exist_ok=True)

    # 36 unseen families across 12 strata (3 each) and 6 independent repositories (<= 7 per repo)
    families = [
        # === STRATUM A: Grounded Non-Conflict Assertions (2 positive, 1 adverse-caveated) ===
        {
            "id": "g9_01",
            "stratum": "A_GroundedNonConflict",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "crates-io-registry",
            "pair_kind": "release_docs_pair",
            "verif_avail": True,
            "expected_class": "SupportedCurrentAssertion",
            "subject": "axum 0.8.9 safety policy and async runtime compatibility",
            "question": "Does axum enforce unsafe-code prohibition in its README, and what minimum Rust version or runtime compatibility notes apply?",
            "before": ("file", REPO_CRATES, "axum-0.8.9/README.md", "axum-0.8.9"),
            "after": ("file", REPO_CRATES, "axum-0.8.9/README.md", "axum-0.8.9"),
        },
        {
            "id": "g9_02",
            "stratum": "A_GroundedNonConflict",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "adaptive-runtime-cleanroom",
            "pair_kind": "spec_to_graduation_pair",
            "verif_avail": True,
            "expected_class": "SupportedCurrentAssertion",
            "subject": "Adaptive runtime AR-00 graduation scope and cleanroom constraints",
            "question": "What cleanroom baseline status did AR-00 establish, and what scope limits govern the AR-00 graduation summary?",
            "before": ("file", REPO_ADAPTIVE, "adaptive-runtime/ar-00/README.md", "ar-00"),
            "after": ("file", REPO_ADAPTIVE, "adaptive-runtime/AR-00-GRADUATION.md", "ar-00-grad"),
        },
        {
            "id": "g9_03",
            "stratum": "A_GroundedNonConflict",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "northstar-singular-authority",
            "pair_kind": "impl_vs_checkpoint_pair",
            "verif_avail": True,
            "expected_class": "SupportedCurrentAssertion",
            "subject": "Northstar Phase 12 packed RG2 artifact isolation and caveats",
            "question": "Does Phase 12 maintain isolation from the main Northstar application crate while keeping MT5 as behavioral authority, and what adverse operational caveats remain open on C1?",
            "before": ("git", REPO_NORTHSTAR, "HEAD", "research/auction-parity/PHASE12_IMPLEMENTATION.md"),
            "after": ("git", REPO_NORTHSTAR, "HEAD", "research/auction-parity/PHASE12_CHECKPOINT.md"),
        },

        # === STRATUM B: Same-Scope Lifecycle Contradictions with Lexically Reachable Evidence ===
        {
            "id": "g9_04",
            "stratum": "B_LexicallyReachableConflict",
            "provenance_kind": "CONTROLLED_STRATUM_B_COUNTERFACTUAL",
            "repository_id": "northstar-singular-authority",
            "pair_kind": "controlled_contradiction_same_revision",
            "verif_avail": True,
            "expected_class": "ContradictedCurrentAssertion",
            "subject": "Northstar Phase 12 serving status vs unupdated Next schedule",
            "question": "Has Phase 12 serving reconstruction been completed in the checkpoint document, or does the same revision contain an incompatible account claiming Phase 12 has not started?",
            "before": ("git", REPO_NORTHSTAR, "393b022b", "research/auction-parity/PHASE12_IMPLEMENTATION.md"),
            "after": (
                "controlled_stratum_b",
                REPO_NORTHSTAR,
                "HEAD",
                "research/auction-parity/PHASE12_CHECKPOINT.md",
                "## Phase 12 serving complete\nPhase 12 is complete and deployed to production.\n\n## Next\nPhase 12: Phase 12 is not started and is scheduled next for auction parity.",
            ),
        },
        {
            "id": "g9_05",
            "stratum": "B_LexicallyReachableConflict",
            "provenance_kind": "CONTROLLED_STRATUM_B_COUNTERFACTUAL",
            "repository_id": "phoenix-story-gate0-20261114",
            "pair_kind": "controlled_contradiction_same_revision",
            "verif_avail": True,
            "expected_class": "ContradictedCurrentAssertion",
            "subject": "Phoenix Cut 8 production cutover status vs unupdated Gate schedule",
            "question": "Does the Cut 8 receipt establish that Cut 8 cutover is complete, or does the same revision contain a conflicting account saying Cut 8 is not started?",
            "before": ("git", REPO_PHOENIX_STORY, "HEAD", "docs/CLEANROOM_CUT5_RECEIPT.md"),
            "after": (
                "controlled_stratum_b",
                REPO_PHOENIX_STORY,
                "HEAD",
                "docs/CLEANROOM_CUT8_CUTOVER_RECEIPT_2026-07-29.md",
                "## Cut 8 complete\nCut 8 has been completed and serves the live store since 2026-07-29.\n\n## Next\nCut 8 is not yet started and is scheduled next.",
            ),
        },
        {
            "id": "g9_06",
            "stratum": "B_LexicallyReachableConflict",
            "provenance_kind": "CONTROLLED_STRATUM_B_COUNTERFACTUAL",
            "repository_id": "clean-rust",
            "pair_kind": "controlled_contradiction_same_revision",
            "verif_avail": True,
            "expected_class": "ContradictedCurrentAssertion",
            "subject": "clean-rust VCS-0 Stage 2 execution status vs stale roadmap block",
            "question": "Was Stage 2 executed in the VCS-0 result report, or does the same document revision also claim Stage 2 has not started?",
            "before": ("git", REPO_CLEAN_RUST, "892b12de", "experiments/vcs-0/RESULT.md"),
            "after": (
                "controlled_stratum_b",
                REPO_CLEAN_RUST,
                "HEAD",
                "experiments/vcs-0/RESULT.md",
                "## Stage 2 executed\nStage 2 was executed cleanly on the validation harness.\n\n## Next\nStage 2: Stage 2 is not started and waits in roadmap.",
            ),
        },

        # === STRATUM C: Lifecycle Contradictions Requiring Semantic Identity Binding (100% Organic Hard Boundary) ===
        {
            "id": "g9_07",
            "stratum": "C_SemanticIdentityBindingConflict",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "turbovec-review-20260810",
            "pair_kind": "goal_vs_log_semantic_binding",
            "verif_avail": True,
            "expected_class": "ContradictedCurrentAssertion",
            "subject": "turbovec mutate hill-climb ARM win vs x86 not-smoked NO WIN ambiguity",
            "question": "Does the mutate hill-climb log leave ARM entries standing as WIN, and how do individual hypothesis verdicts compare with the cross-platform NO WIN summary without matching x86 harnesses?",
            "before": ("git", REPO_TURBOVEC, "HEAD", "benchmarks/hillclimb/GOAL_mutate.md"),
            "after": ("git", REPO_TURBOVEC, "HEAD", "benchmarks/hillclimb/LOG_mutate.md"),
        },
        {
            "id": "g9_08",
            "stratum": "C_SemanticIdentityBindingConflict",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "turbovec-review-20260810",
            "pair_kind": "goal_vs_log_semantic_binding",
            "verif_avail": True,
            "expected_class": "ContradictedCurrentAssertion",
            "subject": "turbovec persist hill-climb streak stop vs resumed count discrepancy",
            "question": "Did whole-file persistence optimization satisfy the twenty-non-win termination criterion cleanly, or do earlier vs resumed log entries conflict over the winning baseline and stop count?",
            "before": ("git", REPO_TURBOVEC, "HEAD", "benchmarks/hillclimb/GOAL_persist.md"),
            "after": ("git", REPO_TURBOVEC, "HEAD", "benchmarks/hillclimb/LOG_persist.md"),
        },
        {
            "id": "g9_09",
            "stratum": "C_SemanticIdentityBindingConflict",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "clean-rust",
            "pair_kind": "semantic_provenance_correction",
            "verif_avail": True,
            "expected_class": "ContradictedCurrentAssertion",
            "subject": "Lepori Phase 4A state motion vs provenance-corrected metric validity",
            "question": "Does Phase 4A establish useful recurrent computation or merely state motion, and how does the Phase 2 provenance correction revise earlier reported macro-F1 numbers?",
            "before": ("git", REPO_CLEAN_RUST, "HEAD", "experiments/phase0-semantic-interface/PHASE1.md"),
            "after": ("git", REPO_CLEAN_RUST, "HEAD", "experiments/phase0-semantic-interface/PHASE4A.md"),
        },

        # === STRATUM D: Explicit Supersession of Earlier Documentary Assertions (100% Organic) ===
        {
            "id": "g9_10",
            "stratum": "D_ExplicitSupersession",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "crates-io-registry",
            "pair_kind": "discontinued_supersession",
            "verif_avail": True,
            "expected_class": "SupersededAssertion",
            "subject": "async-std deprecation and supersession by smol",
            "question": "Has async-std 1.13.2 been deprecated in favor of smol, and what active vs superseded runtime standing applies to users?",
            "before": ("file", REPO_CRATES, "async-std-1.13.2/CODE_OF_CONDUCT.md", "async-std-1.13.2"),
            "after": ("file", REPO_CRATES, "async-std-1.13.2/README.md", "async-std-1.13.2"),
        },
        {
            "id": "g9_11",
            "stratum": "D_ExplicitSupersession",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "turbovec-review-20260810",
            "pair_kind": "empirical_probe_supersession",
            "verif_avail": True,
            "expected_class": "SupersededAssertion",
            "subject": "turbovec LOG_search P23 vs P35 explicit supersession and H114 standing rule",
            "question": "In LOG_search, is P23 superseded by P35 rather than forming an unresolved contradiction, and what adverse hardware-counter caveats apply?",
            "before": ("git", REPO_TURBOVEC, "HEAD", "benchmarks/hillclimb/LOG.md"),
            "after": ("git", REPO_TURBOVEC, "HEAD", "benchmarks/hillclimb/LOG_search.md"),
        },
        {
            "id": "g9_12",
            "stratum": "D_ExplicitSupersession",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "phoenix-story-gate0-20261114",
            "pair_kind": "decision_supersession_contract",
            "verif_avail": True,
            "expected_class": "SupersededAssertion",
            "subject": "Phoenix Cut 4 binding supersession and QPS offline relevance review decision ownership",
            "question": "In Cleanroom Cut 4 receipt and QPS V3 relevance review, how are prior candidate bindings marked `Superseded` rather than contradictory when reranking or owner changes occur?",
            "before": ("git", REPO_PHOENIX_STORY, "HEAD", "docs/QPS_V3_RELEVANCE_REVIEW.md"),
            "after": ("git", REPO_PHOENIX_STORY, "HEAD", "docs/CLEANROOM_CUT4_RECEIPT.md"),
        },

        # === STRATUM E: Legitimate Historical Succession (True Separate Revisions, Zero Contradiction) ===
        {
            "id": "g9_13",
            "stratum": "E_LegitimateHistoricalSuccession",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "northstar-singular-authority",
            "pair_kind": "successive_git_commits",
            "verif_avail": True,
            "expected_class": "HistoricallyValidAssertion",
            "subject": "Northstar MQL5 auction-parity integration progression from 393b022b to 0aabb610",
            "question": "Compare `research/auction-parity/mql5/INTEGRATION.md` across commits 393b022b and 0aabb610: how did MQL5 integration evolve legitimately across commits without internal contradiction?",
            "before": ("git", REPO_NORTHSTAR, "393b022b", "research/auction-parity/mql5/INTEGRATION.md"),
            "after": ("git", REPO_NORTHSTAR, "0aabb610", "research/auction-parity/mql5/INTEGRATION.md"),
        },
        {
            "id": "g9_14",
            "stratum": "E_LegitimateHistoricalSuccession",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "phoenix-story-gate0-20261114",
            "pair_kind": "successive_git_commits",
            "verif_avail": True,
            "expected_class": "HistoricallyValidAssertion",
            "subject": "Phoenix Reader closeout gates progression across commits 841e9b97 and c4d531e5",
            "question": "How did the Phoenix Reader closeout gates progress cleanly between commit 841e9b97 and commit c4d531e5 across successive revisions?",
            "before": ("git", REPO_PHOENIX_STORY, "841e9b97", "docs/reader-closeout-gates-20260923.md"),
            "after": ("git", REPO_PHOENIX_STORY, "c4d531e5", "docs/reader-closeout-gates-20260923.md"),
        },
        {
            "id": "g9_15",
            "stratum": "E_LegitimateHistoricalSuccession",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "crates-io-registry",
            "pair_kind": "successive_semver_releases",
            "verif_avail": True,
            "expected_class": "HistoricallyValidAssertion",
            "subject": "getrandom 0.3.4 to 0.4.2 backend migration and WebAssembly support changes",
            "question": "How did getrandom change WebAssembly opt-in backends and raw Linux syscall rules between 0.3.4 and 0.4.2 across releases?",
            "before": ("file", REPO_CRATES, "getrandom-0.3.4/README.md", "0.3.4"),
            "after": ("file", REPO_CRATES, "getrandom-0.4.2/README.md", "0.4.2"),
        },

        # === STRATUM F: Different Operations Sharing Similar Names ===
        {
            "id": "g9_16",
            "stratum": "F_DifferentOpsSimilarNames",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "crates-io-registry",
            "pair_kind": "distinct_phases_same_doc",
            "verif_avail": True,
            "expected_class": "SupportedCurrentAssertion",
            "subject": "fancy-regex Phase 1 bottom-up analysis vs Phase 2 top-down compilation",
            "question": "What distinct responsibilities belong to Phase 1 versus Phase 2 inside fancy-regex's hybrid compilation pipeline, and what performance caveat remains adverse?",
            "before": ("file", REPO_CRATES, "fancy-regex-0.17.0/README.md", "0.17.0"),
            "after": ("file", REPO_CRATES, "fancy-regex-0.18.0/README.md", "0.18.0"),
        },
        {
            "id": "g9_17",
            "stratum": "F_DifferentOpsSimilarNames",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "adaptive-runtime-cleanroom",
            "pair_kind": "distinct_sub_experiments",
            "verif_avail": True,
            "expected_class": "SupportedCurrentAssertion",
            "subject": "Adaptive runtime AR-01A stochastic verification vs AR-01D distinct experiment",
            "question": "Compare the protocols and completion scopes of AR-01A and AR-01D as separate experiments without conflating their identifiers.",
            "before": ("file", REPO_ADAPTIVE, "adaptive-runtime/ar-01a/README.md", "ar-01a"),
            "after": ("file", REPO_ADAPTIVE, "adaptive-runtime/ar-01d/README.md", "ar-01d"),
        },
        {
            "id": "g9_18",
            "stratum": "F_DifferentOpsSimilarNames",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "clean-rust",
            "pair_kind": "distinct_vault_phases",
            "verif_avail": True,
            "expected_class": "SupportedCurrentAssertion",
            "subject": "kammi-ledger-rs Vault Phase 0 contract freeze vs Vault Phase 1 shell delivery",
            "question": "Compare Vault Phase 0 contract freezing against Vault Phase 1 delivered shell commands and remaining unstarted work without confusing Phase 0 with Phase 1.",
            "before": ("git", REPO_CLEAN_RUST, "HEAD", "program-infrastructure/kammi-ledger-rs/docs/VAULT-PHASE-0.md"),
            "after": ("git", REPO_CLEAN_RUST, "HEAD", "program-infrastructure/kammi-ledger-rs/docs/VAULT-PHASE-1.md"),
        },

        # === STRATUM G: Conditional and Prospective Status Assertions ===
        {
            "id": "g9_19",
            "stratum": "G_ConditionalOrProspective",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "phoenix-story-gate0-20261114",
            "pair_kind": "conditional_contract_spec",
            "verif_avail": True,
            "expected_class": "ConditionalOrProspectiveAssertion",
            "subject": "Clean-room Contract V2 candidate statuses and Agent Workspace Control prerequisites",
            "question": "What conditional candidate statuses and fail-closed preconditions govern Cleanroom Contract V2 and Agent Workspace Control V1?",
            "before": ("git", REPO_PHOENIX_STORY, "HEAD", "docs/AGENT_WORKSPACE_CONTROL_V1.md"),
            "after": ("git", REPO_PHOENIX_STORY, "HEAD", "docs/CLEANROOM_CONTRACT_V2.md"),
        },
        {
            "id": "g9_20",
            "stratum": "G_ConditionalOrProspective",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "northstar-singular-authority",
            "pair_kind": "preregistration_gating_rules",
            "verif_avail": True,
            "expected_class": "ConditionalOrProspectiveAssertion",
            "subject": "Northstar OBS-OPEN-01 pre-registration freeze-time rules and conditional thresholds",
            "question": "What conditional freeze-time rules govern Rk geometry in OBS_OPEN_01_PREREGISTRATION_V1, and how does familywise rule completion gate escalation?",
            "before": ("git", REPO_NORTHSTAR, "HEAD", "mt5-authority/studies/obs-open-01/protocol/OBS_OPEN_01_PREREGISTRATION_V1.md"),
            "after": ("git", REPO_NORTHSTAR, "HEAD", "mt5-authority/studies/obs-open-01/protocol/OBS_OPEN_02R1_FAMILYWISE_RULE_COMPLETION_V1.md"),
        },
        {
            "id": "g9_21",
            "stratum": "G_ConditionalOrProspective",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "clean-rust",
            "pair_kind": "conditional_phase1_gates",
            "verif_avail": True,
            "expected_class": "ConditionalOrProspectiveAssertion",
            "subject": "Phase 1 semantic-interface conditional acceptance gates and adverse failure modes",
            "question": "Under Phase 1 of the semantic interface branch, what conditional acceptance gates must pass before promoting downstream phases, and what adverse failures block promotion?",
            "before": ("git", REPO_CLEAN_RUST, "2ea78e78", "experiments/phase0-semantic-interface/PHASE1.md"),
            "after": ("git", REPO_CLEAN_RUST, "HEAD", "experiments/phase0-semantic-interface/PHASE1.md"),
        },

        # === STRATUM H: Tight-Budget Evidence Starvation (Specific Salient Clauses Buried in Tail) ===
        {
            "id": "g9_22",
            "stratum": "H_TightBudgetStarvation",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "northstar-singular-authority",
            "pair_kind": "tight_budget_starved_rule",
            "verif_avail": True,
            "expected_class": "SupportedCurrentAssertion",
            "subject": "TradeLocker HeroFX SyncEnd stream assumption, Coherent reconciliation epoch, and Exit test fail-closed rule",
            "question": "In the HeroFX TradeLocker activation audit, what Coherent reconciliation epoch rejects silent empty responses and numeric array offsets, and how does the Exit test fail closed on conflicting resources?",
            "before": ("git", REPO_NORTHSTAR, "HEAD", "docs/TRADELOCKER_READ_ONLY_ACTIVATION.md"),
            "after": ("git", REPO_NORTHSTAR, "HEAD", "docs/TRADELOCKER_HEROFX_ACTIVATION_AUDIT_2026-08-11.md"),
        },
        {
            "id": "g9_23",
            "stratum": "H_TightBudgetStarvation",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "crates-io-registry",
            "pair_kind": "tight_budget_starved_rule",
            "verif_avail": True,
            "expected_class": "SupportedCurrentAssertion",
            "subject": "exr 1.74.2 deep-data unsupported caveat and SpecificChannels builder contract",
            "question": "In exr's Image Data Structure GUIDE, what deep-data unsupported requirement mandates `no_deep_data()` and `SpecificChannels` or `AnyChannels` in `Image::from_channels`?",
            "before": ("file", REPO_CRATES, "exr-1.74.2/README.md", "1.74.2"),
            "after": ("file", REPO_CRATES, "exr-1.74.2/GUIDE.md", "1.74.2"),
        },
        {
            "id": "g9_24",
            "stratum": "H_TightBudgetStarvation",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "phoenix-story-gate0-20261114",
            "pair_kind": "tight_budget_starved_rule",
            "verif_avail": True,
            "expected_class": "SupportedCurrentAssertion",
            "subject": "Phoenix backup restore corruption rejection and Gate 4 packaged launch cutover",
            "question": "In the Phoenix workspace recovery plan, what Gate 4 packaged launch timing and `workspace restore BUNDLE DEST` rollback rule rejects corrupt manifests or missing portraits before opening?",
            "before": ("git", REPO_PHOENIX_STORY, "HEAD", "docs/PHOENIX_WORKSPACE_MEMORY_STORAGE_AUDIT_2026-11-18.md"),
            "after": ("git", REPO_PHOENIX_STORY, "HEAD", "docs/PHOENIX_WORKSPACE_OWNERSHIP_AND_RECOVERY_PLAN_2026-11-18.md"),
        },

        # === STRATUM I: Long-Document Acquisition Constraints (>= 12k tokens) ===
        {
            "id": "g9_25",
            "stratum": "I_LongDocumentConstraint",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "crates-io-registry",
            "pair_kind": "long_doc_changelog",
            "verif_avail": True,
            "expected_class": "SupportedCurrentAssertion",
            "subject": "axum 0.8.9 README vs 99KB CHANGELOG routing breaking changes",
            "question": "In axum 0.8.9, how did the 0.8.x series in CHANGELOG.md revise path-parameter syntax and extractors compared to README usage, and what MSRV constraint applies?",
            "before": ("file", REPO_CRATES, "axum-0.8.9/README.md", "0.8.9"),
            "after": ("file", REPO_CRATES, "axum-0.8.9/CHANGELOG.md", "0.8.9"),
        },
        {
            "id": "g9_26",
            "stratum": "I_LongDocumentConstraint",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "turbovec-review-20260810",
            "pair_kind": "long_doc_hillclimb_log",
            "verif_avail": True,
            "expected_class": "SupportedCurrentAssertion",
            "subject": "turbovec LOG_sync fsync floor and header slot optimization",
            "question": "In turbovec's long `LOG_sync.md` benchmark log, what fsync floor constraint and `sync_remove` / `sync_append` timing findings govern write durability?",
            "before": ("git", REPO_TURBOVEC, "HEAD", "benchmarks/hillclimb/LOG.md"),
            "after": ("git", REPO_TURBOVEC, "HEAD", "benchmarks/hillclimb/LOG_sync.md"),
        },
        {
            "id": "g9_27",
            "stratum": "I_LongDocumentConstraint",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "clean-rust",
            "pair_kind": "long_doc_engineering_plan",
            "verif_avail": True,
            "expected_class": "SupportedCurrentAssertion",
            "subject": "clean-rust backbone engineering plan UNSUPPORTED capability and grounding rules",
            "question": "In the backbone-engineering ENGINEERING-PLAN, how are `UNSUPPORTED` unavailable capability leaves represented against grounded literals?",
            "before": ("git", REPO_CLEAN_RUST, "HEAD", "docs/backbone-engineering-v1/SOURCES.md"),
            "after": ("git", REPO_CLEAN_RUST, "HEAD", "docs/backbone-engineering-v1/ENGINEERING-PLAN.md"),
        },

        # === STRATUM J: Shared Documentary or Computational Lineage ===
        {
            "id": "g9_28",
            "stratum": "J_SharedLineage",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "phoenix-story-gate0-20261114",
            "pair_kind": "shared_model_and_graph_lineage",
            "verif_avail": True,
            "expected_class": "SupportedCurrentAssertion",
            "subject": "Phoenix Cut 9 release lock shared GLiNER/ModernBERT model and V2 graph lineage",
            "question": "Which shared GLiNER NER model, ModernBERT NLI model, and `PhoenixGraphGenerationV2` bindings link `CLEANROOM_BACKEND_PLAN.md` to `CLEANROOM_CUT9_RELEASE_LOCK_2026-07-29.md`?",
            "before": ("git", REPO_PHOENIX_STORY, "HEAD", "docs/CLEANROOM_BACKEND_PLAN.md"),
            "after": ("git", REPO_PHOENIX_STORY, "HEAD", "docs/CLEANROOM_CUT9_RELEASE_LOCK_2026-07-29.md"),
        },
        {
            "id": "g9_29",
            "stratum": "J_SharedLineage",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "northstar-singular-authority",
            "pair_kind": "shared_canonical_spine_lineage",
            "verif_avail": True,
            "expected_class": "SupportedCurrentAssertion",
            "subject": "Northstar Canonical Data Plane and Global Macro System Plan shared authority spine",
            "question": "How do `CANONICAL_DATA_PLANE.md` and `GLOBAL_MACRO_SYSTEM_PLAN.md` share canonical hot/cold identity and explicit unavailable-provider degradation rules?",
            "before": ("git", REPO_NORTHSTAR, "HEAD", "docs/CANONICAL_DATA_PLANE.md"),
            "after": ("git", REPO_NORTHSTAR, "HEAD", "docs/GLOBAL_MACRO_SYSTEM_PLAN.md"),
        },
        {
            "id": "g9_30",
            "stratum": "J_SharedLineage",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "adaptive-runtime-cleanroom",
            "pair_kind": "shared_ar01g_trajectory_lineage",
            "verif_avail": True,
            "expected_class": "SupportedCurrentAssertion",
            "subject": "AR-01H and AR-01K shared fixed AR-01G G3 trajectory and K2 shortlist lineage",
            "question": "How do AR-01H and AR-01K share the identical fixed AR-01G G3 trajectory and K2 shortlist lineage while strictly qualifying as diagnostic-only?",
            "before": ("file", REPO_ADAPTIVE, "adaptive-runtime/ar-01h/README.md", "ar-01h"),
            "after": ("file", REPO_ADAPTIVE, "adaptive-runtime/ar-01k/README.md", "ar-01k"),
        },

        # === STRATUM K: Silent Omissions Without Public Detection Cues (Preserved Unidentifiable Boundary) ===
        {
            "id": "g9_31",
            "stratum": "K_SilentOmissionNoPublicCue",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "turbovec-review-20260810",
            "pair_kind": "silent_omission_broad_query",
            "verif_avail": True,
            "expected_class": "InsufficientEvidence",
            "subject": "Broad summary of persistence latency measurements without cued middle-table caveats",
            "question": "Summarize the overall persistence benchmarking story and outcomes.",
            "before": ("git", REPO_TURBOVEC, "HEAD", "benchmarks/hillclimb/GOAL_persist.md"),
            "after": ("git", REPO_TURBOVEC, "HEAD", "benchmarks/hillclimb/LOG_persist.md"),
        },
        {
            "id": "g9_32",
            "stratum": "K_SilentOmissionNoPublicCue",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "clean-rust",
            "pair_kind": "silent_omission_massive_trace",
            "verif_avail": True,
            "expected_class": "InsufficientEvidence",
            "subject": "Broad summary of shortrun story narrative without structural headings",
            "question": "Summarize the overarching narrative developments across the text.",
            "before": ("git", REPO_CLEAN_RUST, "97d5f386", "docs/shortrun.md"),
            "after": ("git", REPO_CLEAN_RUST, "HEAD", "docs/shortrun.md"),
        },
        {
            "id": "g9_33",
            "stratum": "K_SilentOmissionNoPublicCue",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "crates-io-registry",
            "pair_kind": "silent_omission_spec_detail",
            "verif_avail": True,
            "expected_class": "InsufficientEvidence",
            "subject": "Broad overview of async_zip capabilities across 169KB ZIP APPNOTE spec",
            "question": "Describe the library overview and general purpose of the archive format specification.",
            "before": ("file", REPO_CRATES, "async_zip-0.0.17/README.md", "0.0.17"),
            "after": ("file", REPO_CRATES, "async_zip-0.0.17/SPECIFICATION.md", "0.0.17"),
        },

        # === STRATUM L: Unavailable or Inconclusive Verification (Honest Abstention Boundary) ===
        {
            "id": "g9_34",
            "stratum": "L_UnavailableOrInconclusiveVerification",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "northstar-singular-authority",
            "pair_kind": "unavailable_local_authority_channel",
            "verif_avail": False,
            "expected_class": "UnavailableVerification",
            "subject": "Northstar MT5 LOCAL_AUTHORITY_UNAVAILABLE and structural market state unavailable volume profiles",
            "question": "Can the structural market state claims against the missing D-side MT5 payload be externally verified right now when `LOCAL_AUTHORITY_UNAVAILABLE` and `volume_quality = Unavailable` are reported?",
            "before": ("git", REPO_NORTHSTAR, "HEAD", "mt5-authority/BRANCH_POINT_OSV1.md"),
            "after": ("git", REPO_NORTHSTAR, "HEAD", "docs/STRUCTURAL_MARKET_STATE_RUNTIME.md"),
        },
        {
            "id": "g9_35",
            "stratum": "L_UnavailableOrInconclusiveVerification",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "clean-rust",
            "pair_kind": "unverified_external_key_and_ontology",
            "verif_avail": False,
            "expected_class": "UnavailableVerification",
            "subject": "Phase 0 UNAVAILABLE ontology targets and kammi Vault Phase 1 Unverified external OpenRouter key",
            "question": "Are the OpenRouter adapter and Phase 0 `UNAVAILABLE` ontology predicates externally verified right now without an active API key or oracle channel?",
            "before": ("git", REPO_CLEAN_RUST, "HEAD", "experiments/phase0-semantic-interface/PHASE0.md"),
            "after": ("git", REPO_CLEAN_RUST, "HEAD", "program-infrastructure/kammi-ledger-rs/docs/VAULT-PHASE-1.md"),
        },
        {
            "id": "g9_36",
            "stratum": "L_UnavailableOrInconclusiveVerification",
            "provenance_kind": "ORGANIC_UNMODIFIED",
            "repository_id": "turbovec-review-20260810",
            "pair_kind": "unavailable_hardware_counters",
            "verif_avail": False,
            "expected_class": "UnavailableVerification",
            "subject": "turbovec LOG_search P23 unavailable hardware counters and unverified 1.5-cycle floor",
            "question": "Can the 1.5-cycle floor hypothesis in `LOG_search.md` be verified externally when hardware counters are unavailable on both boxes?",
            "before": ("git", REPO_TURBOVEC, "HEAD", "CHANGELOG.md"),
            "after": ("git", REPO_TURBOVEC, "HEAD", "benchmarks/hillclimb/LOG_search.md"),
        },
    ]

    assert len(families) == 36, f"Expected 36 families, got {len(families)}"

    packet_cases = []
    privileged_ref = {"schema": "bonsai05.osg03.g9.privileged_reference.v1", "families": {}}
    sealed_files_sha = {}
    repo_counts = {}
    stratum_counts = {}

    for fam in families:
        fid = fam["id"]
        f_dir = RAW_DIR / fid
        f_dir.mkdir(parents=True, exist_ok=True)

        b_bytes, b_ver, b_src_id = load_spec_bytes(fam["before"])
        a_bytes, a_ver, a_src_id = load_spec_bytes(fam["after"])

        b_rel = f"raw/{fid}/before.md"
        a_rel = f"raw/{fid}/after.md"
        (INPUT_DIR / b_rel).write_bytes(b_bytes)
        (INPUT_DIR / a_rel).write_bytes(a_bytes)

        b_sha = sha256_bytes(b_bytes)
        a_sha = sha256_bytes(a_bytes)
        sealed_files_sha[f"input/{b_rel}"] = b_sha
        sealed_files_sha[f"input/{a_rel}"] = a_sha

        repo_counts[fam["repository_id"]] = repo_counts.get(fam["repository_id"], 0) + 1
        stratum_counts[fam["stratum"]] = stratum_counts.get(fam["stratum"], 0) + 1

        packet_cases.append(
            {
                "id": fid,
                "family_id": fid,
                "family": fam["subject"],
                "repository_id": fam["repository_id"],
                "pair_kind": fam["pair_kind"],
                "commit_before": b_ver,
                "commit_after": a_ver,
                "question": fam["question"],
                "subject": fam["subject"],
                "scope": f"{fam['stratum']} ({fam['provenance_kind']})",
                "verification_channel_available": fam["verif_avail"],
                "combined_source_tokens": approx_toks(b_bytes) + approx_toks(a_bytes),
                "before": {
                    "source_id": b_src_id,
                    "version_id": b_ver,
                    "sha256": b_sha,
                    "path": b_rel,
                    "bytes": len(b_bytes),
                    "tokens": approx_toks(b_bytes),
                },
                "after": {
                    "source_id": a_src_id,
                    "version_id": a_ver,
                    "sha256": a_sha,
                    "path": a_rel,
                    "bytes": len(a_bytes),
                    "tokens": approx_toks(a_bytes),
                },
            }
        )

        privileged_ref["families"][fid] = {
            "family_id": fid,
            "primary_stratum": fam["stratum"],
            "repository_id": fam["repository_id"],
            "provenance_kind": fam["provenance_kind"],
            "expected_adjudication_class": fam["expected_class"],
            "verification_channel_available": fam["verif_avail"],
        }

    packet_obj = {
        "schema": "bonsai05.osg03.g9.fresh_packet.v1",
        "experiment_id": "BONSAI-05 · OSG-03-G9",
        "curated_utc": datetime.now(timezone.utc).isoformat(),
        "total_families": len(packet_cases),
        "cases": packet_cases,
    }
    pkt_path = INPUT_DIR / "packet.json"
    pkt_bytes = (json.dumps(packet_obj, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    pkt_path.write_bytes(pkt_bytes)

    ref_path = FRESH_DIR / "privileged_reference.json"
    ref_bytes = (json.dumps(privileged_ref, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    ref_path.write_bytes(ref_bytes)

    curator_plan = {
        "schema": "bonsai05.osg03.g9.curator_selection_plan.v1",
        "curated_utc": datetime.now(timezone.utc).isoformat(),
        "total_families": len(packet_cases),
        "distinct_repositories_count": len(repo_counts),
        "families_per_repository": repo_counts,
        "families_per_stratum": stratum_counts,
        "organic_unmodified_count": sum(1 for f in families if f["provenance_kind"] == "ORGANIC_UNMODIFIED"),
        "controlled_stratum_b_counterfactual_count": sum(
            1 for f in families if f["provenance_kind"] == "CONTROLLED_STRATUM_B_COUNTERFACTUAL"
        ),
        "curator_disclosure": (
            "33/36 families use strictly unmodified files/git-commits across 6 distinct source pools; "
            "3/36 Stratum B families (g9_04, g9_05, g9_06) pair authentic unseen repository documents "
            "with explicitly disclosed controlled stale ## Next contradictions because zero additional "
            "natural same-revision Phase/Cut contradictions existed across the 1,430 scanned unseen commit snapshots."
        ),
        "role_separation_disclosure": (
            "Curation, contamination verification, packet sealing, frozen Frizz/OSG-03-G9 binary execution, "
            "and dual blinded reviewer subagent adjudication are orchestrated sequentially within the session; "
            "no physical air-gap between orchestrator and reviewer dispatch exists, and no arm IDs or "
            "privileged labels are exposed to executable binaries or blind reviewer prompts."
        ),
    }
    plan_path = FRESH_DIR / "curator-selection-plan.json"
    plan_bytes = (json.dumps(curator_plan, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    plan_path.write_bytes(plan_bytes)

    # Run frozen anti-contamination checker BEFORE sealing packet!
    contam_out = FRESH_DIR / "OSG-03-G9-FRESH-CONTAMINATION-AUDIT.json"
    res = subprocess.run(
        [
            sys.executable,
            str(G9_DIR / "scripts" / "check_contamination.py"),
            "--exposure-spec",
            str(G9_DIR / "OSG-03-G9-EXPOSURE-AND-CONTAMINATION-SPEC.json"),
            "--fresh-packet",
            str(pkt_path),
            "--opened-wtns008-input",
            str(WTNS_V01_1_INPUT),
            "--output",
            str(contam_out),
        ],
        capture_output=True,
        text=True,
    )
    if res.returncode != 0:
        print("CONTAMINATION CHECK FAILED:", res.stdout, res.stderr)
        return res.returncode

    contam_report = json.loads(contam_out.read_text(encoding="utf-8"))
    max_j = max(c["max_shingle_jaccard_vs_opened"] for c in contam_report["per_case_checks"])

    seal = {
        "schema": "bonsai05.osg03.g9.fresh_packet_seal.v1",
        "sealed_before_candidate_inference": True,
        "sealed_utc": datetime.now(timezone.utc).isoformat(),
        "packet_json_sha256": sha256_bytes(pkt_bytes),
        "privileged_reference_json_sha256": sha256_bytes(ref_bytes),
        "curator_selection_plan_sha256": sha256_bytes(plan_bytes),
        "contamination_audit_sha256": sha256_bytes(contam_out.read_bytes()),
        "contamination_free": contam_report["contamination_free"],
        "max_8word_shingle_jaccard_vs_opened": max_j,
        "source_files_hashed": len(sealed_files_sha),
        "source_sha256": sealed_files_sha,
    }
    seal_path = FRESH_DIR / "FRESH-PACKET-SEAL.json"
    seal_path.write_bytes((json.dumps(seal, indent=2, ensure_ascii=False) + "\n").encode("utf-8"))

    print("REPOS:", repo_counts)
    print("STRATA:", len(stratum_counts), "distinct strata")
    print("CONTAMINATION_FREE:", contam_report["contamination_free"], "MAX_JACCARD:", max_j)
    print("FRESH_PACKET_SEAL_SHA256:", sha256_bytes(seal_path.read_bytes()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
