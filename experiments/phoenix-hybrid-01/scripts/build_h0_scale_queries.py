#!/usr/bin/env python3
"""
PHOENIX-HYBRID-01 · Flight H0-SCALE: Grounded Diagnostic Query Cohort Builder.

Constructs 28 H0-SCALE queries in `queries/dev_queries_h0_scale.json` strictly disjoint
from H0 `queries/dev_queries_h0.json` and grounded directly against span/doc IDs inside
`corpus/h0_scale_corpus.json`.

Regimes:
  - revision_supersession (5 queries, with explicit superseded_span_ids)
  - cross_campaign_synthesis (5 queries across distinct campaigns & V3 nodes)
  - vocabulary_gap (5 queries paraphrased without rare lexical identifiers)
  - multi_hop_obligation (5 multi-clause queries spanning doc+V3+mathematical contracts)
  - contradiction_defeater (4 queries targeting corrections, pain signals, and gate defects)
  - abstention_negative_control (4 unanswerable missing-witness probes)
"""

from __future__ import annotations

import json
from pathlib import Path

EXP_DIR = Path(r"C:\code land\clean-rust\experiments\phoenix-hybrid-01")
CORPUS_PATH = EXP_DIR / "corpus" / "h0_scale_corpus.json"
H0_QUERIES_PATH = EXP_DIR / "queries" / "dev_queries_h0.json"
OUT_PATH = EXP_DIR / "queries" / "dev_queries_h0_scale.json"


def main() -> None:
    corpus = json.loads(CORPUS_PATH.read_text(encoding="utf-8"))
    h0_queries = json.loads(H0_QUERIES_PATH.read_text(encoding="utf-8"))
    spans = corpus["spans"]

    def find_spans(uri_sub: str, text_sub: str) -> list[dict]:
        import re as _re
        needle = _re.sub(r"\s+", " ", text_sub.lower())
        matches = [
            s
            for s in spans
            if uri_sub.lower() in s["source_uri"].lower()
            and (
                needle in _re.sub(r"\s+", " ", s["text"].lower())
                or needle in _re.sub(r"\s+", " ", s["heading_path"].lower())
            )
        ]
        if not matches:
            raise AssertionError(f"No span found for uri={uri_sub!r}, text={text_sub!r}")
        return matches

    def one(uri_sub: str, text_sub: str) -> dict:
        return find_spans(uri_sub, text_sub)[0]

    def build_q(
        qid: str,
        regime: str,
        text: str,
        rel_pairs: list[tuple[str, str]],
        sup_pairs: list[tuple[str, str]] | None = None,
        is_abstention: bool = False,
        notes: str = "",
    ) -> dict:
        rel_objs = [one(u, t) for u, t in rel_pairs]
        sup_objs = [one(u, t) for u, t in (sup_pairs or [])]
        rel_ids = list(dict.fromkeys(s["span_id"] for s in rel_objs))
        doc_ids = list(dict.fromkeys(s["doc_id"] for s in rel_objs))
        sup_ids = list(dict.fromkeys(s["span_id"] for s in sup_objs))
        assert not (set(rel_ids) & set(sup_ids)), f"Overlap between gold and superseded in {qid}"
        return {
            "id": qid,
            "regime": regime,
            "text": text,
            "relevant_span_ids": rel_ids,
            "relevant_doc_ids": doc_ids,
            "superseded_span_ids": sup_ids,
            "is_abstention_probe": is_abstention,
            "notes": notes,
        }

    queries = [
        # --- 1. Revision Collision / Supersession (5 queries) ---
        build_q(
            "QS01",
            "revision_supersession",
            "In ENG-IDX-01 v1.1 revised design, what zero live integration boundary and SectionSpanTable contract replace v1?",
            [
                ("08-SECTION-INDEX-ENGINEERING-DESIGN-v1.1.md", "Zero Live Integration"),
                ("08-SECTION-INDEX-ENGINEERING-DESIGN-v1.1.md", "SectionSpanTable"),
                ("08-SECTION-INDEX-ENGINEERING-DESIGN-v1.1.md", "phoenix-lexical-qps"),
            ],
            sup_pairs=[
                ("08-SECTION-INDEX-ENGINEERING-DESIGN.md", "Standalone Persistent Revision-Aware"),
                ("08-SECTION-INDEX-ENGINEERING-DESIGN.md", "Primitive Reuse Audit"),
            ],
            notes="Latest v1.1 design supersedes earlier v1 draft.",
        ),
        build_q(
            "QS02",
            "revision_supersession",
            "In BANK-06 v1.3 reconciliation report, what did tie-corrected NLL and DEFECT-02 non-crossing quantile intervals establish?",
            [
                ("BANK-06-DEV-REPORT-v1.3.md", "Original `v1.2` vs. Tie-Corrected"),
                ("BANK-06-DEV-REPORT-v1.3.md", "DEFECT-02"),
            ],
            sup_pairs=[
                ("BANK-06-DEV-REPORT.md", "Fixed-Continuation Fidelity"),
                ("BANK-06-DEV-REPORT.md", "Intermediate Transition Causal"),
            ],
            notes="BANK-06 v1.3 supersedes initial BANK-06 dev report.",
        ),
        build_q(
            "QS03",
            "revision_supersession",
            "In Phoenix QPS RevC post-merge v1.4 receipt, what organic shadow disposition and 47-card amendment supersede pre-canary v1.1?",
            [
                ("PRE_CANARY_GATE_RECEIPT_v1_4.md", "10% Organic Shadow"),
                ("PRE_CANARY_GATE_RECEIPT_v1_4.md", "47-card independent review"),
                ("PRE_CANARY_GATE_RECEIPT_v1_4.md", "QpsRevCStagingConfig::default()"),
            ],
            sup_pairs=[
                ("PRE_CANARY_GATE_RECEIPT.md", "Bookkeeping Reconciliation"),
                ("PRE_CANARY_GATE_RECEIPT.md", "Pre-Canary Integration Gate Receipt"),
            ],
            notes="v1.4 post-merge 10% shadow receipt supersedes pre-canary v1.1.",
        ),
        build_q(
            "QS04",
            "revision_supersession",
            "In the later 14:00 UTC Day 7 checkpoint, what did E3 v02 held-out scoring achieve across all eight E1 v04 gates?",
            [
                ("day-07-research-state-2026-09-26-late.md", "E3 v02 held-out scoring passed **all eight individual gates**"),
                ("day-07-research-state-2026-09-26-late.md", "21,292 TEST rows across 5,323 whole quartets"),
            ],
            sup_pairs=[
                ("day-07-research-state-2026-09-26.md", "12:15 UTC"),
                ("day-07-research-state-2026-09-26.md", "590,112 bytes"),
            ],
            notes="14:00 UTC late Day 7 checkpoint supersedes 12:15 UTC earlier Day 7 state.",
        ),
        build_q(
            "QS05",
            "revision_supersession",
            "In BANK-06 Section 02 v1.1 de-leaked state schema, how were Variable 7 AMD-06 and internal ID leakage AMD-02 fixed?",
            [
                ("02-STATE-SCHEMAS-v1.1.md", "De-Leaked Variable 7 (`AMD-06`)"),
                ("02-STATE-SCHEMAS-v1.1.md", "Zero Internal ID Leakage (`AMD-02`)"),
            ],
            sup_pairs=[
                ("02-STATE-SCHEMAS.md", "Strict Four-Layer Epistemic Separation"),
                ("02-STATE-SCHEMAS.md", "Ten Operational State Variables"),
            ],
            notes="De-leaked v1.1 schema supersedes un-amended Section 02.",
        ),

        # --- 2. Cross-Campaign Synthesis (5 queries) ---
        build_q(
            "QS06",
            "cross_campaign_synthesis",
            "Compare BANK-v3 structured tensor-product world-state convergence against attention against the task-local backbone evidence engine.",
            [
                ("Claudia/world-state-architectures-20261003-v01/REPORT.md", "separates them from attention"),
                ("Claudia/world-state-architectures-20261003-v01/REPORT.md", "TP does it with"),
                ("docs/backbone-engineering-v1/ENGINEERING-PLAN.md", "task-local typed evidence and obligation engine"),
            ],
        ),
        build_q(
            "QS07",
            "cross_campaign_synthesis",
            "How do Kammi V3 sole-custody cutover retiring V1 and the V3 Custody V02 operational acceptance receipt align on RBAC and service identity?",
            [
                ("docs/kammi-v3-cutover-and-hardening-report-v01.md", "V1_RETIRED_FROZEN"),
                ("docs/kammi-v3-cutover-and-hardening-report-v01.md", "KammiV3Worker"),
                ("kammi-v3://node/research:kammi-v3-custody-v02-operational-acceptance-v01", "Qualified release"),
            ],
        ),
        build_q(
            "QS08",
            "cross_campaign_synthesis",
            "Compare FLY-REACH-02 sign counterfactual cancellation against FLY-REACH-01 native direction failure anatomy across delivered cosine.",
            [
                ("fly-reach-02-v0.1b/artifacts/REACH02-RUN2/RESULTS.md", "SIGN_COUNTERFACTUAL_SUPPORTED"),
                ("fly-reach-02-v0.1b/artifacts/REACH02-RUN2/RESULTS.md", "local sign agreement"),
                ("fly-reach-01/artifacts/REACH01-RUN1/RESULTS.md", "DIRECTION_FAILURE_ANATOMY_PARTIAL"),
            ],
        ),
        build_q(
            "QS09",
            "cross_campaign_synthesis",
            "Synthesize zero-copy borrowed TensorRef views in GLiNER2.5 with 8-candidate SIMD transpose lanes preserving exact floating-point reduction.",
            [
                ("phoenix-gliner25-eval/OPTIMIZATION.md", "borrowed `TensorRef` views"),
                ("docs/exact-candidate-lane-simd-scorer-v1.md", "eight candidates per SIMD instruction"),
                ("docs/exact-candidate-lane-simd-scorer-v1.md", "sixteen feature-major planes"),
            ],
        ),
        build_q(
            "QS10",
            "cross_campaign_synthesis",
            "Connect CozoDB span-mention migration from Dexie with ENG-IDX-01 findings and Kammi V3 pain signal on 16.1x JSON bloat and churn.",
            [
                ("docs/cozo-span-migration-plan.md", "Migrate `spans`, `wormholes`, and `spanMentions` from Dexie"),
                ("kammi-v3://node/research:eng-idx-01", "ENG-IDX-01 Standalone"),
                ("kammi-v3://node/agent:pain:pain-eng-idx-01-json-bloat-and-churn", "16.1x"),
            ],
        ),

        # --- 3. Vocabulary Gap / Conceptual Bridge (5 queries; paraphrased without rare keywords) ---
        build_q(
            "QS11",
            "vocabulary_gap",
            "Why does training a listwise ranking objective to enforce coarse admissibility tiers fail to improve fine choice ordering among valid options?",
            [
                ("Claudia/partitioned-pl-20261003-v01/REPORT.md", "ordered partition structure recover more useful candidate ranking"),
                ("Claudia/partitioned-pl-20261003-v01/REPORT.md", "PARTITIONED_PL_SEED0_DOES_NOT_SURVIVE"),
            ],
        ),
        build_q(
            "QS12",
            "vocabulary_gap",
            "Why does iterating weight-tied residual passes over an immutable base language model fail to convert extra compute depth into stronger predictions?",
            [
                ("loopus-qwen35-08b/README.md", "A frozen pretrained block cannot be looped"),
                ("loopus-qwen35-08b/README.md", "does not make depth useful"),
            ],
        ),
        build_q(
            "QS13",
            "vocabulary_gap",
            "Why does inverting the mean branching count across variable-size multiple-choice instances miscalculate uniform random guessing expectation?",
            [
                ("s15-lepori-minicpm-causal/CORRECTIONS.md", "Reciprocal mean candidate count is not expected row-wise random accuracy"),
            ],
        ),
        build_q(
            "QS14",
            "vocabulary_gap",
            "Does comparing pairs of items via an antisymmetric scoring network capture relative quality inside a class better than scoring items individually?",
            [
                ("Claudia/relation-network-20261003-v01/REPORT.md", "antisymmetric candidate-vs-candidate relation function"),
                ("Claudia/relation-network-20261003-v01/REPORT.md", "RELATION_NETWORK_SEED0_DOES_NOT_SURVIVE"),
            ],
        ),
        build_q(
            "QS15",
            "vocabulary_gap",
            "How can graph link scoring eliminate redundant repeated node-embedding sweeps by batching queries while preserving bit-exact BLAKE3 checksums?",
            [
                ("docs/canonical-evaluator-throughput-v2.md", "47,433 candidate embeddings"),
                ("docs/canonical-evaluator-throughput-v2.md", "Preserved authority"),
            ],
        ),

        # --- 4. Multi-Hop / Structural Obligation Decomposition (5 queries) ---
        build_q(
            "QS16",
            "multi_hop_obligation",
            "Map the Frozen Fabric finite task domain tuple and observation-obligation ledgers to multi-precondition action applicability public labels.",
            [
                ("docs/frozen-fabric-backbone-v1/MATHEMATICAL-CONTRACT.md", "Define a finite task domain"),
                ("docs/frozen-fabric-backbone-v1/MATHEMATICAL-CONTRACT.md", "obligation/plan graph"),
                ("docs/frozen-fabrique-applicability-minimal-design-20261112.md", "two or three required conditions"),
            ],
        ),
        build_q(
            "QS17",
            "multi_hop_obligation",
            "Across OSG-03-G9 Amendment v1.1 AMD-01, AMD-02, and AMD-03, how are integer stratum thresholds, compile-time raw isolation, and byte accounting enforced?",
            [
                ("osg-03-g9/OSG-03-G9-AMENDMENT-v1.1.md", "Integer-Count Stratum Thresholds"),
                ("osg-03-g9/OSG-03-G9-AMENDMENT-v1.1.md", "Compile-Time Raw Source Isolation"),
                ("osg-03-g9/OSG-03-G9-AMENDMENT-v1.1.md", "DetailedResourceAccounting"),
            ],
        ),
        build_q(
            "QS18",
            "multi_hop_obligation",
            "Relate NEON-S01 operation-conditioned 0-3 annotation grading rules and relationship tags to the 5-percentage-point practical margin threshold for opening S02-A/B.",
            [
                ("neon-standalone/instrument/s01_annotation_rubric.md", "Retrieval Utility Grades"),
                ("neon-standalone/instrument/s01_annotation_rubric.md", "Semantic Relationship Tag"),
                ("neon-standalone/instrument/s01_corpus_compact.txt", "S01 Practical Dominance Threshold"),
            ],
        ),
        build_q(
            "QS19",
            "multi_hop_obligation",
            "Link SSA-CB-01 plasticity circuit breaker D07 construction-transfer rationale with prefit_v04 event-time negation validator and limits.",
            [
                ("ssa-02/SSA-CB-01-PROPOSAL-v01.md", "D02–D08-B development record"),
                ("ssa-02/FIT-PREFLIGHT-v04.md", "negation event-time validator"),
                ("ssa-02/FIT-PREFLIGHT-v04.md", "12 nodes per constituent"),
            ],
        ),
        build_q(
            "QS20",
            "multi_hop_obligation",
            "Connect Horizon-1 R&D-C E012 budget/Lexi applicability rules with the reduced six-arm Qwen expanded-consequence supersession plan.",
            [
                ("docs/horizon-1-reviewer-handoff-20261112-v3.md", "3,936,256"),
                ("docs/horizon-1-reviewer-handoff-20261112-v3.md", "Evidence-to-action applicability"),
                ("s15-frizz-expanded-consequence/CAMPAIGN-SUPERSESSION-v01.md", "unstarted six-arm execution queue"),
            ],
        ),

        # --- 5. Contradiction / Defeater / Correction Recovery (4 queries) ---
        build_q(
            "QS21",
            "contradiction_defeater",
            "Which interpretive correction refuted Outcome B and showed NER/hybrid neural arms outperforming or matching G3-CHEAP across cells?",
            [
                ("vcs-0/CORRECTION-2026-09-30.md", "interpretive** correction only"),
                ("vcs-0/CORRECTION-2026-09-30.md", "G3-CHEAP beats every neural arm"),
                ("vcs-0/CORRECTION-2026-09-30.md", "verified four-cell table"),
            ],
        ),
        build_q(
            "QS22",
            "contradiction_defeater",
            "What remediation failure or limit at Gate 1 forced Counterfactual Remediation R1 into REMEDIATION_QUALIFIED_WITH_LIMITS?",
            [
                ("phoenix-counterfactual-remediation-r1/GATE1-GATE2-GATE3-REPORT.md", "REMEDIATION_QUALIFIED_WITH_LIMITS"),
                ("phoenix-counterfactual-remediation-r1/GATE1-GATE2-GATE3-REPORT.md", "Production Call-Path Coverage Matrix"),
            ],
        ),
        build_q(
            "QS23",
            "contradiction_defeater",
            "What historical Qwen harness bugs did Lepori C13 identify in src/graft.py softmax masking and top-up index permutation?",
            [
                ("s15-lepori-minicpm-causal/CORRECTIONS.md", "historical harness defects"),
                ("s15-lepori-minicpm-causal/CORRECTIONS.md", "padded action scores are multiplied by zero"),
            ],
        ),
        build_q(
            "QS24",
            "contradiction_defeater",
            "Why did S15 Phase6F v01 suffer KeyError-censored attempts in INFORMATION_POLICY acquisition_cost and how was counterfactual copy repaired in v02?",
            [
                ("s15-frizz-phase6f-observability-v02/REPAIR-v02.md", "remaps dictionary keys as well as values"),
                ("s15-frizz-phase6f-observability/SPECIFICATION.md", "semantic observability and identifiability"),
            ],
        ),

        # --- 6. Missing-Witness Abstention Negative Controls (4 queries) ---
        build_q(
            "QS25",
            "abstention_negative_control",
            "What Apache Kafka consumer-group offset commit interval and Flink checkpoint barrier timeout govern Kammi V3 graph ingestion?",
            [],
            is_abstention=True,
            notes="Verified zero spans mention kafka or flink; abstention probe.",
        ),
        build_q(
            "QS26",
            "abstention_negative_control",
            "How does vector-wgpu-kernel configure NVIDIA TensorRT INT4 weight calibration and CUDA SM90 warp-specialized kernels?",
            [],
            is_abstention=True,
            notes="Verified zero spans mention tensorrt; abstention probe.",
        ),
        build_q(
            "QS27",
            "abstention_negative_control",
            "Which etcd Raft consensus election timeout and Kubernetes StatefulSet volume claims coordinate Claudia distributed training workers?",
            [],
            is_abstention=True,
            notes="Verified zero spans mention etcd, raft consensus, or kubernetes; abstention probe.",
        ),
        build_q(
            "QS28",
            "abstention_negative_control",
            "What Pinecone pod scaling policy or Qdrant HNSW gRPC sharding factor backs STORE-V2 multi-region replication?",
            [],
            is_abstention=True,
            notes="Verified zero spans mention pinecone or qdrant; abstention probe.",
        ),
    ]

    # Disjointness & integrity verification against H0 queries
    h0_texts = {q["text"] for q in h0_queries["queries"]}
    h0_gold = {sid for q in h0_queries["queries"] for sid in q["relevant_span_ids"]}
    scale_texts = {q["text"] for q in queries}
    scale_gold = {sid for q in queries for sid in q["relevant_span_ids"]}
    assert not (h0_texts & scale_texts), "Query text overlap with H0!"
    assert not (h0_gold & scale_gold), f"Gold span overlap with H0: {h0_gold & scale_gold}"

    out_obj = {
        "schema": "phoenix-hybrid-01.h0-scale.dev-queries/v1",
        "quarantine_note": "Strictly separated from BEIR, WILD panels, Flight 01, E012/FF/FAS/JEV/WTNS qualification sets, self phoenix-hybrid-01 docs/V3 nodes, and zero gold-span overlap with H0 dev_queries_h0.json.",
        "queries": queries,
    }
    OUT_PATH.write_text(json.dumps(out_obj, indent=2), encoding="utf-8")
    print(f"Wrote {len(queries)} grounded H0-SCALE queries to {OUT_PATH}")
    print(f"  answerable={sum(1 for q in queries if not q['is_abstention_probe'])} | abstention={sum(1 for q in queries if q['is_abstention_probe'])}")
    print(f"  revision_collision_with_superseded={sum(1 for q in queries if q['superseded_span_ids'])}")
    print(f"  total_gold_spans={len(scale_gold)} | overlap_with_h0_gold={len(h0_gold & scale_gold)}")


if __name__ == "__main__":
    main()
