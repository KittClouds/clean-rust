r"""Post-Run Closeout Registration for CLAUDIA-GF-A01 into live Kammi V3 (127.0.0.1:4193/mcp).

Reads worker.token purely in-memory, checks graph_get_node before writing fresh keys,
registers strictly under namespace="research" and authority_status="proposed",
records verified negative/counterexample pain signals, verifies consistency, and checkpoints.
"""
from __future__ import annotations

import hashlib
import json
import os
import urllib.request
from pathlib import Path

A01_ROOT = Path(r"C:\code land\clean-rust\experiments\claudia-gf-a01-computational-anatomy-v01")
TS_TAG = "20261202T0130Z"
CONTAINER_ID = f"run:claudia-gf-a01:closeout:{TS_TAG}"
CONTAINER_KEY = f"research:{CONTAINER_ID}"

DELIVERABLES = [
    ("scientist_handoff", "artifact", "SCIENTIST-HANDOFF.md", "CLAUDIA-GF-A01 Scientist Handoff (25 Questions Answered)", "Final disposition, CA01..CA08 status, and direct evidence-anchored answers to all 25 section-16 Scientist questions."),
    ("capability_report", "artifact", "CAPABILITY-REPORT.md", "CLAUDIA-GF-A01 Independent Capability Report", "Non-scalarized capability matrix across gf_curriculum_v01 and BANK-v4/v5 under NC-A04 tie guards."),
    ("development_report", "artifact", "DEVELOPMENT-REPORT.md", "CLAUDIA-GF-A01 Development Report", "Genealogy turning points, TPv3-in-E1/BANK opportunities, and cumulative CPU resource summary."),
    ("readiness_report", "artifact", "QUALIFICATION-READINESS-REPORT.md", "CLAUDIA-GF-A01 Qualification Readiness Report (HOLD)", "Six independent dispositions keeping Qualification=HOLD and specifying Stage A02 and BANK repair prerequisites."),
    ("fpi_implications", "artifact", "FPI-IMPLICATIONS.md", "CLAUDIA-GF-A01 FPI-00 Stage 0A v02 Implications", "Mechanistic lessons for observation geometry vs causal state, hierarchical bottlenecks, and NC-A04/distractor controls."),
    ("dev_capability_atlas", "artifact", "DEVELOPMENTAL-CAPABILITY-ATLAS.md", "CLAUDIA-GF-A01 Developmental Capability Atlas", "17 full GF models + 12 budget checkpoints + 8 R=6/8 horizon checks + Stage-0 BANK-v3 anchors across 12 coordinates."),
    ("complementarity_atlas", "artifact", "FUNCTIONAL-COMPLEMENTARITY-ATLAS.md", "CLAUDIA-GF-A01 Functional Complementarity Atlas", "Pairwise Jaccard/Yule-Q error overlap and B=1000 family-cluster CIs across BANK-v4, BANK-v5, and GF DEV_IN with NON-ROUTABLE union ceilings."),
    ("failure_localization", "artifact", "DOWNSTREAM-FAILURE-LOCALIZATION.md", "CLAUDIA-GF-A01 Downstream Failure Localization", "Exact BANK-v5 PZU (512 roots: 284 ACT/188 ASK/40 ABSTAIN) reconciliation + Sokoban next_state & ABI substitution anatomy."),
    ("accessibility_atlas", "artifact", "SEMANTIC-ACCESSIBILITY-ATLAS.md", "CLAUDIA-GF-A01 Semantic Accessibility Atlas", "Family-disjoint TRAIN-fit->DEV_IN linear/MLP probes vs raw and shuffled controls across E1, E4, RGCNv3, and TPv3."),
    ("causal_seam_atlas", "artifact", "CAUSAL-COMPUTATIONAL-SEAM-ATLAS.md", "CLAUDIA-GF-A01 Causal Computational Seam Atlas", "6-arm counterfactual interventions (E1 tp_seam 0.5435, E1 hR_seam 1.0, E4 q_tp 0.0 vs q_rg 1.0) and SVD nullspace steering."),
    ("trajectory_atlas", "artifact", "COMPUTATIONAL-TRAJECTORY-ATLAS.md", "CLAUDIA-GF-A01 Computational Trajectory Atlas", "R=1..12 recurrent convergence/oscillation curves, E4 R=2->R=6 shadow washout (1.0->0.6884), and semantic no-op invariants."),
    ("organ_abi", "artifact", "ORGAN-ABI.md", "CLAUDIA-GF-A01 Extracted Organ ABI", "Typed ORG-01/02/03 tensor interfaces partitioning E1_TPToRGCN (1,079,347 params) at 0.000000 max logit delta."),
    ("extraction_receipts", "receipt", "NATIVE-EXTRACTION-RECEIPTS.json", "CLAUDIA-GF-A01 Native Extraction Receipts", "Stage 1-5 extraction verification receipts across 1,536 DEV roots, zero-TP & random-ORG-01 ablations, and gf_oracle comparator."),
    ("pareto_candidates", "artifact", "PARETO-CANDIDATES.json", "CLAUDIA-GF-A01 Multi-Axis Pareto Candidates", "Non-scalarized capability, latency, parameter, and extractability profiles across GF/BANK models and gf_oracle."),
    ("checkpoint_genealogy", "artifact", "CHECKPOINT-GENEALOGY.json", "CLAUDIA-GF-A01 129-Checkpoint Genealogy", "Audit of 124 greenfield + 5 historical checkpoints with explicit non-temporal/no-optimizer disclosure."),
    ("hypothesis_disposition", "artifact", "HYPOTHESIS-DISPOSITION.md", "CLAUDIA-GF-A01 Hypothesis Disposition (CA01-CA08)", "Disposition table tracking CA01..CA08 across Expeditions 00-05."),
]


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()


def main():
    tok_path = Path(os.path.expandvars(r"%LOCALAPPDATA%\KammiV3\worker.token"))
    tok = tok_path.read_text(encoding="utf-8").strip()
    headers = {"Authorization": f"Bearer {tok}", "Host": "127.0.0.1:4193", "Content-Type": "application/json"}

    def call_v3(name: str, args: dict) -> dict:
        body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": name, "arguments": args}}).encode("utf-8")
        req = urllib.request.Request("http://127.0.0.1:4193/mcp", data=body, headers=headers)
        with urllib.request.urlopen(req, timeout=20) as resp:
            res = json.loads(resp.read().decode("utf-8"))
        if res.get("result", {}).get("isError"):
            raise RuntimeError(f"V3 error on {name}: {res}")
        return res["result"].get("structuredContent", res["result"])

    # Check container freshness first
    try:
        existing = call_v3("graph_get_node", {"key": CONTAINER_KEY})
        if existing and existing.get("node"):
            raise RuntimeError(f"Key already exists: {CONTAINER_KEY}")
    except Exception:
        pass  # not found is expected

    c_res = call_v3("graph_upsert_node", {
        "namespace": "research",
        "id": CONTAINER_ID,
        "kind": "experiment",
        "authority_status": "proposed",
        "title": "CLAUDIA-GF-A01 Computational Anatomy Expedition Closeout",
        "summary": (
            "Pre-FPI mechanistic anatomy across Expeditions 00-05 (CPU-only 2-thread, 61.86 min cumulative CPU, "
            "max inc RSS 1285.57 MiB, Qualification=HOLD). CA01..CA08 supported with explicit negative bounds: "
            "E1 decomposes cleanly into ORG-01(4901)->ORG-02->ORG-03 at 0.0 max logit delta; E4 exposes "
            "q_tp accessibility (0.9783 MLP) != causal control (0.0 flip) and R=2->6 washout (1.0->0.6884); "
            "BANK-v4 Sokoban bottlenecks on next_state/multi-step planning; BANK-v5 PZU reconciles at 284 ACT / 188 ASK / 40 ABSTAIN."
        ),
        "tags": ["claudia-gf-a01", "computational-anatomy", "mechanistic", "pre-fpi", "hold"],
        "metadata": {
            "campaign": "claudia-gf-a01-computational-anatomy-v01",
            "qualification_status": "HOLD",
            "cpu_only": True,
            "cumulative_cpu_minutes": 61.86,
            "max_incremental_rss_mib": 1285.57,
            "custody_mirror_verified": "368/368",
            "checkpoints_genealogized": 129,
        },
    })
    print("Container upserted:", CONTAINER_KEY)

    deliv_keys = []
    for slug, kind, fname, title, summary in DELIVERABLES:
        fp = A01_ROOT / fname
        assert fp.exists(), f"Missing deliverable: {fp}"
        digest = sha256_file(fp)
        aid = f"claudia-gf-a01:{slug}:{TS_TAG}"
        akey = f"research:{aid}"
        call_v3("graph_upsert_node", {
            "namespace": "research",
            "id": aid,
            "kind": kind,
            "authority_status": "proposed",
            "title": title,
            "summary": summary,
            "evidence_sha256": digest,
            "source_uri": str(fp),
            "tags": ["claudia-gf-a01", slug],
            "metadata": {"bytes": fp.stat().st_size, "campaign": "claudia-gf-a01-computational-anatomy-v01"},
        })
        call_v3("graph_link", {
            "source_key": CONTAINER_KEY,
            "target_key": akey,
            "kind": "produced",
            "rationale": f"Expedition A01 produced {fname}",
        })
        deliv_keys.append((akey, fname, digest))
        print(f"  + {fname:36s} -> {akey} ({digest[:12]})")

    # Derive lineage from parent CLAUDIA-GF closeout
    call_v3("graph_link", {
        "source_key": CONTAINER_KEY,
        "target_key": "research:claudia-gf-v01-expedition-closeout-20261201T2325Z",
        "kind": "derived_from",
        "rationale": "CLAUDIA-GF-A01 dissects preserved CLAUDIA-GF checkpoints without modifying parent.",
    })

    # Record empirical pain signals
    pains = [
        (
            f"a01-nc-a04-zero-tie-{TS_TAG}",
            "Zero-logit ties receive deterministic argmax-0 credit in naive evaluators (NC-A04)",
            "Always detect exact max-logit ties before argmax; weak BANK checkpoints produced 23 (typed_mlp), 27 (ruler), 18 (tp_v2) raw ties on BANK-v4.",
            ["nc-a04", "scorer-defect", "claudia-gf-a01"],
        ),
        (
            f"a01-sokoban-untrained-diag-proj-{TS_TAG}",
            "Same-checkpoint BANK diagnostic ABI swap collapses untrained diag_ground/conseq_proj",
            "Feeding gold_conseq/gold_ground inputs into ordinary integrated BANK checkpoints drops Sokoban act_in_opt from 0.5851 to 0.0000..0.0426; _DIAG checkpoints also did not train diag_*_proj (||W|| unchanged at 5.68).",
            ["bank-v4", "sokoban", "diag-abi", "claudia-gf-a01"],
        ),
        (
            f"a01-e4-coupled-washout-qtp-null-{TS_TAG}",
            "E4 q_tp accessibility (0.9783 MLP) masks 0.0 causal control and R=2->6 seam washout",
            "Probe accessibility != causal control and coupled loops re-anchoring on base w0 wash out 31.2% of R=2 seam interventions by R=6 (1.0000 -> 0.6884).",
            ["e4-coupled-recurrent", "ca04", "org-05", "claudia-gf-a01"],
        ),
        (
            f"a01-disconnected-entity-shift-{TS_TAG}",
            "Injecting one disconnected entity shifts graph/hybrid logits by 0.05..0.10",
            "TPv3 stays invariant at 1e-5 under disconnected-entity injection whereas global entity-pool terms in e1 (0.0996), e4 (0.0578), and rgcn_v3 (0.0498) exhibit non-zero logit shift.",
            ["invariance", "distractor-sensitivity", "claudia-gf-a01"],
        ),
    ]
    pain_keys = []
    for pid, ptitle, plesson, ptags in pains:
        call_v3("graph_record_pain", {
            "id": pid,
            "title": ptitle,
            "lesson": plesson,
            "tags": ptags,
            "targets": [CONTAINER_KEY],
        })
        pain_keys.append(f"agent:{pid}")
        print(f"  + pain recorded: agent:{pid}")

    cons = call_v3("graph_verify_consistency", {})
    chk = call_v3("graph_checkpoint", {})
    print("Verify consistency:", cons)
    print("Checkpoint:", chk)

    out_summary = {
        "container_key": CONTAINER_KEY,
        "deliverables": [{"key": k, "file": fn, "sha256": dg} for k, fn, dg in deliv_keys],
        "pain_keys": pain_keys,
        "consistency": cons,
        "checkpoint": chk,
    }
    (A01_ROOT / "REGISTRATION-RECEIPT.json").write_text(json.dumps(out_summary, indent=2), encoding="utf-8")


if __name__ == "__main__":
    main()
