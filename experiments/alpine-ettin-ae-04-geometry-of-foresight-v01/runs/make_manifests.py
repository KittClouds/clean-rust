"""Predecessor admission receipt, expenditure ledger, dispositions and Lacey packet manifest (AE-04).

Dispositions use the precommitted set plus one explicit label, "Not executed", for stages that
this expedition did not run. Nothing is marked Supported unless the named receipt supports it.
"""
from __future__ import annotations

import hashlib
import json
import sqlite3
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MAN = ROOT / "manifests"
AE03 = ROOT.parent / "alpine-ettin-ae-03-geometry-of-experience-v01"
AE02R = ROOT.parent / "alpine-ettin-ae-02r-reconciliation-v01"
BANK = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-04")
NOTES = ["note_c2b90ce242e24054", "note_8a74235a040443f4", "note_b6739569cabd485f", "note_388a888afd9445a4",
         "note_3b8faab4432548d3", "note_72c9768ecdfd4538", "note_adc5cdc611dc4664", "note_76a6a208c2ad4abe"]


def sha(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def load(p: Path):
    return json.loads(p.read_text(encoding="utf-8"))


def save(name, obj):
    (MAN / name).write_text(json.dumps(obj, indent=1, default=str), encoding="utf-8")


def predecessor_receipt():
    readback03 = load(AE03 / "manifests" / "REGISTRATION-READBACK.json")
    con = sqlite3.connect("file:C:/Users/shuga/AppData/Local/KammiLinkV01/notebook.sqlite?mode=ro", uri=True)
    notes = {}
    for nid in NOTES:
        row = con.execute("select title, status, authority, head_revision, content_sha256 from notebook_entries where note_id=?", (nid,)).fetchone()
        notes[nid] = None if row is None else {"title": row[0], "status": row[1], "authority": row[2],
                                              "revision": row[3], "content_sha256": row[4]}
    con.close()
    save("PREDECESSOR-ADMISSION-RECEIPT.json", {
        "schema": "ae04.predecessor_admission/1",
        "status": "admitted_read_only",
        "authority": "proposed",
        "qualification": "HOLD",
        "predecessor_runs": {
            "AE-02R": {"run_key": "research:run:alpine-ettin-ae-02r-reconciliation:ae02r-20261208t003640z:a001",
                       "readback_sha256": readback03["runs"]["alpine-ettin-ae-02r-reconciliation-v01"]["readback_sha256"],
                       "artifacts_in_manifest": readback03["runs"]["alpine-ettin-ae-02r-reconciliation-v01"]["artifacts_in_manifest"],
                       "local_hash_found_in_readback": readback03["runs"]["alpine-ettin-ae-02r-reconciliation-v01"]["local_hash_found_in_readback"]},
            "AE-03": {"run_key": "research:run:alpine-ettin-ae-03-geometry-of-experience:ae03-20261208t003653z:a001",
                      "readback_sha256": readback03["runs"]["alpine-ettin-ae-03-geometry-of-experience-v01"]["readback_sha256"],
                      "artifacts_in_manifest": readback03["runs"]["alpine-ettin-ae-03-geometry-of-experience-v01"]["artifacts_in_manifest"],
                      "local_hash_found_in_readback": readback03["runs"]["alpine-ettin-ae-03-geometry-of-experience-v01"]["local_hash_found_in_readback"]},
            "AE-03 predecessor files": {p: sha(AE03 / p) for p in [
                "manifests/SOURCE-AND-GENERATION-FREEZE.json", "manifests/GATE-DISPOSITION.json",
                "manifests/HYPOTHESIS-DISPOSITION.json", "manifests/INDEPENDENT-VERIFICATION-RECEIPT.json",
                "manifests/REGISTRATION-READBACK.json", "docs/SCIENTIST-HANDOFF.md", "docs/NEGATIVE-DATA-LEDGER.md"]},
            "AE-02R predecessor files": {p: sha(AE02R / p) for p in ["reports/AE02R-DISPOSITION.json", "reports/AE02R-RECONCILIATION-REPORT.md"]},
        },
        "notebook_records_read_only": notes,
        "notebook_access": "read-only SQLite (mode=ro) at AppData/Local/KammiLinkV01; the secrets directory was not opened",
        "library_retrieval": "AE-02R and AE-03 run records retrieved by readback in AE-03 (REGISTRATION-READBACK.json); this expedition re-checked the AE-03 receipt (exit 0)",
        "admission": "Both predecessor runs admitted as read-only lineage. No predecessor artifact or population was modified.",
    })


def dispositions():
    gates = {
        "G0": {"disposition": "Supported", "evidence": "PREDECESSOR-ADMISSION-RECEIPT.json; AE-02R and AE-03 readback hashes match local files (24/24, 62/62)"},
        "G1": {"disposition": "Supported within restricted scope", "evidence": "ANALYTICAL-WITNESS-VERIFICATION.json (47/47 checks), zero-value witness (13/13), enumerator agrees with DP on witnesses and 3 atlas spot-checks; full atlas not enumerated"},
        "G2": {"disposition": "Supported", "evidence": "witnesses A2 (1/4), A3 (1/8, entropy greedy picks A), A4 (1/4 feedback gap); random atlas shows both gaps nonzero in several cells"},
        "G3": {"disposition": "Supported within restricted scope", "evidence": "ZERO-VALUE-AND-STOP-WITNESS.json: feedback gap exactly 0 on four position-code fixtures; positive feedback gaps in random noisy/partial territories (atlas) confirm the boundary"},
        "G4": {"disposition": "Supported within restricted scope", "evidence": "APPROXIMATE-PLANNING-REGRET.json: receding-horizon depth-1 and depth-2 regret reported vs exact DP on 240 instances; ECE2, DRD and BINOCULARS not implemented"},
        "G5": {"disposition": "Not executed", "evidence": "No metareasoning certificate was constructed. Only the stop-myopia witness (cost contract) was run; it shows that naive one-step stopping loses value (not a certificate)."},
        "G6": {"disposition": "Supported within restricted scope", "evidence": "POLICY-EQUIVALENCE-VERIFICATION.json: belief-state compilation 0 mismatches over 72 instances; posterior-blind control loses value in 52/72"},
        "G7": {"disposition": "Not executed", "evidence": "No novel-target artifact was built or evaluated; no lifecycle charges accounted (D4, D5 not run)"},
        "G8": {"disposition": "Supported within restricted scope", "evidence": "EVIDENCE-DEPENDENCE-VERIFICATION.json: replays 9/10, independent 6561/6562, shared latent 9/10, derived excluded; exact under the declared model only"},
        "G9": {"disposition": "Supported within restricted scope", "evidence": "static independent-model retraction exact (incremental equals recomputation); ancestral retraction invalidates derived support; Markov-switching and continuity (E4 regime, E5) not run"},
        "G10": {"disposition": "Supported within restricted scope", "evidence": "F1 decision-sufficiency witness exact (aware 0, blind 1/8); elicitation cost not measured, so the economic half of G10 is Not executed"},
        "G11": {"disposition": "Supported within restricted scope", "evidence": "COMPLETE-PHYSICAL-EXPENDITURE-LEDGER.json records measured and not-measured components; memory, energy and most lifecycle costs are not measured"},
        "G12": {"disposition": "Supported within restricted scope", "evidence": "INDEPENDENT-VERIFICATION-RECEIPT.json: 10/10 injected defects detected; Library registration and readback recorded in REGISTRATION-READBACK.json"},
    }
    save("GATE-DISPOSITION.json", {"schema": "ae04.gates/1", "qualification": "HOLD", "authority": "proposed", "gates": gates,
                                   "note": "'Not executed' is a label added for stages with no run; it is outside the precommitted set and is used so that unexecuted work is not presented as a result."})
    H = [
        ("H1 exact sequential planning is verified against an independent enumerator on witnesses", "Supported within restricted scope"),
        ("H2 greedy whole-hypothesis information gain is strictly suboptimal (A3)", "Supported"),
        ("H3 greedy target-risk reduction is strictly suboptimal (A2)", "Supported"),
        ("H4 adaptive feedback has positive value (A4)", "Supported"),
        ("H5 adaptive feedback has zero value on the complete noiseless position code", "Supported within restricted scope"),
        ("H6 feedback and greedy regret are positive on random noisy/partial/restricted exact worlds", "Supported within restricted scope"),
        ("H7 one-step net-gain stopping loses value when a pair of actions is jointly valuable (cost contract)", "Supported within restricted scope"),
        ("H8 depth-2 receding-horizon planning nearly recovers the exact optimum on these fixtures", "Supported within restricted scope"),
        ("H9 approximate planners from the literature (ECE2, DRD, BINOCULARS) approach the optimum", "Not executed"),
        ("H10 belief-state compilation is exact on reachable states", "Supported within restricted scope"),
        ("H11 posterior-blind compression is unsafe", "Supported"),
        ("H12 compiled acquisition artifacts acquire unfamiliar functions economically", "Not executed"),
        ("H13 unnecessary internal computation can be certified and avoided", "Not executed"),
        ("H14 symmetry breaking and relaxed information gain (L5, L4 relaxed) re-examined", "Not executed (inherited from AE-03)"),
        ("H15 identity, dependence and authority are separate and each is necessary (static model)", "Supported within restricted scope"),
        ("H16 exact retraction in the static model; ancestral retraction invalidates derived support", "Supported within restricted scope"),
        ("H17 retraction under regime switching (AE-03 counterexample)", "Not executed (inherited from AE-03)"),
        ("H18 adaptive continuity with pending feedback re-executed", "Not executed (inherited from AE-03)"),
        ("H19 the recipient decision-sufficiency witness (F1) holds", "Supported"),
        ("H20 recipient elicitation is economically worthwhile", "Not executed"),
        ("H21 acquisition debt has decreased", "Not executed"),
        ("H22 Architect/Learner cooperation (AE-05) is admissible", "Not admitted"),
    ]
    save("HYPOTHESIS-DISPOSITION.json", {"schema": "ae04.hypotheses/1", "authority": "proposed", "review": "single AI agent; not human-adjudicated, not independently reviewed",
                                         "claims": [{"claim": c, "disposition": d} for c, d in H]})


def ledger():
    ana = load(MAN / "ANALYTICAL-WITNESS-VERIFICATION.json")
    atlas = load(MAN / "PLANNING-POLICY-COMPARISON.json")
    comp = load(MAN / "POLICY-EQUIVALENCE-VERIFICATION.json")
    approx = load(MAN / "APPROXIMATE-PLANNING-REGRET.json")
    start = min(p.stat().st_ctime for p in (ROOT / "contracts").iterdir())
    wall_h = round((time.time() - start) / 3600, 3)
    save("COMPLETE-PHYSICAL-EXPENDITURE-LEDGER.json", {
        "schema": "ae04.expenditure/1", "status": "PROVISIONAL_BUSY_HOST",
        "wall_hours_to_this_receipt": wall_h, "wall_ceiling_hours": 8,
        "gpu": {"used": False, "note": "all AE-04 computation so far is CPU, exact rational arithmetic"},
        "cpu_seconds_measured": {
            "analytical_witnesses_run": "not timed separately",
            "foresight_atlas_run": atlas["elapsed_s"],
            "policy_compilation_run": comp["elapsed_s"],
            "approximate_planning_run": approx["elapsed_s"]},
        "disk_bytes": {"ae04_repo_contracts_runs_manifests": sum(p.stat().st_size for p in ROOT.rglob("*") if p.is_file()),
                       "ae04_bank": sum(p.stat().st_size for p in BANK.rglob("*") if p.is_file()) if BANK.exists() else 0},
        "disk_ceiling_bytes": 20 * 2 ** 30,
        "host_memory": "not instrumented",
        "not_measured": ["peak RSS", "energy", "network/registration cost", "planning wall time per decision at scale", "retraction cost at scale", "revalidation after generation change", "failed fits (none attempted)"],
        "failed_or_superseded_runs": [
            "first receding-horizon run (budget-unbounded lookahead) superseded: manifests/superseded/APPROXIMATE-PLANNING-REGRET.r0-budget-unbounded-lookahead.json",
            "first compilation run: P2 scale defect (3 mismatches), fixed before the reported run",
            "first witness run: greedy path reporting defect, fixed before the reported run"],
        "analytical_checks": {"n": ana["n_checks"], "mismatch": ana["n_mismatch"]},
        "lacey_packets_recorded": "see LACEY-COUNTEREXAMPLE-PACKET-MANIFEST.json",
    })


def lacey():
    save("LACEY-COUNTEREXAMPLE-PACKET-MANIFEST.json", {
        "schema": "ae04.lacey_packets/1", "authority": "proposed", "qualification": "HOLD",
        "packets": [
            {"id": "L1", "responsibility": "zero adaptive value", "status": "executed", "witness": "ZERO-VALUE-AND-STOP-WITNESS.json g3_position_code", "question": "Characterise the complete-observation class where fixed design is optimal under expected cost, not only worst-case count."},
            {"id": "L2", "responsibility": "strict greedy information-gain regret", "status": "executed", "witness": "ANALYTICAL-WITNESS-VERIFICATION.json A3", "question": "Which entropy-greedy regret bounds survive when experiments have unequal costs?"},
            {"id": "L3", "responsibility": "target-specific acquisition regret", "status": "executed", "witness": "ANALYTICAL-WITNESS-VERIFICATION.json A2", "question": "When does a target-risk-greedy policy lose a jointly valuable pair?"},
            {"id": "L4", "responsibility": "informational complementarity", "status": "executed", "witness": "A2 fixture (B and C individually worthless, jointly perfect)", "question": "Is there a general test for complementarity that a one-step rule can detect?"},
            {"id": "L5", "responsibility": "symmetry-breaking acquisition", "status": "not executed", "witness": "none in this expedition", "question": "Smallest source of asymmetry restoring optimal discriminating inputs (AE-03 inherited)."},
            {"id": "L6", "responsibility": "admissible metareasoning certificates", "status": "not executed (stop-myopia witness only)", "witness": "ZERO-VALUE-AND-STOP-WITNESS.json stop_myopia_witness_A2", "question": "What bound certifies that no further search has positive net value?"},
            {"id": "L7", "responsibility": "policy and continuation equivalence", "status": "executed", "witness": "POLICY-EQUIVALENCE-VERIFICATION.json", "question": "Which planning-state distinctions must survive compression? (Answered: the normalised posterior with available actions and budget; not the recommended action.)"},
            {"id": "L8", "responsibility": "provenance sufficiency", "status": "executed (declared model)", "witness": "EVIDENCE-DEPENDENCE-VERIFICATION.json", "question": "Can dependence be inferred from data rather than declared?"},
            {"id": "L9", "responsibility": "retraction under regime switching", "status": "not executed (AE-03 counterexample inherited)", "witness": "AE-03 manifests", "question": "Smallest sufficient statistic for exact deletion under switching."},
            {"id": "L10", "responsibility": "recipient decision sufficiency", "status": "executed (F1 witness)", "witness": "ANALYTICAL-WITNESS-VERIFICATION.json F1", "question": "Does a decision-sufficient summary exist for arbitrary future decisions? Not shown."},
            {"id": "L11", "responsibility": "acquisition-debt bounds", "status": "not executed", "witness": "none", "question": "Bounds on the infimum for unknown targets when only achieved expenditure is known."},
        ]})


def main():
    predecessor_receipt()
    dispositions()
    ledger()
    lacey()
    print("manifests written")


if __name__ == "__main__":
    main()
