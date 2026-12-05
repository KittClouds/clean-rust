import json, os, datetime, re

OUT = r"C:\code land\clean-rust\experiments\genesis-gen-04\gen-engine\gate4-v02\judgments_v02\N2"
os.makedirs(OUT, exist_ok=True)

# Non-default records only. Every doc not listed is grade 0 / unrelated / empty notes.
Q = {}

Q["Q51"] = [
    ("G4V2-DOC-009", 3, "support", "States S12 does not measure native LFM generation, directly answering the absence check."),
    ("G4V2-DOC-069", 2, "support", "Says the causal test does not establish necessity for native LFM output, scoping out generation effects."),
    ("G4V2-DOC-010", 1, "support", "Describes the observer-plane edit protocol; reports no generated-text fluency measurement."),
    ("G4V2-DOC-011", 1, "support", "Describes observer-plane intervention checks; no generated-text fluency measurement."),
    ("G4V2-DOC-012", 1, "support", "Fixed intervention strengths of the observer-plane test; no generated-text fluency measurement."),
    ("G4V2-DOC-013", 1, "support", "Observer-plane causal question on classifier decisions; not generated-text fluency."),
    ("G4V2-DOC-014", 1, "support", "Run order for observer-plane interventions with probe logits; no generated-text fluency."),
    ("G4V2-DOC-015", 1, "support", "Norm-matching checks for the observer-plane intervention; no generated-text fluency."),
    ("G4V2-DOC-016", 1, "support", "Secondary observer-plane outputs listed; no human-rated fluency measure."),
    ("G4V2-DOC-070", 1, "support", "Probe-based outcome metrics for the proposal; no generated-text fluency."),
    ("G4V2-DOC-072", 1, "support", "Perturbation norm recording for the proposal; no generated-text fluency."),
]

Q["Q52"] = [
    ("G4V2-DOC-010", 0, "scope_difference", "Lexical trap: tensor energy is a norm in the S12 edit, not measured joules."),
    ("G4V2-DOC-073", 1, "support", "FRIZZ-v04 release population table; no energy measurement reported."),
    ("G4V2-DOC-074", 1, "support", "FRIZZ-v04 authored case counts from the same release; no energy reported."),
    ("G4V2-DOC-075", 1, "support", "Measures v04 compact batch throughput and RSS but reports no energy in joules."),
    ("G4V2-DOC-076", 1, "support", "FRIZZ-v04 incorrect-outcome analysis from the same release; no energy reported."),
    ("G4V2-DOC-140", 0, "scope_difference", "FRIZZ-v07 timing and RSS from a different release; no energy reported."),
]

Q["Q53"] = [
    ("G4V2-DOC-093", 1, "support", "Describes Library read-only tools and identity checks; gives no record count."),
    ("G4V2-DOC-105", 1, "support", "Kammi Live Library gateway reconciliation; no total record count."),
    ("G4V2-DOC-106", 1, "support", "Live Library gateway supervision; no total record count."),
    ("G4V2-DOC-107", 1, "support", "Gateway task exit record; no Library record count."),
    ("G4V2-DOC-108", 1, "support", "Library graph traversal API behaviour; no total record count."),
    ("G4V2-DOC-135", 1, "support", "Describes the Library as a reference source; no record count."),
    ("G4V2-DOC-136", 1, "support", "Library MCP is read-only retrieval of approved V3 records; no total count."),
    ("G4V2-DOC-173", 1, "support", "LAMPlight Library query pilot; no total record count."),
    ("G4V2-DOC-174", 1, "support", "Lists Library tools exposed to the Reader; no total record count."),
    ("G4V2-DOC-175", 1, "support", "Reader scope limit for approved QPS records; no total count."),
    ("G4V2-DOC-176", 2, "support", "States the scoped Reader cannot show the full Library, so no total count is established."),
]

Q["Q54"] = [
    ("G4V2-DOC-157", 2, "support", "Bend cannot run on this Windows host and execution cannot begin, so no build throughput exists."),
    ("G4V2-DOC-158", 1, "support", "Fixture families for the BEND-AC-00 protocol; no construction throughput."),
    ("G4V2-DOC-159", 1, "support", "Explains Alex opaque build and sealed match stream; no construction throughput."),
    ("G4V2-DOC-160", 2, "support", "Construction measurement and larger corpora are planned phases, not reported results."),
]

Q["Q55"] = [
    ("G4V2-DOC-037", 3, "support", "Each descendant resolves to exactly one canonical root with the four documented transformation and receipt items."),
    ("G4V2-DOC-038", 1, "support", "BANK-v3 label provenance caveat; does not state the lineage tie rules."),
    ("G4V2-DOC-039", 1, "support", "BANK-v3 freeze disagreement recording; not a lineage tie rule."),
    ("G4V2-DOC-040", 1, "support", "BANK-v3 source ledger default flags; not a lineage tie rule."),
]

Q["Q56"] = [
    ("G4V2-DOC-081", 2, "support", "Partial seed table (3 of 12 trajectories) with joint Pass/Fail labels; full count not given."),
    ("G4V2-DOC-082", 1, "support", "SHAM-LOW arm definition in the fixed-dose replication; no pass count."),
    ("G4V2-DOC-083", 1, "support", "Reporting rule: all 12 trajectories, seed recurrence as descriptive n/12."),
    ("G4V2-DOC-084", 1, "support", "Replication scale (48 runs, 12 seeds); no joint pass count."),
    ("G4V2-DOC-185", 1, "support", "JEV Q-X1 boundary diagnostic on the same seeds; not the joint pass count."),
    ("G4V2-DOC-186", 1, "support", "JEV Q-X1 descriptive comparison method; not the joint pass count."),
    ("G4V2-DOC-187", 1, "support", "Seed 2540205348 boundary movement; not the joint pass count."),
    ("G4V2-DOC-188", 1, "support", "Q-X1 per-seed L1 and fact-margin table; not the joint pass count."),
    ("G4V2-DOC-197", 2, "support", "Gives per-condition seed tallies (7/5, 5/3/4, 8/4) that cannot be read as joint passes."),
    ("G4V2-DOC-198", 2, "support", "Says the joint operating-point criterion did not replicate on these 12 trajectories; no count given."),
    ("G4V2-DOC-199", 3, "support", "Gives the 1/12 joint count and states separate condition counts cannot be combined across seeds."),
    ("G4V2-DOC-200", 2, "support", "Identifies the sole passing seed for the joint conjunction; does not give the pooling reason."),
]

Q["Q57"] = [
    ("G4V2-DOC-056", 3, "support", "Closure records SENSOR_FAIL_NO_SIGNAL, denies FAS Phase 4/5, and requires a new identity for later sensor work."),
    ("G4V2-DOC-113", 1, "support", "FAS-S01 is reserved and unauthorized; no representation may rescue FAS-00."),
    ("G4V2-DOC-114", 2, "support", "States S01 measurements cannot repair FAS-00 or authorize its online mechanisms."),
    ("G4V2-DOC-116", 1, "support", "FAS-S01 read-only contract on FAS-00 vectors; not the closure requirement."),
    ("G4V2-DOC-142", 2, "support", "States S09 does not authorize FAS-00 Phase 4, online adaptation, or any later FAS phase."),
    ("G4V2-DOC-155", 1, "support", "FAS-R1 kept separate from FAS-00 sources; no sensor qualification implied."),
    ("G4V2-DOC-164", 1, "support", "FAS-S10 forbids FAS-00 access; no closure requirement stated."),
]

Q["Q58"] = [
    ("G4V2-DOC-080", 3, "support", "Routing blocked until provider and batch-shape outputs meet a correctness contract; qualify schedules before dispatcher test."),
    ("G4V2-DOC-077", 1, "support", "Forge next-pass incremental invalidation scope; no routing or dispatcher gating."),
    ("G4V2-DOC-078", 1, "support", "Forge candidate reporting contract touching provider filtering; not dispatcher gating."),
    ("G4V2-DOC-079", 1, "support", "Forge incremental rebuild checks; no dispatcher gating."),
    ("G4V2-DOC-133", 1, "support", "Gate 3 CPU reference and unqualified CUDA candidate; partial CPU/GPU qualification context."),
    ("G4V2-DOC-136", 1, "support", "Forge candidate backend boundary; no gating order given."),
]

Q["Q59"] = [
    ("G4V2-DOC-029", 2, "support", "Names layer_m4_final as failing M1 narrowly; says nothing on ASK handling."),
    ("G4V2-DOC-030", 1, "support", "C1 report provenance; no surface or ASK result."),
    ("G4V2-DOC-031", 1, "support", "Defines the M1 transfer criterion; no ASK result."),
    ("G4V2-DOC-032", 2, "support", "ASK omitted at every alpha and surface: 555 unresolved, 6 executed harmful; no surface named."),
    ("G4V2-DOC-033", 1, "support", "C3a census table of C1 surfaces; not the M1 or ASK answer."),
    ("G4V2-DOC-034", 1, "support", "C3a text on C1 risk scores; not the M1 or ASK answer."),
    ("G4V2-DOC-035", 1, "support", "C3a outcome for C1 scores; not the M1 or ASK answer."),
    ("G4V2-DOC-036", 1, "support", "C3a interpretation of C1 loose-end scores; not the M1 or ASK answer."),
    ("G4V2-DOC-045", 1, "support", "C1 rule fitting with unfilled placeholders; no M1 or ASK result."),
    ("G4V2-DOC-046", 1, "support", "Family-level harm cap for C1 with unfilled placeholders; no M1 or ASK result."),
    ("G4V2-DOC-047", 1, "support", "C1 harm and confidence result with unfilled placeholders; no surface named."),
    ("G4V2-DOC-048", 2, "support", "Repeats that layer_m4_final fails M1 narrowly; numbers are unfilled placeholders, ASK not covered."),
]

Q["Q60"] = [
    ("G4V2-DOC-105", 1, "support", "Gateway reconciliation record; does not answer the restart or exit-cause parts."),
    ("G4V2-DOC-106", 2, "support", "Tasks run only after sign-in and no pre-login service was installed; answers the restart part."),
    ("G4V2-DOC-107", 2, "support", "Earlier task exit 0xFFFFFFFF with cause unresolved; answers the exit-cause part."),
    ("G4V2-DOC-108", 1, "support", "Library graph API behaviour in the same reconciliation; answers neither part."),
]


def build(qid, overrides):
    by = {}
    for did, g, t, n in overrides:
        assert did not in by, (qid, did)
        by[did] = (g, t, n)
    recs = []
    for i in range(1, 201):
        did = f"G4V2-DOC-{i:03d}"
        if did in by:
            g, t, n = by[did]
        else:
            g, t, n = 0, "unrelated", ""
        recs.append({"doc_id": did, "grade": g, "relation_tag": t, "notes": n})
    for did in by:
        assert did in {r["doc_id"] for r in recs}, did
    return recs


def validate(qid, recs):
    assert len(recs) == 200
    ids = [r["doc_id"] for r in recs]
    assert len(set(ids)) == 200
    for r in recs:
        g = r["grade"]
        assert g in (0, 1, 2, 3, "unresolved"), r
        n = r["notes"]
        if g == 0 and r["relation_tag"] == "unrelated":
            assert n == "", r
        else:
            assert n.strip() != "", r
            assert len(n.split()) <= 25, (r["doc_id"], len(n.split()))


ts = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
summary = {}
for qid in ["Q51", "Q52", "Q53", "Q54", "Q55", "Q56", "Q57", "Q58", "Q59", "Q60"]:
    recs = build(qid, Q[qid])
    validate(qid, recs)
    obj = {
        "query_id": qid,
        "annotator": "N2",
        "records": recs,
        "provenance": {
            "role": "annotator",
            "annotator_id": "N2",
            "session": "unknown",
            "model": "claude-haiku-5-5",
            "batch": "B6",
            "date_utc": ts,
        },
    }
    path = os.path.join(OUT, qid + ".json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(obj, f, indent=2, ensure_ascii=False)
    # re-parse to confirm
    with open(path, "r", encoding="utf-8") as f:
        back = json.load(f)
    assert len({r["doc_id"] for r in back["records"]}) == 200
    counts = {k: 0 for k in [3, 2, 1, 0, "unresolved"]}
    for r in back["records"]:
        counts[r["grade"]] += 1
    summary[qid] = counts
    print(qid, "3=%d 2=%d 1=%d 0=%d unresolved=%d" % (counts[3], counts[2], counts[1], counts[0], counts["unresolved"]), path)
