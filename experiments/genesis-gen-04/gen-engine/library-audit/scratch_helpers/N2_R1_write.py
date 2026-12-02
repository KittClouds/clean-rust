import json, datetime, os
OUT=r"C:\code land\clean-rust\experiments\genesis-gen-04\gen-engine\gate4-v02\judgments_v02\N2"
os.makedirs(OUT, exist_ok=True)
S="support"; C="contradiction"; SD="scope_difference"; E="equivalence"
J={
"Q24":{177:(1,S,"Describes solve and bench CLI modes; bench checks zero allocations but reports no latency value."),
       75:(0,SD,"Latency figures belong to FRIZZ-v04, not the BANK-v4 engine.")},
"Q25":{157:(2,C,"Windows host unsupported; Bend execution cannot begin, so no measured Windows match-stream results exist."),
       158:(1,S,"Describes fixture pattern families and expected tuple format, not measured results."),
       159:(1,S,"Phase 1 seals the ordered match stream; no measured results reported."),
       160:(1,S,"Later phases planned; no measured results reported.")},
"Q26":{155:(2,C,"R1 stops at construction readiness, which explicitly does not mean sensor qualification occurred."),
       54:(1,S,"Mentions sensor qualification failure handling for R1 but gives no accuracy value."),
       56:(1,SD,"Sensor failure recorded for parent FAS-00, not an R1 qualification accuracy.")},
"Q27":{133:(1,S,"Forge-related gate mentions device placement and CUDA candidate but names no GPU model."),
       78:(1,S,"Forge pass asks to report GPU memory; no GPU model named."),
       80:(1,S,"Mentions CPU/GPU schedule qualification for Forge; no GPU model named."),
       140:(0,SD,"No-GPU statement is about FRIZZ-v07, not Forge.")},
"Q51":{9:(2,C,"States S12 does not measure native LFM generation, refuting a generated-text fluency outcome."),
       69:(1,C,"Says S12 does not establish necessity for native language-model output; no fluency measure."),
       11:(1,S,"Endpoint is fixed observer probe with probe-logit margins, not human fluency ratings."),
       13:(1,S,"Outcome is terminal observer decisions, not generated text fluency."),
       14:(1,S,"Records probe logits only; no generated text or human ratings."),
       16:(1,S,"Secondary outputs are probe metrics; no fluency measure."),
       70:(1,S,"Outcome list is probe margins and accuracy; no human-rated fluency.")},
"Q52":{75:(1,S,"FRIZZ-v04 compact throughput and RSS reported; no energy in joules.")},
"Q53":{176:(1,S,"Reader is scoped to approved records and is not a full-library explorer; no total count given.")},
"Q54":{160:(2,C,"Construction measurement is a later phase after phase 1; no throughput reported yet."),
       157:(2,C,"Bend execution cannot begin on the current host, so no construction throughput exists."),
       158:(1,S,"Small fixture families described; no large-corpus construction throughput."),
       159:(1,S,"Discusses Bend construction invariants without throughput figures."),
       85:(0,SD,"Build materialization speedup belongs to BONSAI-05 OSG-00, not BEND-AC-00.")},
"Q55":{37:(3,E,"Every descendant resolves to exactly one canonical root with declared transformation, preserved/changed semantics and verifier receipt."),
       38:(1,S,"Same freeze discusses label provenance honesty, related to lineage but not the rule."),
       40:(1,S,"Same freeze references source ledger provenance, not the derivation-tie rule.")},
"Q56":{199:(3,E,"Only the 1/12 joint count answers the rule; separate counts cannot combine since different seeds pass each."),
       200:(2,S,"Identifies the sole passing seed of the operating-point conjunction, supporting the count."),
       198:(1,S,"Joint operating-point criterion did not replicate across 12 trajectories; no count or reason."),
       197:(1,S,"Gives separate per-condition seed tallies, illustrating the tallies but not the joint count."),
       83:(1,S,"Requires reporting all 12 trajectories with descriptive n/12 recurrence."),
       81:(1,S,"Per-seed joint operating-point labels for three seeds only."),
       84:(1,S,"Design background: 12 seeds and trajectories, no outcome.")},
"Q57":{56:(3,E,"FAS-00 closure requires a new identity for subsequent sensor work and denies Phase 4/5 authorization."),
       142:(1,SD,"S09 does not authorize FAS-00 Phase 4 or later phases; S09 boundary, not the closure."),
       114:(1,SD,"S01 cannot repair FAS-00 or authorize its online mechanisms; related boundary."),
       113:(1,SD,"S01 forbids rescuing FAS-00; related boundary not the closure requirement."),
       155:(1,S,"R1 kept separate from FAS-00 under its own manifest, consistent with new-identity requirement.")},
"Q58":{80:(3,E,"Routing blocked until provider and F02 batch-shape outputs meet a correctness contract; qualify schedules before dispatcher."),
       133:(1,S,"Related gate on device placement and CUDA correctness, not the dispatcher ordering."),
       78:(1,S,"Related correctness rules for candidate filters, not the dispatcher gate.")},
"Q59":{29:(2,S,"layer_m4_final fails M1 narrowly; covers the surface half only."),
       48:(2,S,"Template version: layer_m4_final narrowly fails M1, values are placeholders; surface half only."),
       32:(2,S,"ASK rule omitted everywhere; truth-ASK rows mostly unresolved, some executed; ASK half only."),
       31:(1,S,"Defines the M1 transfer criterion without naming the failing surface."),
       45:(1,S,"Describes fitting abstain/ask/act thresholds; background for the ASK rule."),
       47:(1,S,"Cap transfer on primary surface; related M1 context without naming the narrow miss.")},
"Q60":{106:(2,S,"Tasks run only after the signed-in user logs on; no pre-login service installed."),
       107:(2,S,"Earlier gateway task's nonzero exit cause is still unresolved.")},
}
now=datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
for q,m in J.items():
    recs=[]
    for i in range(1,201):
        g,t,n=m.get(i,(0,"unrelated",""))
        recs.append({"doc_id":"G4V2-DOC-%03d"%i,"grade":g,"relation_tag":t,"notes":n})
        assert len(n.split())<=25,(q,i)
    o={"query_id":q,"annotator":"N2","records":recs,"provenance":{"role":"annotator","annotator_id":"N2","session":"unknown","model":"claude-opus-5-5","batch":"R1","date_utc":now}}
    p=os.path.join(OUT,q+".json")
    with open(p,"w",encoding="utf-8") as f: json.dump(o,f,ensure_ascii=False,indent=1)
    d=json.load(open(p,encoding="utf-8"))
    ids=[r["doc_id"] for r in d["records"]]; assert len(set(ids))==200
    c={k:sum(1 for r in d["records"] if r["grade"]==k) for k in (3,2,1,0)}
    print(q,c)
