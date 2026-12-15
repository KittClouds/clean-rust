import json, os, datetime
OUT = r"C:\code land\clean-rust\experiments\genesis-gen-04\gen-engine\gate4-v02\judgments_v02\N1"
os.makedirs(OUT, exist_ok=True)
NOW = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
S = "scope_difference"
G = {
 "Q24": {
  177: (1, "support", "Describes BANK-v4 solve and bench CLI modes; bench checks zero allocations but reports no per-case latency."),
  75: (0, S, "Latency figures belong to FRIZZ-v04 release, not the BANK-v4 engine solve/bench runs."),
  140: (0, S, "Timing figures belong to FRIZZ-v07 inference, not BANK-v4 engine."),
 },
 "Q25": {
  157: (2, "contradiction", "States Bend execution cannot begin on the Windows host; only the oracle fixture can be generated, so no measured results."),
  158: (1, "support", "Describes fixture pattern families and expected match tuple format, not measured results."),
  159: (1, "support", "Phase 1 seals the ordered match stream and fixture; no measured Windows outcome given."),
  160: (1, "support", "Phase plan for later measurement; background only."),
 },
 "Q26": {
  155: (2, "contradiction", "R1 stops at construction-ready; status explicitly does not mean sensor qualification occurred, so no accuracy exists."),
  54: (1, "support", "Mentions FAS-R1 sensor qualification possibly failing; gives no accuracy value."),
  56: (1, S, "Reports FAS-00 sensor failure, not an FAS-R1 sensor accuracy."),
 },
 "Q27": {
  78: (1, "support", "Forge pass asks to report GPU memory; names no GPU model."),
  80: (1, "support", "Mentions CPU/GPU schedule qualification for Forge routing; no GPU model named."),
  133: (1, "support", "Gate 3 covers device placement and CUDA candidacy; no GPU model named."),
  140: (0, S, "No-GPU statement concerns FRIZZ-v07, not Forge analysis."),
  75: (0, S, "GPU requirement row concerns FRIZZ-v04, not Forge."),
 },
 "Q51": {
  9: (2, "contradiction", "S12 explicitly does not measure native LFM generation, so no generated-text fluency result exists."),
  69: (1, "support", "Scope limited to LFM plus fixed probe; no claim about native language-model output."),
  11: (1, "support", "States all margins are probe-logit margins at the fixed observer endpoint, not generated text."),
  16: (1, "support", "Lists S12 secondary outputs; none is human-rated fluency."),
  70: (1, "support", "Lists proposal outcome measures; probe metrics only, no fluency rating."),
 },
 "Q52": {
  75: (1, "support", "Gives FRIZZ-v04 compact throughput and RSS but no energy in joules."),
 },
 "Q53": {
  176: (1, "support", "Reader is scoped to QPS records and cannot speak for the full Library; no total count given."),
 },
 "Q54": {
  160: (2, "contradiction", "Construction measurement and larger synthetic corpora are future phases, so no throughput was measured."),
  157: (2, "contradiction", "Bend execution cannot start on this host, so no construction throughput exists."),
  159: (1, "support", "Discusses Bend construction invariants and Alex parity limits; no throughput."),
  158: (1, "support", "Describes the small fixture pattern families; no throughput."),
 },
 "Q55": {
  37: (3, "equivalence", "Every descendant resolves to exactly one canonical root with declared transformation, preserved/changed semantics and a verifier receipt."),
  38: (1, "support", "BANK-v3 freeze caveat on self-derived label provenance; background only."),
  39: (1, "support", "BANK-v3 freeze handling of derivation disagreements; background only."),
 },
 "Q56": {
  199: (3, "equivalence", "Only the 1/12 joint count answers the rule; separate tallies cannot be combined as though the same seeds passed each."),
  200: (2, "support", "Identifies the sole passing seed of the registered conjunction, supporting the one-of-twelve count."),
  198: (1, "support", "Joint operating-point criterion did not replicate across 12 trajectories; no count or tally rule."),
  197: (1, "support", "Gives separate per-condition seed tallies, without the joint count."),
  83: (1, "support", "Requires reporting all 12 trajectories with descriptive n/12 recurrence."),
  81: (1, "support", "Per-seed joint pass/fail labels for three seeds only."),
  188: (0, S, "JEV Q-X1 boundary diagnostic table, not the replication joint count."),
 },
 "Q57": {
  56: (3, "equivalence", "FAS-00 closure requires a new identity for subsequent sensor work and denies Phase 4/5 authorization."),
  142: (1, S, "S09 states it does not authorize FAS-00 Phase 4 or later phases; not the closure itself."),
  114: (1, S, "S01 cannot repair FAS-00 or authorize its online mechanisms; related, not the closure."),
  113: (1, S, "S01 reserved and must not rescue FAS-00; related context."),
  155: (1, "support", "R1 created under its own identity, separate from FAS-00, sharing only model family/revision."),
 },
 "Q58": {
  80: (3, "equivalence", "Routing blocked until provider and batch-shape outputs satisfy correctness contract; qualify fixed-shape schedules against frozen reference before dispatcher."),
  78: (1, "support", "Forge correctness-preservation reporting for filters; related to routing contract only."),
  133: (1, "support", "Gate 3 CPU reference versus CUDA candidate correctness; related background."),
 },
 "Q59": {
  29: (2, "support", "layer_m4_final narrowly fails M1 two-sided transfer check; answers first half."),
  48: (2, "support", "Same finding that layer_m4_final fails M1 narrowly, with numbers templated; first half."),
  32: (2, "support", "ASK rule omitted everywhere; 555 of 584 truth-ASK rows unresolved and 6 executed; second half."),
  31: (1, "support", "Defines the M1 transfer criterion; background for the first half."),
  45: (1, "support", "Ask rule thresholds were fitted on calibration half; background only."),
 },
 "Q60": {
  106: (2, "contradiction", "Tasks supervise only after user logon; no pre-login service installed, so no restart before sign-in."),
  107: (2, "support", "Earlier gateway task exit 0xFFFFFFFF cause remains unresolved."),
 },
}
for qid, m in G.items():
    recs = []
    for i in range(1, 201):
        g, t, n = m.get(i, (0, "unrelated", ""))
        recs.append({"doc_id": f"G4V2-DOC-{i:03d}", "grade": g, "relation_tag": t, "notes": n})
        assert len(n.split()) <= 25, (qid, i, len(n.split()))
    obj = {"query_id": qid, "annotator": "N1", "records": recs,
           "provenance": {"role": "annotator", "annotator_id": "N1", "session": "unknown",
                          "model": "claude-opus-5-5", "batch": "R1", "date_utc": NOW}}
    p = os.path.join(OUT, qid + ".json")
    with open(p, "w", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False, indent=1)
    chk = json.load(open(p, encoding="utf-8"))
    ids = [r["doc_id"] for r in chk["records"]]
    assert len(ids) == 200 and len(set(ids)) == 200 and ids == sorted(ids)
    c = {k: sum(1 for r in chk["records"] if r["grade"] == k) for k in (3, 2, 1, 0, "unresolved")}
    print(qid, c)
