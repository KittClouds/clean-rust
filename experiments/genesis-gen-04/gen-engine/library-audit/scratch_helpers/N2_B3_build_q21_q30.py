import json
import os
import datetime

BASE = r"C:\code land\clean-rust\experiments\genesis-gen-04\gen-engine\gate4-v02\judgments_v02\N2"

# Per-query judgments: (doc number, grade, relation tag, note).
# Any doc number not listed is graded 0 / unrelated after topical review of the 200 excerpts.
SPEC = {}

SPEC["Q21"] = [
    (93, 1, "support", "Pre-start identity and tool-set check on the read-only Library route; not a gateway end-to-end result."),
    (105, 2, "support", "Dated v02 reconciliation derived from the successful v01 V3 seal; partial confirmation of the gateway run."),
    (106, 1, "support", "Supervision and restart limits of the gateway; no pre-login service, so readiness is qualified."),
    (107, 1, "support", "Earlier gateway task exit 0xFFFFFFFF with unresolved cause; a status caveat, not verification."),
    (108, 2, "support", "Confirms node membership and hash read-backs but not edge-type receipts, so verification is partial."),
    (135, 1, "support", "Library connection supplies references; describes boundaries rather than verifying the live gateway."),
    (136, 1, "support", "Library MCP described as a read-only reference source; no verification outcome reported."),
    (174, 1, "support", "Tool mapping for the Library reader with trace and survey unexposed; capability limits only."),
    (175, 1, "support", "Reader scope does not expose the approved QPS artifact; a connection limit, not a verification."),
    (176, 1, "support", "Calls the Library connection a real pilot but not a full-library explorer; partial status only."),
]

SPEC["Q22"] = [
    (57, 1, "scope_difference", "Representation estimates show no advantage on the primary causal/correctness cell, a different cell from the queried population."),
    (58, 1, "support", "Interpretive correction to the VCS-0c reconstruction study; no arm-level comparison stated."),
    (59, 1, "scope_difference", "Neural arms beat cheap only on encoder/correctness, not on the queried observer_correctness population."),
    (60, 2, "support", "On the primary observer_correctness population neither operational surface recovers enough geometry; partial answer."),
    (165, 3, "support", "Gate table shows the neural-beats-cheap gate fails and G3-CHEAP is the best arm."),
    (166, 3, "support", "Frozen hidden-state estimator gain +0.029 with interval spanning zero; no geometry beyond the cheap arm."),
    (167, 2, "support", "Defines the primary observer_correctness population for the arm comparison; context only."),
    (168, 3, "support", "Per-arm CIs: only G3-CHEAP excludes zero; neural arm intervals include zero."),
]

SPEC["Q23"] = [
    (89, 1, "support", "Same Phase 1 fabric lane; head agreement is a consistency check, not a balanced accuracy value."),
    (90, 3, "support", "Reports 0.754 balanced accuracy at epoch 8 for the Phase 1 frozen-checkpoint learning targets."),
    (91, 1, "support", "Phase 1 gradient-path check and collapse discussion; no balanced accuracy value given."),
    (92, 1, "support", "Same lane frozen architecture and split note; no balanced accuracy reported."),
    (169, 1, "scope_difference", "Phase 3 P3-BALANCED lane discussion; no balanced accuracy value for the Phase 1 targets."),
    (170, 1, "scope_difference", "Phase 3 metric values are other measures, not the epoch-8 Phase 1 balanced accuracy."),
    (171, 1, "scope_difference", "States 0.500 balanced accuracy for Phases 1-2, a different phase and figure from the epoch-8 value."),
]

SPEC["Q24"] = [
    (75, 0, "scope_difference", "FRIZZ-v04 per-request latency; a different system from the BANK-v4 engine."),
    (78, 0, "scope_difference", "Forge measurement requirements including latency; not BANK-v4 per-case latency."),
    (85, 0, "scope_difference", "BONSAI-05 graph speedup ratios; a different engine from BANK-v4."),
    (140, 0, "scope_difference", "FRIZZ-v07 inference timing; a different system from BANK-v4."),
    (177, 2, "support", "Describes the BANK-v4 bench command for the requested runs but reports no per-case latency."),
    (178, 1, "support", "BANK-v4 ACT/ASK semantics and work caps; no latency reported."),
    (179, 1, "support", "BANK-v4 public frame fields for the same engine; no timing content."),
    (180, 1, "support", "Same engine's independent workspace status; no latency reported."),
]

SPEC["Q25"] = [
    (157, 3, "support", "States Bend execution cannot begin on this Windows host without a supported host; no match-stream results exist."),
    (158, 1, "support", "Describes BEND-AC-00 fixture families and tuple format; no measured match-stream results."),
    (159, 1, "support", "Describes sealing the ordered match stream in phase 1; no measured results reported."),
    (160, 1, "support", "Lists later phases gated on phase 1; planned measurements are not reported."),
]

SPEC["Q26"] = [
    (53, 1, "support", "FAS-R1 design audit; no GRAM claim and no sensor qualification accuracy stated."),
    (54, 2, "support", "Sets the reporting rule for sensor-qualification failure in R1; no accuracy value supplied."),
    (55, 1, "support", "Defines R1 selection score and selection loss; not a sensor qualification accuracy."),
    (56, 2, "support", "FAS-00 closure is SENSOR_FAIL_NO_SIGNAL and R1 may not use its caches; no R1 sensor accuracy."),
    (153, 1, "support", "FAS-R1 executor directive on canonical merge subfamily; no sensor accuracy."),
    (154, 1, "support", "FAS-R1 compute curve reporting; no sensor qualification result."),
    (155, 3, "support", "States R1 construction stops before sensor qualification, so no qualification occurred."),
    (156, 1, "support", "FAS-R1 clause kinds for the validator; no sensor accuracy."),
]

SPEC["Q27"] = [
    (75, 0, "scope_difference", "FRIZZ-v04 states no GPU requirement; a different system from the Forge analysis."),
    (78, 1, "support", "Forge candidate reports GPU memory among metrics; names no GPU model."),
    (80, 1, "support", "Forge CPU/GPU schedule qualification pending; no GPU model named."),
    (133, 1, "support", "Forge gate treats CUDA as an unqualified candidate with CPU as reference; no GPU model named."),
    (135, 1, "support", "Forge described as the candidate document backend; no GPU model stated."),
    (136, 1, "support", "Forge analysis runner responsibilities; no GPU model stated."),
    (140, 0, "scope_difference", "FRIZZ-v07 run used no GPU; a different system from the Forge analysis."),
]

SPEC["Q28"] = [
    (101, 3, "support", "Reports 12 fixtures classed component-local defect out of the 21 frozen fixtures."),
    (102, 1, "support", "Same counterfactual report; states no production files modified, no fixture count."),
    (103, 1, "support", "Heading from the same counterfactual report; no fixture classification."),
    (104, 1, "support", "Auxiliary 21-region probe in the same report; a cross-component result, not the defect count."),
    (193, 1, "support", "Pipeline command for the same investigation; no defect count."),
    (194, 1, "support", "Native test command for the same investigation; no defect count."),
    (195, 1, "support", "Describes the same investigation harness and stages; no defect count."),
    (196, 1, "support", "Zero-modification statement for the same investigation; no defect count."),
]

SPEC["Q29"] = [
    (65, 1, "support", "FAS-S09 v09 analytic formulas; same protocol, no layer indices or embedding note."),
    (66, 1, "support", "FAS-S09 v09 FP32/FP64 geometry note; same protocol, no layer coverage stated."),
    (67, 1, "support", "FAS-S09 version history and preflight context; no layer indices."),
    (68, 1, "support", "FAS-S09 archived artifacts and replay status; no layer indices."),
    (141, 1, "support", "Per-layer four-cell readout design for FAS-S09; no layer index range given."),
    (142, 1, "support", "FAS-S09 result-readiness and no-authorization rules; no layer coverage."),
    (143, 3, "support", "States layers 1 through 16 are covered and excludes the embedding output (hidden-state index 0)."),
    (144, 1, "support", "FAS-S09 test split and label rules; no layer indices."),
]

SPEC["Q30"] = [
    (25, 3, "support", "Refusing every input cannot create semantic recovery or complete qualified cases."),
    (26, 1, "support", "Same contract's source-selection and baseline rules; no refusal-credit statement."),
    (27, 1, "support", "Same contract's semantic view rules; no refusal-credit statement."),
    (28, 2, "support", "Strict evidence exactness is one required part of complete qualified cases; refusal credit not stated."),
]


def build(qid, entries):
    m = {}
    for num, grade, tag, note in entries:
        assert num not in m, (qid, num)
        assert 1 <= num <= 200
        if grade == 0 and tag == "unrelated":
            assert note == ""
        else:
            assert note.strip() != "", (qid, num)
            assert len(note.split()) <= 25, (qid, num, note)
        m[num] = (grade, tag, note)
    records = []
    for n in range(1, 201):
        g, tag, note = m.get(n, (0, "unrelated", ""))
        records.append({
            "doc_id": "G4V2-DOC-%03d" % n,
            "grade": g,
            "relation_tag": tag,
            "notes": note,
        })
    return {
        "query_id": qid,
        "annotator": "N2",
        "records": records,
        "provenance": {
            "role": "annotator",
            "annotator_id": "N2",
            "session": "unknown",
            "model": "claude-haiku-5-5",
            "batch": "B3",
            "date_utc": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        },
    }


def main():
    os.makedirs(BASE, exist_ok=True)
    for qid in sorted(SPEC):
        doc = build(qid, SPEC[qid])
        path = os.path.join(BASE, qid + ".json")
        with open(path, "w", encoding="utf-8") as f:
            json.dump(doc, f, ensure_ascii=False, indent=2)
        with open(path, encoding="utf-8") as f:
            back = json.load(f)
        ids = [r["doc_id"] for r in back["records"]]
        assert len(ids) == 200 and len(set(ids)) == 200, qid
        counts = {k: 0 for k in ["3", "2", "1", "0", "unresolved"]}
        for r in back["records"]:
            counts[str(r["grade"])] += 1
        print(qid, path, counts)


if __name__ == "__main__":
    main()
