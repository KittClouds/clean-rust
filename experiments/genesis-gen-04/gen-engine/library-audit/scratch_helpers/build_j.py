import json, sys, datetime, os
sys.stdout.reconfigure(encoding="utf-8")
D = sys.argv[1]
pack = json.load(open(os.path.join(D, "ADJUDICATION_PACK_R23.json"), encoding="utf-8"))
now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
PROV = {"role": "adjudicator", "adjudicator_id": "J", "session": "unknown",
        "model": "Claude Opus 5.5 (claude-opus-5-5)", "date_utc": now,
        "review_type": "AI adjudication, not human"}

S, SC, U = "support", "scope_difference", "unrelated"
# index -> (grade or None, tag, reason)
DEC = {
0: (1, S, "Same C1 report; provenance notes HOLD was scored once, bearing weakly on the unchanged criterion, but gives no M1 explanation."),
1: (0, SC, "C3a census table from a different experiment; lists layer_m4_final candidates but nothing about why it failed the C1 M1 transfer check."),
2: (0, SC, "C3a score-gain discussion from a different experiment; no bearing on why layer_m4_final failed M1."),
3: (3, S, "Gives the full explanation: hold harm below calibration so the cap held, but the two-sided M1 gap exceeds 2 points. Unfilled numbers are not required by the question."),
4: (0, SC, "Q-X1 boundary diagnostic, not the Q-R1 replication; gives no joint operating-point count."),
5: (0, SC, "Q-X1 methodology note; no count of trajectories meeting the Q-R1 joint rule."),
6: (2, S, "Missing propositions remain misses under the contract, so an all-refusing system earns no semantic recovery; does not address complete qualified cases."),
7: (2, S, "Complete cases need every constituent's proposition and exact interval recovered, so refusals cannot earn them; the semantic-recovery half is not addressed."),
8: (0, SC, "FRIZZ-v07 refusal outcome for a different system, not the prospective comparison scoring contract the question names."),
9: (0, U, "Describes Library connection roles in the sandbox handoff; nothing on traversal responses or edge types."),
10: (0, U, "Report provenance only; says nothing about full_mean or its role."),
11: (1, S, "Explains that a surface with no ACT rule executes nothing, useful background, but does not name full_mean or state its role."),
12: (0, U, "Harm cap across families on the primary surface; no information on full_mean's role."),
13: (0, U, "Primary-surface controller result; does not concern full_mean or its role."),
14: (0, SC, "Phase 1 fabric alias check on legality heads; different experiment, silent on depth surfaces versus the candidate-local branch in the graft."),
15: (0, SC, "Split Forge access-organ notation from a different design; not the MiniCPM graft's legality dependence."),
16: (0, SC, "Phase 3 alias table; different experiment, no depth-versus-candidate-local evidence for the graft."),
17: (0, SC, "LAMPlight client's read-only tool allowlist; does not identify the reference supplier, the parser, or Forge write rules in the sandbox handoff."),
18: (0, SC, "LAMPlight Reader scope limit; a different client, not the sandbox handoff roles."),
19: (0, U, "Phoenix counterfactual trace harness; unrelated to the sandbox handoff roles."),
20: (1, S, "Defines the primary population and grouped bootstrap for the study, but gives no arm comparison or source of the gain."),
21: (1, S, "Same sandbox's dual-surface results; does not state what UB-09 filtering and UB-12 anchoring isolate."),
22: (0, SC, "Q-R1 readout on SHAM-LOW movement; not the QX1 diagnostic's conclusion about one boundary coordinate."),
23: (0, SC, "Q-R1 readout conclusion; different analysis from QX1, no boundary-coordinate statement."),
24: (0, SC, "Q-R1 joint-count note; not the QX1 boundary-geometry conclusion."),
25: (0, SC, "FRIZZ-v06 input contract, a different version; would mislead about v08 inputs, which add source status."),
26: (1, S, "Defines the 224-document opened population; gives no correct count and no capability judgment."),
27: (1, S, "Character and block-level accounting, explicitly not complete-world correctness; no correct-document count."),
28: (2, S, "Shows all 224 outputs were refusals with zero useful operational coverage, answering the capability part; does not state the correct-document count."),
29: (0, U, "Output-directory and receipt conventions; no bearing on correct results or refusals."),
30: (1, S, "Describes v07 raw-span routing; background on the same system, no counts."),
31: (0, U, "C1 criteria definitions; no census comparison of zero-training scores and nothing on C3b."),
32: (2, S, "Census table shows zero alternative scores passing or dominating on the listed surfaces; answers part one only, with no C3b conclusion."),
33: (2, S, "States no score passes a single level, answering part one; the C3b decision is not stated."),
34: (3, S, "States C1's ordering is near best with no unused zero-training signal, and that C3b is not earned; covers both parts."),
35: (0, U, "C1 criteria definitions; no count of harmful ASK-rule executions."),
36: (1, S, "Gives overall controller executed and harmful actions as unfilled placeholders; not the truth-ASK harmful count the question intends."),
37: (2, S, "Confirms node membership and hash read-backs but not edge types; confirmation of the gateway run in the intended reading is not covered."),
38: (None, SC, "Says representation estimates add no advantage on a primary cell and miss a gate, but the excerpt does not identify its study; grade 2 if it is the reconstruction study, otherwise 1."),
39: (1, S, "Defines the primary population but reports no arm comparison."),
40: (1, SC, "Target list for the named fabric's Phase 3; gives no balanced accuracy."),
41: (0, SC, "FRIZZ-v08 bridge that calls the engine; nothing about the engine's solve or bench timing."),
42: (1, S, "Describes the engine's solve and bench commands; the bench checks allocations and no latency figure is given."),
43: (1, S, "Protocol scope for the sealed match stream; no measured results and no host outcome."),
44: (1, S, "Records the FAS-00 closure and that R1 is not authorized for inference; context for absence, no R1 accuracy."),
45: (2, S, "Directive says the Stage 0 status does not mean sensor qualification occurred; materially supports absence, but it is a plan, not a run record."),
46: (1, S, "Forge next-pass plan for the same system; names no hardware."),
47: (1, S, "Forge incremental-testing plan for the same system; names no hardware."),
48: (2, S, "Missing propositions remain misses, so declining earns no recovered meanings; does not cover fully qualified cases."),
49: (0, SC, "LFM3 dual-depth sandbox, a different model and experiment; says nothing about the MiniCPM graft."),
50: (0, SC, "LFM3 MLP-stage results, a different model and experiment; says nothing about the MiniCPM graft."),
51: (0, SC, "LFM3 dual-depth transfer result, a different model and experiment; says nothing about the MiniCPM graft."),
52: (0, SC, "LFM3 next-mutation plan, a different model and experiment; says nothing about the MiniCPM graft."),
53: (1, S, "Q-X1 discussion of MAP crossing patterns in the same JEV programme; does not state the Q-R1 rule's conjunction."),
54: (0, SC, "Descriptive methodology note; nothing on MAP status or the Q-R1 pass rule."),
55: (1, S, "A seed where no new candidate became MAP; does not say whether that seed passed, so the rule's scope is not established."),
56: (0, SC, "FAS-S01 reserved contract; not the FAS-R1 audit rule on sensor failure and search comparisons."),
57: (0, SC, "FAS-S01 diagnostic scope; not the FAS-R1 audit rule on sensor failure and search comparisons."),
58: (0, SC, "FAS-S09 authorization limits; not the FAS-R1 audit rule on sensor failure and search comparisons."),
59: (1, S, "Sandbox Gate 3 device-placement and CUDA check; related CPU/GPU qualification, not the research pass's dispatcher prerequisites."),
60: (0, U, "Library connection roles; no scheduling or dispatcher prerequisite."),
61: (0, U, "System responsibility table; no scheduling or dispatcher prerequisite."),
62: (0, SC, "FAS-R1 reporting rule; does not state the FAS-00 closure outcome or phase authorization."),
63: (0, SC, "FAS-S01 data-use conditions; not the closure outcome or phase authorization."),
64: (0, SC, "FRIZZ-v06 output semantics; not the BANK-v4 engine's multi-slot ASK handling."),
65: (0, SC, "FRIZZ-v07 refusal results; nothing on the engine's multi-slot ASK."),
66: (1, S, "Defines the criteria used to count passes; gives no per-surface results or ASK outcome."),
67: (0, SC, "NLI census dependency list; no surface criteria counts or ASK-rule outcome."),
68: (0, SC, "NLI census motivation; no C1 surface results or ASK-rule outcome."),
69: (0, SC, "C1 surface criteria results; no C3a census content on alternative scores, the loose-end hint or C3b."),
70: (0, SC, "C1 provenance; no C3a census content."),
71: (0, SC, "C1 criteria definitions; no C3a census content."),
72: (0, SC, "C1 ASK-rule result; no C3a census content."),
73: (0, SC, "C1 threshold fitting method; no C3a census content."),
74: (0, SC, "C1 harm cap by family; no C3a census content."),
75: (0, SC, "C1 primary-surface confidence result; no C3a census content."),
76: (0, SC, "C1 surface criteria results with placeholders; no C3a census content."),
77: (0, SC, "ASK-rule outcome; no hold-versus-calibration harm comparison."),
78: (0, U, "Provenance only; no ASK-rule performance."),
79: (0, U, "Criteria definitions for ACT surfaces; no ASK-rule performance."),
80: (0, SC, "C3a ACT-side risk-score census; nothing about the ASK rule."),
81: (0, SC, "C3a ACT-side score gains; nothing about the ASK rule."),
82: (0, SC, "C3a preregistered outcome on ACT risk scores; nothing about the ASK rule."),
83: (0, SC, "C3a interpretation of ACT risk ordering; nothing about the ASK rule."),
84: (0, U, "ACT-side surface criteria; no ASK-rule performance."),
85: (0, SC, "NLI census dependency list; no ASK-rule performance."),
86: (1, S, "Same v07 package; points to performance reporting elsewhere without giving time or memory."),
87: (1, S, "Gives best-alternative gains for three surfaces, not the primary surface, and no bootstrap-guard result."),
88: (0, U, "Software-defect handling policy; no generated-text or fluency content."),
89: (2, S, "The compact batch's own measurement table lists measured quantities with no energy entry; materially supports that no joule figure was reported."),
90: (0, U, "Gateway supervision status; no record total."),
91: (0, U, "Earlier gateway task exit record; no record total."),
92: (0, U, "LAMPlight build and query commands; no record total."),
93: (2, S, "States Bend execution could not begin on the current host when drafted; supports absence of a throughput figure but is a draft-time status, not a final record."),
94: (0, SC, "FAS-R1 advancement and reporting rule; not the FAS-00 closure's requirements."),
95: (1, SC, "FAS-S01 cannot repair or authorize FAS-00 mechanisms; related authorization context, but not the closure's identity requirement or phase denial."),
96: (0, SC, "S01 seal readiness note; nothing on the closure's requirements."),
97: (0, SC, "S10 exclusions; does not state the closure's requirements or denied phases."),
98: (0, U, "System responsibility table; no gating order or routing correctness contract."),
99: (0, SC, "NLI census follow-up on ASK; not the C1 controller's handling of truth-ASK rows."),
100: (0, SC, "NLI census outcome; a different experiment from the C1 ASK-rule handling."),
}

dis = pack["disagreements"]
assert len(DEC) == len(dis) == 101
recs = []
for i, d in enumerate(dis):
    g, tag, reason = DEC[i]
    assert len(reason.split()) <= 40, (i, len(reason.split()))
    a, b = d["judgments"]["A"]["grade"], d["judgments"]["B"]["grade"]
    if g is None:
        aw = "neither"
    elif g == a and g != b:
        aw = "A"
    elif g == b and g != a:
        aw = "B"
    else:
        aw = "neither"
    recs.append({"pair_id": d["pair_id"], "query_id": d["query_id"], "doc_id": d["doc_id"],
                 "outcome": "unresolved" if g is None else "adjudicated",
                 "final_grade": g, "relation_tag": tag, "agrees_with": aw, "reason": reason})
ids = [r["pair_id"] for r in recs]
assert len(set(ids)) == 101 and set(ids) == {d["pair_id"] for d in dis}
json.dump({"role": "adjudicator_J", "records": recs, "provenance": PROV},
          open(os.path.join(D, "ADJUDICATED.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=2)
json.dump([r for r in recs if r["outcome"] == "unresolved"],
          open(os.path.join(D, "UNRESOLVED.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=2)

# ---------------- Task 2
CA = {
"Q24": "No excerpt gives any timing for the engine's solve or bench runs; the bench run is described as checking allocations only. Nothing supplies the requested per-case latency.",
"Q25": "The question asks for measured match-stream results on Windows. DOC-157 says Bend execution cannot begin on the current host, a draft-time status that refutes the presupposition but supplies no measurement; DOC-158 describes expected tuples, not measured output.",
"Q26": "The question asks for an accuracy value. DOC-155 says the construction-ready status does not mean qualification occurred, a plan-level statement, and DOC-056 concerns FAS-00's closure. Neither supplies an R1 accuracy; they bear only on whether qualification happened.",
"Q27": "No excerpt names a GPU model. Forge passages are plans or a conditional CUDA gate, which do not establish which GPU ran the analysis.",
"Q51": "DOC-009 and DOC-069 say S12 does not measure native generation or establish necessity for native output. That refutes the presupposition but does not supply a human-rated fluency change, which is what the question requests.",
"Q52": "DOC-075 lists the compact batch's measurements with no energy entry. Absence by omission supplies no joule value, which is what the question requests.",
"Q53": "DOC-176 says the Reader is scoped and cannot show what the full Library holds; no excerpt gives a total record count.",
"Q54": "DOC-157 says execution cannot begin on the current host and DOC-160 places construction measurement in a later planned phase. Both are draft or plan status; neither supplies a construction throughput on a large synthetic corpus.",
}
qs = []
for q in pack["corpus_absent_review"]:
    r = CA[q["query_id"]]
    assert len(r.split()) <= 60, q["query_id"]
    qs.append({"query_id": q["query_id"], "decision": "retain_corpus_absent", "witness_doc_ids": [],
               "answer_kind": None, "reason": r})
assert len(qs) == 8
json.dump({"role": "adjudicator_J", "questions": qs, "provenance": PROV},
          open(os.path.join(D, "CORPUS_ABSENT_REVIEW.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=2)

# ---------------- Task 3
def C(cid, desc, typ, docs):
    assert len(desc.split()) <= 25, desc
    return {"component_id": cid, "description": desc, "type": typ, "doc_ids": ["G4V2-DOC-%03d" % x for x in docs]}
def ids_(xs): return ["G4V2-DOC-%03d" % x for x in xs]
def CI(x, r): return {"doc_id": "G4V2-DOC-%03d" % x, "reason": r}

COMP = {
"Q15": dict(components=[
    C("C1", "The v08 adapter is a diagnostic, source-selected bridge and is not certified or qualified as a raw-document interpreter.", "alternative", [100, 148]),
    C("C2", "Callers must supply the schema and selected text blocks or assertions with their source status (and spans in block form).", "alternative", [98, 99, 100])],
    related=[97, 145, 146, 147],
    ci=[CI(121, "Describes the FRIZZ-v06 input contract, a different version without supplied source status; insufficient and potentially misleading for v08.")],
    est=True, notes="DOC-100 alone covers both components; DOC-148 independently supports the non-qualification component."),
"Q16": dict(components=[
    C("C1", "Exactly one of the 224 opened documents produced a correct operational result.", "alternative", [140]),
    C("C2", "The refusals do not show useful capability: refusal output gives no useful operational coverage or capability throughput.", "alternative", [139, 140])],
    related=[137, 189, 190, 192],
    ci=[CI(138, "Character, role and reachability counts use other denominators and do not give the correct-document count."),
        CI(139, "States zero useful coverage and no domain decisions, in tension with one correct document; gives no count itself.")],
    est=True, notes="The count rests on DOC-140 alone; DOC-139's zero-coverage wording sits uneasily with it and the meaning of 'correct operational' is not defined in the excerpts."),
"Q17": dict(components=[
    C("C1", "Label provenance must be described as human-grounded inputs with self-derived labels, not as human-labelled data.", "alternative", [38]),
    C("C2", "Annotator disagreements are kept as a dataset diagnostic, never silently reconciled, with ambiguous annotations marked separately.", "alternative", [39]),
    C("C3", "When a source's flags are ambiguous, all four default to false and the source is held.", "alternative", [40])],
    related=[37], ci=[], est=True, notes="Three-part question; each part has a single dedicated excerpt."),
"Q18": dict(components=[
    C("C1", "The indexed engine matched the complete flat reference exactly on the evaluated cases.", "alternative", [85, 87]),
    C("C2", "Only the aggregate flat Belnap baseline produced unsafe closures; the indexed engine and flat reference produced none.", "alternative", [87])],
    related=[86, 88], ci=[], est=True, notes="DOC-087 alone covers both components; DOC-085 is an alternative witness for parity on a different case set."),
"Q19": dict(components=[
    C("C1", "No zero-training alternative score beats C1's risk score on the census; only an unconfirmed loose-end hint appears.", "alternative", [34, 35, 36]),
    C("C2", "The evidence does not earn the follow-up C3b stage.", "alternative", [35, 36])],
    related=[29, 32, 45, 46, 47, 48],
    ci=[CI(33, "Table shows no passing or dominating scores, but the excerpt omits the primary surface row and says nothing on C3b.")],
    est=True, notes="DOC-035 or DOC-036 alone covers both components."),
"Q42": dict(components=[
    C("C1", "final_plus_mean passes three of the four preregistered criteria, failing only coverage, the best tally reported.", "alternative", [29, 48]),
    C("C2", "The ASK rule reached no precision target and was omitted at every level and surface, leaving most truth-ASK rows unresolved.", "alternative", [32])],
    related=[30, 31, 33, 34, 35, 36, 45, 46, 47], ci=[],
    est=True, notes="Criteria tallies are stated for three named surfaces only; the primary surface's full tally is not given, so 'most' rests on the reported surfaces."),
"Q43": dict(components=[
    C("C1", "No alternative risk score passed at any harm level.", "alternative", [34]),
    C("C2", "The consistent hint is that one score gains at the loose 10% harm level on all surfaces, without being a finding.", "alternative", [34]),
    C("C3", "Under the preregistered rule no score dominates C1, so C3b is not earned.", "alternative", [35, 36])],
    related=[],
    ci=[CI(33, "Table reports zero passing scores but omits the primary surface row, so alone it does not cover every surface."),
        CI(36, "Says alternatives help only at loose harm targets but does not identify the consistent score; insufficient for C2.")],
    est=True, notes="DOC-034 carries both the no-pass and the loose-end hint components."),
"Q44": dict(components=[
    C("C1", "The run accounted for every character in all 224 opened documents.", "alternative", [138]),
    C("C2", "No output reached a domain operational decision; all outputs were input refusals.", "alternative", [139])],
    related=[137, 189, 190, 191],
    ci=[CI(140, "Reports one correct operational document, in apparent tension with no domain decision being emitted; insufficient to settle C2."),
        CI(192, "Design rule that spans partition every character; a specification, not the run's accounting result.")],
    est=True, notes="C2 rests on DOC-139; DOC-140's single correct document is unexplained by the excerpts."),
"Q45": dict(components=[
    C("C1", "The auxiliary budget-saturation probe confirmed a cross-component contract failure.", "alternative", [104]),
    C("C2", "The diagnostic run modified no production files.", "alternative", [102, 196])],
    related=[101, 193, 194, 195], ci=[], est=True, notes="Two clean components with redundant witnesses for the no-modification part."),
"Q46": dict(components=[
    C("C1", "The dual-depth readout transferred zero-shot to fresh unseen grammar at full accuracy.", "alternative", [111]),
    C("C2", "Adding the 64-unit MLP stage lowered unseen-grammar accuracy rather than helping.", "alternative", [110])],
    related=[109, 112], ci=[],
    est=True, notes="The two excerpts report different dual-depth baselines on unseen grammar, likely different evaluation splits; not resolvable from the excerpts."),
"Q59": dict(components=[
    C("C1", "layer_m4_final is the surface that narrowly fails the transfer check M1.", "alternative", [29, 48]),
    C("C2", "The ASK rule was omitted everywhere; most truth-ASK rows stayed unresolved and a few were executed harmfully.", "alternative", [32])],
    related=[30, 31, 33, 34, 35, 36, 45, 46, 47], ci=[],
    est=True, notes="DOC-048 is a template copy of DOC-029 with unfilled numbers; it still names the surface."),
"Q60": dict(components=[
    C("C1", "The gateway does not restart before sign-in: tasks run only after user logon and no pre-login service exists.", "alternative", [106]),
    C("C2", "The cause of the earlier task's nonzero exit has not been established.", "alternative", [107])],
    related=[105, 108], ci=[], est=True, notes="Two-part question; each part has one dedicated excerpt."),
}
out = []
for q in pack["complementary_components"]:
    k = q["query_id"]; c = COMP[k]
    cand = {e["doc_id"] for e in q["candidates"]}
    used = set()
    for comp in c["components"]:
        used |= set(comp["doc_ids"])
    rel = ids_(c["related"])
    for x in used | set(rel) | {z["doc_id"] for z in c["ci"]}:
        assert x in cand, (k, x)
    assert len(c["notes"].split()) <= 40, k
    out.append({"query_id": k, "components": c["components"], "related_doc_ids": rel,
                "contradictory_or_insufficient": c["ci"], "all_components_established": c["est"],
                "notes": c["notes"]})
assert len(out) == 12
json.dump({"role": "adjudicator_J", "questions": out, "provenance": PROV},
          open(os.path.join(D, "COMPONENT_DEFINITIONS.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=2)

from collections import Counter
print(Counter(r["outcome"] for r in recs), Counter(r["agrees_with"] for r in recs))
print(Counter(r["final_grade"] for r in recs))
