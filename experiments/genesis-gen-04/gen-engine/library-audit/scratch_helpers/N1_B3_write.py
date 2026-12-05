import json
import os
import sys

OUT_DIR = r"C:\code land\clean-rust\experiments\genesis-gen-04\gen-engine\gate4-v02\judgments_v02\N1"
DATE_UTC = "2026-11-30T09:29:22Z"

# Per-query overrides: doc number -> (grade, relation_tag, notes).
# Every doc not listed is grade 0, relation_tag "unrelated", empty notes.
OV = {
    "Q21": {
        93: (1, "support", "Describes Library connector identity and tool-scope verification; not an end-to-end verdict."),
        105: (2, "support", "Dated reconciliation derived from the successful v01 V3 seal; supports the gateway run but does not itself verify it."),
        106: (1, "support", "Gateway supervision and restart status; no pre-login service; not end-to-end verification."),
        107: (1, "support", "Earlier gateway task exit cause unresolved; related status only."),
        108: (3, "support", "States verified node membership and hash read-backs; explicitly no edge-type receipt."),
        135: (1, "scope_difference", "Library connection role as reference source; no verification status."),
        136: (1, "scope_difference", "Lists Library MCP as read-only reference source; no verification result."),
        173: (0, "scope_difference", "LAMPlight command invocations only; no verification status."),
        174: (1, "support", "Library tool mapping for the LAMPlight prototype; operational state, not end-to-end verification."),
        175: (1, "support", "Reader scope blocks read_artifact for the QPS record; partial connection status."),
        176: (1, "support", "Library-connected pilot with reader-scope limits; not a full-library verification."),
    },
    "Q22": {
        57: (2, "support", "Representation-derived estimates show no advantage on the primary causal/correctness cell; insufficient for the gate."),
        58: (1, "scope_difference", "Interpretive correction to the VCS-0 interpretation; no arm comparison stated."),
        59: (1, "scope_difference", "Neural wins on encoder/correctness only; the question targets the primary observer_correctness population."),
        60: (2, "support", "On the primary observer_correctness population neither operational surface recovers enough geometry; VCS-1b not earned."),
        165: (3, "support", "Gate 5 fails: G3-CHEAP is the best arm, so neural arms do not beat cheap."),
        166: (3, "support", "Frozen hidden-state estimator gain spans zero, adding no geometry beyond the cheap 25-statistic approximation."),
        167: (1, "scope_difference", "Describes the primary observer_correctness population but gives no arm comparison."),
        168: (3, "support", "Neural arms' confidence intervals include zero; only G3-CHEAP excludes zero versus G2."),
    },
    "Q23": {
        16: (0, "scope_difference", "Balanced accuracy outputs of FAS-S12; a different system with no fabric value."),
        70: (0, "scope_difference", "Lists balanced accuracy outputs for FAS-S12; no fabric value."),
        89: (1, "support", "Same Phase 1 fabric lane; head agreement check, no balanced accuracy value."),
        90: (3, "support", "Epoch-8 balanced accuracy 0.754 for the Phase 1 frozen-checkpoint learning targets."),
        91: (1, "support", "Same fabric lane; gradient-path check at about 1.0 subset accuracy, not balanced accuracy."),
        92: (1, "support", "Same fabric lane architecture and contract; no balanced accuracy value."),
        128: (0, "scope_difference", "Balanced accuracy metrics for FAS-S06; a different system."),
        149: (0, "scope_difference", "Causal lane (MiniCPM), not the bidirectional fabric."),
        150: (0, "scope_difference", "Causal lane integration note; not the bidirectional fabric."),
        151: (0, "scope_difference", "Causal lane depth-diversity caveat; not the bidirectional fabric."),
        152: (0, "scope_difference", "Causal lane surface architecture; not the bidirectional fabric."),
        169: (1, "support", "Phase 3 fabric lane shared-simulator labels; no balanced accuracy value."),
        170: (1, "scope_difference", "Phase 3 alias accuracies (0.7509, 0.8360) are different heads and phase."),
        171: (1, "scope_difference", "Reports 0.500 balanced accuracy for Phases 1-2, a different phase and measure from the epoch-8 value."),
        172: (1, "support", "Phase 3 fabric lane label list; no balanced accuracy value."),
    },
    "Q24": {
        75: (0, "scope_difference", "FRIZZ-v04 throughput and latency; not the BANK-v4 engine."),
        100: (1, "support", "Bridge invokes the unchanged BANK-v4 exact engine; no latency reported."),
        140: (0, "scope_difference", "FRIZZ-v07 run timing; not BANK-v4 per-case latency."),
        177: (1, "support", "BANK-v4 CLI and bench command; bench checks allocations, no latency reported."),
        178: (1, "support", "BANK-v4 semantics and work caps; no latency reported."),
        179: (1, "support", "BANK-v4 public frame schema; no latency reported."),
        180: (1, "support", "BANK-v4 workspace note; no latency reported."),
    },
    "Q25": {
        157: (3, "support", "States Bend execution cannot begin on this Windows host; no match-stream results exist."),
        158: (1, "support", "Describes the fixture families and format; no measured results."),
        159: (2, "support", "Phase 1 seals the ordered match stream and fixture; no measured results reported."),
        160: (1, "support", "Lists later measurement phases; none measured yet."),
    },
    "Q26": {
        53: (1, "support", "FAS-R1 design audit context; no sensor qualification accuracy reported."),
        54: (2, "support", "Requires reporting sensor failure if sensor qualification fails; no accuracy given."),
        55: (1, "support", "FAS-R1 selection scoring context; no sensor accuracy."),
        56: (1, "scope_difference", "FAS-00 sensor closure (SENSOR_FAIL_NO_SIGNAL), a different project; no FAS-R1 accuracy."),
        113: (0, "scope_difference", "FAS-S01 sensor cartography; a different project."),
        114: (0, "scope_difference", "FAS-S01 diagnostic; a different project."),
        115: (0, "scope_difference", "FAS-S01 protocol seal; a different project."),
        116: (0, "scope_difference", "FAS-S01 read-only contract; a different project."),
        153: (1, "support", "FAS-R1 executor directive; no sensor accuracy."),
        154: (1, "support", "FAS-R1 compute curve directive; no sensor accuracy."),
        155: (2, "support", "Stage 0 readiness explicitly excludes sensor qualification, so no FAS-R1 sensor result exists."),
        156: (1, "support", "FAS-R1 clause typing; no sensor accuracy."),
    },
    "Q27": {
        75: (0, "scope_difference", "FRIZZ-v04 states no GPU requirement; not Forge."),
        77: (1, "support", "Forge next research pass; no GPU model named."),
        78: (1, "support", "Forge candidate reporting includes GPU memory; no GPU model named."),
        79: (1, "support", "Forge incremental testing protocol; no GPU model named."),
        80: (1, "support", "Forge CPU/GPU scheduling gate; no GPU model named."),
        133: (1, "support", "Forge Gate 3 CUDA status; no GPU model named."),
        135: (1, "support", "Forge described as candidate backend; no hardware named."),
        136: (1, "support", "Forge runner responsibility table; no hardware named."),
        140: (0, "scope_difference", "FRIZZ-v07 states no GPU was used; not Forge."),
    },
    "Q28": {
        101: (3, "support", "Lists 12 fixtures classed as component-local defects out of 21."),
        102: (1, "support", "Same investigation scope and no-repair policy; no defect count."),
        103: (1, "support", "Same investigation native baseline heading; no count."),
        104: (1, "scope_difference", "Auxiliary probe classed as cross-component, not the 21-fixture count."),
        193: (1, "support", "Same investigation run instructions; no count."),
        194: (1, "support", "Same investigation native test command; no count."),
        195: (1, "support", "Same investigation harness description; no count."),
        196: (1, "support", "Same investigation modification policy; no count."),
    },
    "Q29": {
        65: (1, "support", "FAS-S09 v09 scaler and probe formula; no layer indices."),
        66: (1, "support", "FAS-S09 v09 analytical geometry note; no layer indices."),
        67: (1, "support", "FAS-S09 v08 preflight history; no layer indices."),
        68: (1, "support", "FAS-S09 v08 archive note; no layer indices."),
        141: (1, "support", "FAS-S09 readout pipeline description; no layer indices stated."),
        142: (1, "support", "FAS-S09 run status and authorization; no layer indices."),
        143: (3, "support", "Covers transformer block outputs at layer indices 1 through 16; embedding output (index 0) excluded."),
        144: (1, "support", "FAS-S09 split and label rules; no layer indices."),
        162: (0, "scope_difference", "FAS-S10 cross-depth transport protocol; not the FAS-S09 depthwise analysis."),
        163: (0, "scope_difference", "FAS-S10 principal-angle comparison; not FAS-S09 layer coverage."),
    },
    "Q30": {
        25: (3, "support", "Refusing every input cannot create semantic recovery or complete qualified cases."),
        26: (1, "support", "Describes unchanged baseline defaults; no direct credit statement."),
        27: (2, "support", "Missing propositions remain misses, so declining yields no recovered meanings."),
        28: (2, "support", "Every reference constituent must be recovered with exact interval; declining cannot meet this."),
    },
}


def build(qid):
    ov = OV[qid]
    recs = []
    for n in range(1, 201):
        doc_id = "G4V2-DOC-%03d" % n
        if n in ov:
            grade, tag, notes = ov[n]
        else:
            grade, tag, notes = 0, "unrelated", ""
        recs.append({"doc_id": doc_id, "grade": grade, "relation_tag": tag, "notes": notes})
    obj = {
        "query_id": qid,
        "annotator": "N1",
        "records": recs,
        "provenance": {
            "role": "annotator",
            "annotator_id": "N1",
            "session": "unknown",
            "model": "claude-haiku-5-5",
            "batch": "B3",
            "date_utc": DATE_UTC,
        },
    }
    return obj


def validate(obj):
    recs = obj["records"]
    assert len(recs) == 200, len(recs)
    ids = [r["doc_id"] for r in recs]
    assert len(set(ids)) == 200
    assert ids == ["G4V2-DOC-%03d" % i for i in range(1, 201)]
    for r in recs:
        g = r["grade"]
        assert g in (0, 1, 2, 3, "unresolved"), g
        if g == 0 and r["relation_tag"] == "unrelated":
            assert r["notes"] == ""
        else:
            assert r["notes"] and len(r["notes"].split()) <= 25, r


def main():
    qid = sys.argv[1]
    obj = build(qid)
    validate(obj)
    path = os.path.join(OUT_DIR, qid + ".json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(obj, f, indent=1, ensure_ascii=False)
    with open(path, encoding="utf-8") as f:
        back = json.load(f)
    validate(back)
    counts = {k: 0 for k in (0, 1, 2, 3, "unresolved")}
    for r in back["records"]:
        counts[r["grade"]] += 1
    print(qid, path, counts)


if __name__ == "__main__":
    main()
