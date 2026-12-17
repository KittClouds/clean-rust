"""Track B parity: Python reference (immutable arc_hybrid.py) vs arc_hybrid_rs on small deterministic populations.
Exact criteria: (1) identical per-step training decision log (transition and relation: gold/pred), (2) identical beam-parse
complete flag, arcs, labels and robust-arc sets on held-out sentences. Scores are compared with a quantization tolerance."""
import json, math, sys, time, os
sys.path.insert(0, os.path.dirname(__file__))
import ah_bridge as B
T0 = time.process_time(); W0 = time.time()
ah = B.load_ref()
CACHE = B.EXP + r"\orraenix-15b-ext\data\source-cache-v06"
train_all = ah.read_conllu(__import__("pathlib").Path(CACHE + r"\ewt\en_ewt-ud-train.conllu"))
dev_all = ah.read_conllu(__import__("pathlib").Path(CACHE + r"\ewt\en_ewt-ud-dev.conllu"))
proj = [s for s in train_all if ah.is_projective(s)]
dev50 = dev_all[:50]
results = {}
for name, ntrain in (("P50", 50), ("P300", 300)):
    tr = proj[:ntrain]
    ref = ah.ArcHybrid(beam=8)
    log = []
    for obj, kind in ((ref.trans, 0), (ref.rel, 1)):
        orig = obj.update
        def mk(orig, kind):
            def u(feats, truth, pred):
                log.append((kind, truth, pred)); orig(feats, truth, pred)
            return u
        obj.update = mk(orig, kind)
    c_ref = time.process_time(); ref.train(tr, epochs=1); ref_train_cpu = time.process_time() - c_ref
    rels = sorted(ref.rel_inventory); tn = {"LA": 0, "RA": 1, "SH": 2}; rid = {r: i for i, r in enumerate(rels)}
    ref_codes = [(k << 30) | ((tn[t] if k == 0 else rid[t]) << 15) | (tn[p] if k == 0 else rid[p]) for k, t, p in log]
    rs = B.Rust(rels, bits=21); rs.set_pairs(ref.rel_pair); rs.log(True)
    enc = B.Enc(tr, rid)
    c_rs = time.process_time(); miss = rs.epoch(enc, list(range(len(tr)))); rs_train_cpu = time.process_time() - c_rs
    rs_codes = [int(x) for x in rs.get_log()]
    train_identical = (ref_codes == rs_codes)
    first_div = next((i for i, (a, b) in enumerate(zip(ref_codes, rs_codes)) if a != b), None)
    rs.finalize()
    # parse
    c_rp = time.process_time(); ref_out = [ref.parse(s) for s in dev50]; ref_parse_cpu = time.process_time() - c_rp
    de = B.Enc(dev50, rid)
    c_rsp = time.process_time(); oh, orl, orb, meta = rs.parse(de, 8); rs_parse_cpu = time.process_time() - c_rsp
    same_complete = same_arcs = same_robust = 0; max_mdiff = 0.0; max_sdiff = 0.0; n_cmp_margin = 0
    for i, (s, o) in enumerate(zip(dev50, ref_out)):
        a, z = int(de.off[i]), int(de.off[i + 1])
        rc = bool(meta[i, 0])
        if rc == o["complete"]: same_complete += 1
        if not (rc and o["complete"]):
            if rc == o["complete"]: same_arcs += 1; same_robust += 1
            continue
        pred = {d: (h, rels[orl[a + d]]) for d in range(1, z - a) for h in [int(oh[a + d])]}
        ref_pred = {d: (h, r) for h, d, r in o["arcs"]}
        if pred == ref_pred: same_arcs += 1
        rr = {(h, d, rels[orl[a + d]]) for d in range(1, z - a) for h in [int(oh[a + d])] if orb[a + d]}
        if rr == set(o["robust_arcs"]): same_robust += 1
        if o["margin"] is not None and not math.isnan(meta[i, 1]):
            max_mdiff = max(max_mdiff, abs(o["margin"] - meta[i, 1])); n_cmp_margin += 1
        max_sdiff = max(max_sdiff, abs(o["score"] - meta[i, 3]))
    # quantized (i32 fixed point, scale 2^16) inference mode vs reference
    rs.mode(True); oh2, orl2, orb2, meta2 = rs.parse(de, 8); rs.mode(False)
    q_same_arcs = 0
    for i, (s, o) in enumerate(zip(dev50, ref_out)):
        a, z = int(de.off[i]), int(de.off[i + 1])
        if bool(meta2[i, 0]) and o["complete"]:
            q_same_arcs += int({d: (int(oh2[a + d]), rels[orl2[a + d]]) for d in range(1, z - a)} == {d: (h, r) for h, d, r in o["arcs"]})
    results[name] = {"quantized_i32_same_arcs_vs_reference": q_same_arcs, "rust_used_slots_trans": rs.stat(4), "rust_used_slots_rel": rs.stat(5), "train_sentences": len(tr), "steps_logged_ref": len(ref_codes), "steps_logged_rust": len(rs_codes), "training_log_identical": train_identical,
                     "first_divergence_index": first_div, "rust_transition_mistakes": miss, "ref_nonzero_trans": len(ref.trans.w), "ref_nonzero_rel": len(ref.rel.w),
                     "rust_avg_nonzero_trans": rs.stat(2), "rust_avg_nonzero_rel": rs.stat(3), "rust_raw_nonzero_trans": rs.stat(0), "rust_raw_nonzero_rel": rs.stat(1),
                     "dev_sentences": 50, "same_complete": same_complete, "same_arcs_and_labels": same_arcs, "same_robust_sets": same_robust,
                     "max_abs_margin_diff": max_mdiff, "max_abs_score_diff": max_sdiff, "margin_pairs_compared": n_cmp_margin,
                     "cpu_ref_train_s": round(ref_train_cpu, 3), "cpu_rust_train_s": round(rs_train_cpu, 4), "cpu_ref_parse_s": round(ref_parse_cpu, 3), "cpu_rust_parse_s": round(rs_parse_cpu, 4)}
    results[name]["PASS_exact"] = bool(train_identical and same_complete == 50 and same_arcs == 50 and same_robust == 50)
cpu = time.process_time() - T0; pk, free = B.win_mem()
rec = {"schema": "C15-15B-RS-PARITY-v1", "dll_sha256": B.sha_file(B.DLL), "ref_sha256": B.sha_file(B.REF), "table_slots_log2": 21, "results": results,
       "cpu_seconds": round(cpu, 4), "wall_seconds": round(time.time() - W0, 3), "peak_working_set_bytes": pk, "free_ram_bytes": free}
os.makedirs(B.OUT + r"\results", exist_ok=True)
json.dump(rec, open(B.OUT + r"\results\15B-RS-PARITY-A001.json", "w"), indent=1)
print(json.dumps(rec, indent=1))
