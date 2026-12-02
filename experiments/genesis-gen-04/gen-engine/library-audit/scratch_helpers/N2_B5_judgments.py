import json
import datetime
import os
import sys

OUT_DIR = r"C:\code land\clean-rust\experiments\genesis-gen-04\gen-engine\gate4-v02\judgments_v02\N2"
AUTHOR_VIEW = r"C:\code land\clean-rust\experiments\genesis-gen-04\gen-engine\gate4-v02\selection_v02\G4V2_AUTHOR_VIEW_R23_V01.json"

# Sparse grading spec: doc number -> (grade, relation_tag, notes).
# Any doc not listed is graded 0 / unrelated (reviewed, no connection to the query).
SPEC = {
    "Q41": {
        100: (1, "background", "Same BANK-v4 engine reached through a bridge; says missing constituents block frames, not multi-slot ASK handling."),
        131: (0, "scope_difference", "ASK-rung NLI census, a different mechanism; not BANK-v4 multi-slot handling."),
        132: (0, "scope_difference", "NLI UNKNOWN census on BANK ASK labels; not BANK-v4 multi-slot ASK behaviour."),
        177: (1, "background", "Same BANK-v4 engine CLI and bench commands; does not describe multi-slot ASK behaviour."),
        178: (3, "support", "States a multi-slot ASK is outside the BANK-v4 ABI and fails explicitly, directly answering the query."),
        179: (1, "background", "Lists BANK-v4 public frame fields including slots and complete_slots; no multi-slot ASK handling stated."),
        180: (1, "background", "Describes the BANK-v4 engine workspace and public DSL; no ASK handling stated."),
    },
    "Q42": {
        29: (2, "support", "final_plus_mean passes M1, M3 and M4 (most criteria); covers the surface question only, not the ASK rule."),
        30: (1, "background", "Provenance for the C1 results; no criteria counts or ASK outcome."),
        31: (1, "background", "Defines the M1-M4 criteria that the surface count depends on; no surface results."),
        32: (2, "support", "Reports ASK omitted at every alpha and surface: 555 of 584 truth-ASK rows unresolved, 6 harmful; no surface count."),
        33: (1, "background", "C3a census of the same observer surfaces; no criteria count or ASK result."),
        34: (1, "background", "C3a loose-end hint on the same surfaces; does not report criteria passed or ASK outcome."),
        35: (1, "background", "C3a outcome on the same surfaces; no C1 criteria count or ASK rule result."),
        36: (1, "background", "C3a interpretation of C1 risk ordering; no criteria count or ASK result."),
        45: (1, "background", "Describes C1 threshold fitting for abstain, ask and act rules; no per-surface results."),
        46: (1, "background", "Describes the uneven cap across surface families; no criteria count or ASK outcome."),
        47: (1, "background", "C1 primary-surface harm and confidence result with unfilled placeholders; no criteria count."),
        48: (2, "support", "Same final_plus_mean criteria result as DOC-029, with unfilled placeholders; no ASK outcome."),
        129: (1, "background", "NLI census depends on the ASK rung and C1; no surface criteria or ASK-across-surfaces result."),
        131: (1, "background", "Follow-up to the ASK rung; no surface-level criteria or ASK outcome reported."),
        132: (0, "scope_difference", "NLI ASK census on BANK labels; not the C1 surfaces' criteria or ASK rule results."),
    },
    "Q43": {
        29: (1, "background", "C1 observer surfaces and criteria; background to the C3a census, not a census result."),
        30: (1, "background", "C1 results provenance; background to the C3a census."),
        31: (1, "background", "C1 criteria definitions; background to what C3a compares against."),
        32: (1, "background", "C1 ASK-rule omission on the controller C3a audits; no C3a result."),
        33: (2, "support", "C3a table: no alternative score passes any harm level, with best-alternative gains per surface; no hint or C3b conclusion."),
        34: (2, "support", "States no score passes one level and product gains at 10 percent harm on all four surfaces; omits the C3b conclusion."),
        35: (2, "support", "Preregistered outcome: no score dominates, so C3b is not earned; omits the loose-end hint."),
        36: (2, "support", "States the loose-end hint at about 10 percent harm and that C3b is not earned; no pass count restated."),
        45: (1, "background", "C1 threshold fitting and HOLD run; no C3a census content."),
        46: (1, "background", "C1 cap non-uniform across families; no alternative-score or C3b content."),
        47: (1, "background", "C1 primary-surface confidence result with placeholders; no C3a content."),
        48: (1, "background", "C1 surface criteria with placeholders; background only, no C3a content."),
    },
    "Q44": {
        137: (1, "background", "Same FRIZZ-v07 run and opened-document count; no character accounting or decision result."),
        138: (2, "support", "Reports the selected v07 run accounts for all characters in 224/224 opened documents; no decision-level result."),
        139: (2, "support", "Reports all 224 outputs are input refusals, no domain ACT/ASK/ABSTAIN decision emitted, zero operational coverage."),
        140: (1, "background", "Same run's timing; cites one correct operational document, ambiguous against the no-decision finding; no character accounting."),
        189: (1, "background", "Points to REPORT.md for the v07 failure boundary; no accounting or decision result here."),
        190: (1, "background", "Describes v07 output structure and that the adapter performs no tool actions; no run result."),
        191: (1, "background", "Describes v07 output and receipt conventions; no accounting or decision result."),
        192: (1, "background", "Design rule that raw spans partition every source character; a specification, not a run result."),
        73: (0, "scope_difference", "FRIZZ-v04 release table; a different release, not the v07 run."),
    },
    "Q45": {
        101: (1, "background", "Counts component-local and cross-component failures across the 21 frozen fixtures; not the probe or modification check."),
        102: (2, "support", "States zero production files were modified under a strictly diagnostic no-repair policy; no probe result."),
        103: (0, "unrelated", ""),
        104: (2, "support", "Reports the auxiliary budget-saturation probe confirmed a cross-component contract failure under MAX_MODEL_WINDOWS=20."),
        193: (1, "background", "Trace analysis command for the same counterfactual investigation; no probe or modification result."),
        194: (1, "background", "Native crate test command in the same investigation; no probe or modification result."),
        195: (1, "background", "Describes the same strictly diagnostic tracing harness; no probe or modification result."),
        196: (2, "support", "Reports zero modifications to production paths under the diagnostic run; no probe result."),
    },
    "Q46": {
        109: (1, "background", "Sandbox isolating preprocessing and frozen readouts; no transfer or MLP-stage result."),
        110: (2, "support", "Reports the 64-unit MLP stage hurt unseen-grammar performance, dual-depth falling 66.7 to 40.0 percent; no zero-shot figure."),
        111: (2, "support", "Reports dual-depth transfers zero-shot to 100 percent on fresh unseen grammar; no MLP-stage result."),
        112: (1, "background", "Lists tests and a next mutation for the same experiment; no transfer or MLP result."),
    },
    "Q47": {
        29: (3, "support", "layer_m4_final harm on HOLD (1.1 percent) was lower than on CAL (3.3 percent); M1 failed narrowly."),
        30: (1, "background", "Results provenance; states HOLD was scored once; no harm figures."),
        31: (1, "background", "Defines the M1 transfer rule comparing hold and calibration harm; no observed values."),
        32: (1, "background", "ASK-rule omission on the surfaces; no hold versus calibration comparison."),
        45: (1, "background", "Describes fitted calibration thresholds and the HOLD run; no harm values."),
        46: (1, "background", "Cap uneven across families; no hold versus calibration comparison."),
        47: (1, "scope_difference", "Hold versus calibration harm on the primary surface, values unfilled; not the layer_m4_final reading."),
        48: (2, "support", "Same layer_m4_final statement as DOC-029 with unfilled placeholders; direction given, figures missing."),
    },
    "Q48": {
        29: (1, "background", "Surface criteria result; mentions full_mean's ACT rule, not the ASK rule."),
        30: (1, "background", "C1 results provenance; no ASK-rule outcome."),
        31: (1, "background", "Criteria definitions; no ASK-rule result."),
        32: (3, "support", "No ASK threshold reached the loosest precision target; 555 of 584 truth-ASK rows unresolved, 6 executed harmful."),
        33: (1, "background", "C3a risk-score census on the C1 controller; ACT-side, no ASK result."),
        34: (1, "background", "C3a loose-end hint on the C1 controller; ACT-side, no ASK result."),
        35: (1, "background", "C3a outcome on the C1 controller; ACT-side, no ASK result."),
        36: (1, "background", "C3a interpretation of C1 risk ordering; ACT-side, no ASK result."),
        45: (1, "background", "Describes fitting thresholds for abstain, ask and act rules; no ASK results."),
        46: (1, "background", "Cap uneven across families; no ASK-rule outcome."),
        47: (1, "background", "Confidence-threshold ACT result on the primary surface; no ASK-rule outcome."),
        48: (1, "background", "Surface criteria with placeholders; no ASK-rule outcome."),
        129: (1, "background", "NLI census depends on the ASK rung; no performance result."),
        131: (1, "background", "Follow-up to the ASK rung motivated by its weakness; no performance result."),
        132: (1, "scope_difference", "NLI-based ASK census: ASK precision and recall ceiling for a different head, not the C1 ASK rule."),
    },
    "Q49": {
        73: (0, "scope_difference", "FRIZZ-v04 release table with no timing or memory for the v07 run."),
        75: (0, "scope_difference", "FRIZZ-v04 throughput and RSS; a different release, not the selected v07 run."),
        137: (1, "background", "Same FRIZZ-v07 run and opened-document count; no time or memory figures."),
        138: (1, "background", "Same run's span and block accounting; no time or memory figures."),
        139: (1, "background", "Same run's refusal outputs; no time or memory figures."),
        140: (3, "support", "Reports 134.04 s and 5,016 NLI pairs for the selected 224-document run; RSS given only for an earlier run."),
        189: (1, "background", "Points to REPORT.md for the same v07 run's performance; no figures in this excerpt."),
    },
    "Q50": {
        29: (0, "scope_difference", "C1 controller result, not the C3a bootstrap-guard comparison."),
        30: (0, "scope_difference", "C1 provenance record, not the C3a bootstrap-guard comparison."),
        31: (0, "scope_difference", "C1 criteria definitions, not the C3a bootstrap-guard comparison."),
        32: (0, "scope_difference", "C1 ASK-rule result, not the C3a bootstrap-guard comparison."),
        33: (2, "support", "C3a table gives best-alternative gains per C1 surface at each harm level; omits the bootstrap-guard result."),
        34: (3, "support", "States only the primary surface's 10-percent-harm product gain clears the bootstrap guard."),
        35: (1, "background", "C3a outcome on the same census; no bootstrap-guard statement."),
        36: (1, "background", "C3a discussion of loose-end gains; no bootstrap-guard statement."),
        45: (0, "scope_difference", "C1 threshold fitting, not the C3a bootstrap-guard comparison."),
        46: (0, "scope_difference", "C1 cap across families, not the C3a bootstrap-guard comparison."),
        47: (0, "scope_difference", "C1 primary-surface result, not the C3a bootstrap-guard comparison."),
        48: (0, "scope_difference", "C1 surface criteria, not the C3a bootstrap-guard comparison."),
    },
}

QIDS = ["Q41", "Q42", "Q43", "Q44", "Q45", "Q46", "Q47", "Q48", "Q49", "Q50"]


def main():
    with open(AUTHOR_VIEW, encoding="utf-8") as fh:
        view = json.load(fh)
    corpus_ids = [d["doc_id"] for d in view["docs"]]
    expected_ids = [f"G4V2-DOC-{i:03d}" for i in range(1, 201)]
    if corpus_ids != expected_ids:
        sys.exit("corpus doc_ids do not match expected G4V2-DOC-001..200")

    os.makedirs(OUT_DIR, exist_ok=True)
    ts = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

    for qid in QIDS:
        spec = SPEC[qid]
        for k in spec:
            if not (1 <= k <= 200):
                sys.exit(f"{qid}: spec key out of range {k}")
        records = []
        for i, did in enumerate(expected_ids, start=1):
            grade, tag, notes = spec.get(i, (0, "unrelated", ""))
            if grade == 0 and tag == "unrelated":
                notes = ""
            records.append({"doc_id": did, "grade": grade, "relation_tag": tag, "notes": notes})

        doc_ids = [r["doc_id"] for r in records]
        assert len(records) == 200, qid
        assert len(set(doc_ids)) == 200, qid
        for r in records:
            assert r["grade"] in (0, 1, 2, 3), (qid, r)
            if r["grade"] == 0 and r["relation_tag"] == "unrelated":
                assert r["notes"] == "", (qid, r)
            else:
                assert r["notes"] and len(r["notes"].split()) <= 25, (qid, r)

        payload = {
            "query_id": qid,
            "annotator": "N2",
            "records": records,
            "provenance": {
                "role": "annotator",
                "annotator_id": "N2",
                "session": "unknown",
                "model": "claude-haiku-5-5",
                "batch": "B5",
                "date_utc": ts,
            },
        }
        path = os.path.join(OUT_DIR, f"{qid}.json")
        with open(path, "w", encoding="utf-8") as fh:
            json.dump(payload, fh, indent=2)

        with open(path, encoding="utf-8") as fh:
            back = json.load(fh)
        assert len({r["doc_id"] for r in back["records"]}) == 200
        counts = {g: sum(1 for r in back["records"] if r["grade"] == g) for g in (3, 2, 1, 0)}
        unresolved = sum(1 for r in back["records"] if r["grade"] == "unresolved")
        print(f"{qid} {path} 3={counts[3]} 2={counts[2]} 1={counts[1]} 0={counts[0]} unresolved={unresolved}")


if __name__ == "__main__":
    main()
