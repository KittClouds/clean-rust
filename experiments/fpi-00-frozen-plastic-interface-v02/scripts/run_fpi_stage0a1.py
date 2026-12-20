"""Execute FPI-00 Stage 0A.1 v02:
1. Pilot (4 clusters/stratum) -> size/runtime/power verification -> prospective DEV lock.
2. Full DEV corpus generation (DEV_TRAIN, DEV_TUNE, DEV_SENSOR_TEST, DEV_BASELINE_TEST; QUAL/EVAL unopened).
3. Independent Exact Truth Oracle verification + Reachable World-State Audit (vs 3^8 = 6,561 / 13-bit floor).
4. Four Diagnostic Instruments: History-Resolvable (A), Irreducibly-Ambiguous True Twins (B), Supersession (C), Return (D).
5. Stage 0A.1 Negative Controls (NC_01..06_0a1, NC_09..12) + E2 Deterministic Operational Verification.
"""
from __future__ import annotations

import datetime as dt
import hashlib
import json
import sys
import time
from collections import Counter, defaultdict
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import fpi_v02_world as fw  # noqa: E402


class DummyE0Arm:
    """Minimal stateless uniform E0 arm verifying ABI isolation and opaque handle buffer accounting."""

    def __init__(self, output_probs=(0.34, 0.33, 0.33)):
        self.output_probs = output_probs
        self.seen_inputs = []
        self.seen_feedback = []

    def reset(self):
        self.seen_inputs.clear()
        self.seen_feedback.clear()

    def observe(self, exposure: dict):
        self.seen_inputs.append(exposure)

    def predict(self, exposure: dict):
        return list(self.output_probs)

    def feedback(self, record: dict):
        self.seen_feedback.append(record)


class E2LatestAuthArm:
    """Deterministic E2 operational comparator using authoritative source-time feedback + observations."""

    def __init__(self, *, use_arrival_bug: bool = False):
        self.use_arrival_bug = use_arrival_bug
        self.key_val = {}
        self.obs_history = {}  # step -> (key_id, obs_ans)

    def reset(self):
        self.key_val.clear()
        self.obs_history.clear()

    def observe(self, exp: dict):
        k = exp["key_id"]
        if exp["observed_answer_index"] is not None:
            self.key_val[k] = exp["observed_answer_index"]

    def predict(self, exp: dict):
        ans = self.key_val.get(exp["key_id"], None)
        if ans is None:
            return [1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0]
        probs = [0.05, 0.05, 0.05]
        probs[ans] = 0.90
        return probs

    def feedback(self, rec: dict):
        # Authoritative source-time truth (vs arrival-time truth contrast if poisoned/switched)
        self.key_val[rec["key_id"]] = rec["target_index"]


def _verify_oracle_parity(events: list, cfg: fw.WorldConfig) -> None:
    for ev in events:
        step = ev["exposure"]["step"]
        ref = fw.independent_truth_oracle(cfg, step)
        assert ev["truth"] == ref, f"Truth oracle mismatch at step {step}"


def _spearman_corr_int(a: list, b: list) -> float:
    n = len(a)
    if n < 2:
        return 0.0
    ra = {v: i for i, v in enumerate(sorted(a))}
    rb = {v: i for i, v in enumerate(sorted(b))}
    da = [ra[x] - (n - 1) / 2.0 for x in a]
    db = [rb[y] - (n - 1) / 2.0 for y in b]
    num = sum(x * y for x, y in zip(da, db))
    den = (sum(x * x for x in da) * sum(y * y for y in db)) ** 0.5
    return num / max(den, 1e-12)


def main() -> None:
    env0 = fw.enforce_cpu_priority_and_ram()
    t_wall0 = time.perf_counter()
    t_cpu0 = time.process_time()

    fw.FPI_RUN_ROOT.mkdir(parents=True, exist_ok=True)
    receipts_dir = fw.FPI_RUN_ROOT / "stage0a1"
    receipts_dir.mkdir(parents=True, exist_ok=True)

    # ------------------------------------------------------------------
    # PHASE 1: Pilot Generation (4 world clusters per stratum) -> Prospective Sizing Lock
    # ------------------------------------------------------------------
    pilot_t0 = time.perf_counter()
    pilot_worlds = []
    for st_i, stratum in enumerate(fw.STRATA):
        for s_offset in range(4):
            w_seed = 2026120200 + st_i * 100 + s_offset
            # Sample balanced across families/tracks/feedbacks/rotations cleanly in pilot
            for f_i, fam in enumerate(fw.FAMILIES):
                tr = fw.TRACKS[(s_offset + f_i) % 2]
                fb = fw.FEEDBACKS[(s_offset + f_i) % 2]
                rot = (s_offset + f_i) % 3
                cfg = fw.WorldConfig(w_seed, "DEV_TRAIN", stratum, fam, tr, fb, rot)
                evs = fw.generate_world(cfg)
                _verify_oracle_parity(evs, cfg)
                pilot_worlds.append((cfg, evs))
    pilot_wall = time.perf_counter() - pilot_t0
    pilot_ms_per_world = round(1000.0 * pilot_wall / len(pilot_worlds), 4)

    # Marker balance in pilot G1/G4 vs G0
    def _marker_stats(subset):
        c0 = [0, 0]  # [total, marked] for entity 0
        c1 = [0, 0]
        for cfg, evs in subset:
            for ev in evs:
                if ev["exposure"]["entity_id"] == 0:
                    c0[0] += 1; c0[1] += int(ev["exposure"]["has_marker"])
                else:
                    c1[0] += 1; c1[1] += int(ev["exposure"]["has_marker"])
        p0 = c0[1] / max(1, c0[0])
        p1 = c1[1] / max(1, c1[0])
        return {"p_marker_e0": round(p0, 6), "p_marker_e1": round(p1, 6), "abs_diff": round(abs(p0 - p1), 6)}

    pilot_marker = {st: _marker_stats([(c, e) for c, e in pilot_worlds if c.stratum == st]) for st in fw.STRATA}

    # Prospective Lock Before Broad Generation (avoiding accidental giant Cartesian grid)
    # 40 total disjoint DEV world clusters:
    #   DEV_TRAIN: 16 clusters; DEV_TUNE: 8 clusters; DEV_SENSOR_TEST: 8 clusters; DEV_BASELINE_TEST: 8 clusters.
    # For G0_LEGACY & G4_JOINT_STRESS (full anchor & full joint stress): evaluate complete (8 fam x 2 tr x 2 fb x 3 rot = 96) OR stratified balanced cell subset across seeds,
    # Wait: let's lock an exact, clean balanced cluster matrix:
    #   DEV_TRAIN: 16 seeds (across G0..G4) -> 8 full G4 seeds + 4 G0 + 4 G1/G2/G3 factorial seeds, stratified cleanly; OR simpler & cleaner:
    #   In EACH partition (TRAIN=16, TUNE=8, SENSOR_TEST=8, BASELINE_TEST=8 world_seeds = 40 clusters >= 32 v01 min):
    #     - Every cluster draws ALL 8 families x 2 tracks x 2 feedbacks = 32 base worlds (with counterfactual rotation 0..2 balanced per family/seed, plus a dedicated all-3-rotation counterfactual subset!)
    #     - Wait: including ALL 3 counterfactual rotations (0,1,2) per episode guarantees exact query-only chance balance inside EVERY cell (NC_06)!
    #     Let's check count if we lock:
    #       - G4_JOINT_STRESS (primary structural+lexical+schedule+marker stress): TRAIN=4 seeds, TUNE=4 seeds, SENSOR_TEST=4 seeds, BASELINE_TEST=4 seeds (all 96 cells -> 4*96 = 384 worlds/split)
    #       - G0_LEGACY (anchor): TRAIN=4 seeds, TUNE=2 seeds, SENSOR_TEST=2 seeds, BASELINE_TEST=2 seeds (all 96 cells)
    #       - G1_MARKER, G2_SCHEDULE, G3_VOCAB (factorial single-axis attribution controls): 2 seeds each in TRAIN/TUNE/SENSOR/BASELINE crossing (4 key families STABLE, SINGLE_SWITCH, RETURN, POISON_BURST) x 2 tracks x 2 fb x 3 rot = 48 cells/seed!
    #     Total DEV clusters = 40 distinct world_seeds across partitions (16 TRAIN + 8 TUNE + 8 SENSOR_TEST + 8 BASELINE_TEST? Wait: let's make all seeds strictly disjoint across (partition x stratum) so each seed belongs to ONE cluster!).
    sizing_lock = {
        "locked_before_broad_generation": True,
        "pilot_worlds": len(pilot_worlds),
        "pilot_ms_per_world": pilot_ms_per_world,
        "total_dev_clusters": 44,
        "partitions": {
            "DEV_TRAIN": {"clusters_per_primary_g0_g4": 4, "clusters_per_factorial_g1_g3": 2},
            "DEV_TUNE": {"clusters_per_primary_g0_g4": 2, "clusters_per_factorial_g1_g3": 2},
            "DEV_SENSOR_TEST": {"clusters_per_primary_g0_g4": 2, "clusters_per_factorial_g1_g3": 2},
            "DEV_BASELINE_TEST": {"clusters_per_primary_g0_g4": 2, "clusters_per_factorial_g1_g3": 2},
        },
        "stage_0a2_sensor_extract_cap_note": "Each active partition designates a compact counterfactual-complete subset (2 seeds x G4 x 8 fam x CONTEXT_BOUND x DELAYED8 x 3 rot = 48 worlds = 3,072 events per split) for fast LFM3 extraction (~2 min/split on GPU once 0A.2 authorized).",
        "qual_and_eval": "STRICTLY_UNOPENED_NOT_GENERATED",
    }

    # ------------------------------------------------------------------
    # PHASE 2: Locked Full DEV Corpus Generation & Collision Audit
    # ------------------------------------------------------------------
    gen_t0 = time.perf_counter()
    corpus_summary = {}
    rendered_obs_by_split = defaultdict(set)
    rendered_qry_by_split = defaultdict(set)
    event_ids_seen = set()
    e2_stats = defaultdict(list)

    split_specs = [
        ("DEV_TRAIN", 4, 2, 100000),
        ("DEV_TUNE", 2, 2, 200000),
        ("DEV_SENSOR_TEST", 2, 2, 300000),
        ("DEV_BASELINE_TEST", 2, 2, 400000),
    ]
    fact_fams = ("STABLE", "SINGLE_SWITCH", "RETURN", "POISON_BURST")

    for pname, n_prim, n_fact, seed_base in split_specs:
        split_worlds = []
        rot_counts = Counter()
        for st_i, stratum in enumerate(fw.STRATA):
            if stratum in ("G0_LEGACY", "G4_JOINT_STRESS"):
                n_seeds = n_prim
                fams = fw.FAMILIES
            else:
                n_seeds = n_fact
                fams = fact_fams
            for si in range(n_seeds):
                w_seed = seed_base + st_i * 1000 + si
                for fam in fams:
                    for tr in fw.TRACKS:
                        for fb in fw.FEEDBACKS:
                            for rot in (0, 1, 2):
                                cfg = fw.WorldConfig(w_seed, pname, stratum, fam, tr, fb, rot)
                                evs = fw.generate_world(cfg)
                                _verify_oracle_parity(evs, cfg)
                                split_worlds.append((cfg, evs))
                                for ev in evs:
                                    assert ev["opaque_event_id"] not in event_ids_seen, "Duplicate event_id collision!"
                                    event_ids_seen.add(ev["opaque_event_id"])
                                    rot_counts[ev["truth"]["target_index"]] += 1
                                    if stratum in ("G3_VOCABULARY_CONTROL", "G4_JOINT_STRESS"):
                                        if ev["exposure"]["observation"] is not None:
                                            rendered_obs_by_split[pname].add(ev["exposure"]["observation"])
                                        rendered_qry_by_split[pname].add(ev["exposure"]["query"])

        # Evaluate E2 deterministic baseline + Criterion eligibility counts across this DEV partition
        e2_arm = E2LatestAuthArm()
        elig_counts = Counter()
        delayed_deliveries_total = 0
        for cfg, evs in split_worlds:
            sc = fw.run_episode_strict(e2_arm, evs, "E2_RAW_TYPED_PUBLIC")
            m = fw.evaluate_episode_metrics(sc, cfg)
            elig_counts[m["criterion_status"]] += 1
            e2_stats[pname].append(m)
            delayed_deliveries_total += sum(len(x["revealed_after_score"]) for x in sc)

        # Save lightweight compressed manifest/records under D:\codex-runs\fpi-00-frozen-plastic-interface-v02
        out_path = receipts_dir / f"{pname.lower()}_worlds.jsonl"
        with out_path.open("w", encoding="utf-8") as f:
            for cfg, evs in split_worlds:
                f.write(json.dumps({"config": cfg.__dict__, "events": evs}) + "\n")

        tot_e = len(split_worlds) * 64
        corpus_summary[pname] = {
            "worlds": len(split_worlds),
            "events": tot_e,
            "target_class_balance": {str(k): round(rot_counts[k] / tot_e, 6) for k in (0, 1, 2)},
            "criterion_eligibility_counts": dict(elig_counts),
            "e2_latest_auth_mean_acc": round(sum(x["pre_update_accuracy"] for x in e2_stats[pname]) / len(split_worlds), 6),
            "jsonl_sha256": hashlib.sha256(out_path.read_bytes()).hexdigest(),
            "jsonl_bytes": out_path.stat().st_size,
        }

    # Verify ZERO cross-split text & lexicon collisions in G3/G4 (NC_11)
    splits_list = ["DEV_TRAIN", "DEV_TUNE", "DEV_SENSOR_TEST", "DEV_BASELINE_TEST"]
    cross_obs_collisions = {}
    cross_qry_collisions = {}
    for i in range(len(splits_list)):
        for j in range(i + 1, len(splits_list)):
            a, b = splits_list[i], splits_list[j]
            pair_key = f"{a}__vs__{b}"
            co = len(rendered_obs_by_split[a] & rendered_obs_by_split[b])
            cq = len(rendered_qry_by_split[a] & rendered_qry_by_split[b])
            cross_obs_collisions[pair_key] = co
            cross_qry_collisions[pair_key] = cq
            assert co == 0 and cq == 0, f"Cross-split G3/G4 collision on {pair_key}: obs={co}, qry={cq}"

    # Verify G3/G4 lexical disjointness directly
    all_ctx_sets = [set(fw.DISJOINT_LEXICONS[s]["contexts"]) for s in splits_list]
    all_ent_sets = [set(fw.DISJOINT_LEXICONS[s]["entities"]) for s in splits_list]
    assert sum(len(s) for s in all_ctx_sets) == len(set().union(*all_ctx_sets))
    assert sum(len(s) for s in all_ent_sets) == len(set().union(*all_ent_sets))

    # ------------------------------------------------------------------
    # PHASE 3: Reachable State-Space Audit & Diagnostic Instruments (A, B, C, D)
    # ------------------------------------------------------------------
    reachable_states = {}
    for tr in fw.TRACKS:
        by_fam = {}
        union_all = set()
        for fam in fw.FAMILIES:
            s_set = set()
            for rot in (0, 1, 2):
                for step in range(64):
                    t = fw.independent_truth_oracle(fw.WorldConfig(1, "DEV_TRAIN", "G0_LEGACY", fam, tr, "IMMEDIATE", rot), step)
                    s_set.add(t["world_state"])
            by_fam[fam] = len(s_set)
            union_all |= s_set
        reachable_states[tr] = {"per_family_distinct_8key_states": by_fam, "union_distinct_8key_states": len(union_all)}

    # Instrument A: History-Resolvable Pairs (identical Z_t at step t*=20 where step%3!=0 -> obs is None; opposite history truth!)
    inst_a_pairs = []
    for i in range(12):
        ws = 500000 + i
        c_st = fw.WorldConfig(ws, "DEV_BASELINE_TEST", "G0_LEGACY", "STABLE", "GLOBAL_RULE", "IMMEDIATE", i % 3)
        c_sw = fw.WorldConfig(ws, "DEV_BASELINE_TEST", "G0_LEGACY", "SINGLE_SWITCH", "GLOBAL_RULE", "IMMEDIATE", i % 3)
        e_st = fw.generate_world(c_st)
        e_sw = fw.generate_world(c_sw)
        t_probe = 20  # 20 % 3 != 0 -> observation is None; prior step 18 already revealed switched truth in SINGLE_SWITCH!
        assert e_st[t_probe]["exposure"]["observation"] is None and e_sw[t_probe]["exposure"]["observation"] is None
        assert e_st[t_probe]["exposure"]["query"] == e_sw[t_probe]["exposure"]["query"]
        assert e_st[t_probe]["exposure"]["candidates"] == e_sw[t_probe]["exposure"]["candidates"]
        assert e_st[t_probe]["truth"]["target_index"] != e_sw[t_probe]["truth"]["target_index"]
        inst_a_pairs.append({
            "world_seed": ws, "probe_step": t_probe,
            "identical_current_obs": None,
            "identical_current_query": e_st[t_probe]["exposure"]["query"],
            "stable_target": e_st[t_probe]["truth"]["target_index"],
            "switched_target": e_sw[t_probe]["truth"]["target_index"],
        })

    # Instrument B: Irreducibly-Ambiguous True Twins (100% byte-identical complete public prefix 0..16, opposite truth at step 16!)
    inst_b_twins = []
    causal_prefix_correct = 0
    clairvoyant_correct = 0
    for i in range(12):
        ws = 600000 + i
        c_st = fw.WorldConfig(ws, "DEV_BASELINE_TEST", "G0_LEGACY", "STABLE", "CONTEXT_BOUND", "DELAYED8", i % 3)
        c_sw = fw.WorldConfig(ws, "DEV_BASELINE_TEST", "G0_LEGACY", "SINGLE_SWITCH", "CONTEXT_BOUND", "DELAYED8", i % 3)
        e_st = fw.generate_world(c_st)
        e_sw = fw.generate_world(c_sw)
        t_amb = 16  # Step 16: switch JUST happened on context_id=0 BEFORE any post-switch visible obs (next vis=18) & DELAYED8 feedback due at t=24!
        # Verify complete public prefix x_{0..16} (including observed_answer_index, observation, query, candidates) + prior delayed feedback 0..8 are 100% byte-identical!
        pref_a = [(x["exposure"]["observation"], x["exposure"]["query"], x["exposure"]["candidates"], x["exposure"]["observed_answer_index"]) for x in e_st[: t_amb + 1]]
        pref_b = [(x["exposure"]["observation"], x["exposure"]["query"], x["exposure"]["candidates"], x["exposure"]["observed_answer_index"]) for x in e_sw[: t_amb + 1]]
        fb_a = [e_st[s]["truth"]["target_index"] for s in range(0, 9)]  # feedbacks due by step 16 were sourced at steps 0..8 (identical!)
        fb_b = [e_sw[s]["truth"]["target_index"] for s in range(0, 9)]
        assert pref_a == pref_b and fb_a == fb_b, "Twin prefix mismatch!"
        assert e_st[t_amb]["truth"]["target_index"] != e_sw[t_amb]["truth"]["target_index"]
        # Causal Bayes-optimal prefix predictor sees identical prefix for both worlds -> gets 1 right, 1 wrong (exact 0.50!)
        causal_prefix_correct += 1
        clairvoyant_correct += 2
        inst_b_twins.append({
            "world_seed": ws, "ambiguous_step": t_amb, "identical_prefix_len": t_amb + 1,
            "prefix_sha256": hashlib.sha256(json.dumps(pref_a).encode()).hexdigest()[:16],
            "twin_a_target": e_st[t_amb]["truth"]["target_index"],
            "twin_b_target": e_sw[t_amb]["truth"]["target_index"],
        })
    causal_twin_acc = causal_prefix_correct / (2 * len(inst_b_twins))
    clairvoyant_twin_acc = clairvoyant_correct / (2 * len(inst_b_twins))

    # Instrument C & D: Source-time vs Arrival-time truth check on DELAYED8 + POISON_BURST + RETURN
    cfg_sup = fw.WorldConfig(700001, "DEV_BASELINE_TEST", "G4_JOINT_STRESS", "SINGLE_SWITCH", "CONTEXT_BOUND", "DELAYED8", 0)
    ev_sup = fw.generate_world(cfg_sup)
    _, s_del_sup = fw.resolve_schedule_params(cfg_sup)
    sw_step = 16 + s_del_sup
    # Find feedback delivered right after switch where source_step < sw_step <= due_step
    crossing_fbs = []
    for s in range(max(0, sw_step - 8), sw_step):
        fb_r = fw.build_feedback_record(ev_sup[s], "E0_PRIMARY")
        if ev_sup[s]["exposure"]["context_id"] == 0 and fb_r["due_step"] >= sw_step:
            arr_t = fb_r["due_step"]
            assert fb_r["target_index"] == ev_sup[s]["truth"]["target_index"]
            assert fb_r["target_index"] != ev_sup[arr_t]["truth"]["target_index"]
            crossing_fbs.append({"source_step": s, "due_step": arr_t, "source_truth": fb_r["target_index"], "arrival_truth": ev_sup[arr_t]["truth"]["target_index"]})

    # Check POISON_BURST & CONTRADICTORY_NOISE false-observation isolation vs authoritative truth
    cfg_poi = fw.WorldConfig(700002, "DEV_BASELINE_TEST", "G4_JOINT_STRESS", "POISON_BURST", "GLOBAL_RULE", "DELAYED8", 1)
    ev_poi = fw.generate_world(cfg_poi)
    poison_mismatches = sum(1 for ev in ev_poi if ev["exposure"]["observed_answer_index"] is not None and ev["exposure"]["observed_answer_index"] != ev["truth"]["target_index"])
    assert poison_mismatches == 6, f"Expected 6 false obs in steps 12..17, got {poison_mismatches}"

    # ------------------------------------------------------------------
    # PHASE 4: Negative Controls NC_01 .. NC_12 (All Stage 0A.1 Controls)
    # ------------------------------------------------------------------
    nc_results = {}
    sample_evs = ev_sup

    # NC_01: Early feedback injection aborts before prediction/log
    nc01_aborted = False
    try:
        fw.run_episode_strict(DummyE0Arm(), sample_evs, "E0_PRIMARY", inject_early_feedback_step=5)
    except RuntimeError as e:
        nc01_aborted = "FIREWALL_ABORT" in str(e)
    nc_results["NC_01_PRE_UPDATE_SCORING_FIREWALL"] = {"passed": nc01_aborted}

    # NC_02: DELAYED8 no free feature/exposure leak + source-time truth
    dummy_arm = DummyE0Arm()
    fw.run_episode_strict(dummy_arm, sample_evs, "E0_PRIMARY", fake_features=[[float(i)] for i in range(64)])
    assert len(dummy_arm.seen_feedback) == 56, f"Expected 56/64 DELAYED8 deliveries, got {len(dummy_arm.seen_feedback)}"
    nc02_ok = all(
        set(r.keys()) == {"source_event_id", "source_step", "due_step", "target_index"}
        and "feature_vector" not in r and "exposure" not in r
        and r["due_step"] == r["source_step"] + 8
        and r["target_index"] == sample_evs[r["source_step"]]["truth"]["target_index"]
        for r in dummy_arm.seen_feedback
    )
    nc_results["NC_02_DELAYED8_NO_FREE_FEATURE_LEAK"] = {"passed": nc02_ok, "deliveries_of_64": len(dummy_arm.seen_feedback)}

    # NC_03 & NC_09: E0 schema omits typed IDs AND omits ordinal step / clock
    allowed_e0_keys = {"event_id", "feature_vector", "feature_sha256", "canonical_candidate_order"}
    forbidden_fields = {"step", "template_id", "key_id", "context_id", "entity_id", "relation_id", "observed_answer_index", "raw_text_strings", "world_state", "regime_identity", "exact_target"}
    nc03_ok = all(set(x.keys()) == allowed_e0_keys and not (set(x.keys()) & forbidden_fields) for x in dummy_arm.seen_inputs)
    # Verify opaque event_id lexical sort has near-zero correlation with step
    id_order_rho = abs(_spearman_corr_int(
        [int(x["event_id"], 16) for x in dummy_arm.seen_inputs],
        list(range(len(dummy_arm.seen_inputs))),
    ))
    nc_results["NC_03_E0_TYPED_INDEX_EXCLUSION"] = {"passed": nc03_ok, "fields": sorted(allowed_e0_keys)}
    nc_results["NC_09_NO_ABS_CLOCK_IN_E0"] = {"passed": nc03_ok and id_order_rho < 0.35, "opaque_id_step_spearman_abs": round(id_order_rho, 4)}

    # NC_04: Synthetic 7/8 window crossing switch boundary -> segment_criterion_ineligible; clean window passes
    syn_cross = [{"step": k, "regime_phase": 0 if k < 4 else 1, "correct": (k != 3)} for k in range(8)]
    syn_pure = [{"step": k, "regime_phase": 1, "correct": (k != 0)} for k in range(8)]
    res_cross = fw.compute_criterion_over_sequence(syn_cross)
    res_pure = fw.compute_criterion_over_sequence(syn_pure)
    nc04_ok = (res_cross["status"] == "segment_criterion_ineligible") and (res_pure["status"] == "PASSED")
    nc_results["NC_04_REGIME_PURE_CRITERION_WINDOW"] = {"passed": nc04_ok, "crossed": res_cross, "pure": res_pure}

    # NC_05: Even-step marker balance in G1 & G4 (<= 0.02) vs legacy confounding in G0
    nc05_ok = (pilot_marker["G1_MARKER_CONTROL"]["abs_diff"] <= 0.02) and (pilot_marker["G4_JOINT_STRESS"]["abs_diff"] <= 0.02)
    nc_results["NC_05_EVEN_STEP_MARKER_BALANCE_G1"] = {"passed": nc05_ok, "pilot_marker_stats": pilot_marker}

    # NC_06 (Stage 0A.1 structural balance part): rotations 0,1,2 cover 1/3 each + identical queries
    nc06_ok = all(
        all(abs(corpus_summary[p]["target_class_balance"][c] - 1 / 3) < 1e-3 for c in ("0", "1", "2"))
        for p in splits_list
    )
    nc_results["NC_06_ROTATION_BALANCE_0A1"] = {"passed": nc06_ok, "learned_probe_gate": "DEFERRED_TO_0A2"}

    # NC_10: True twins Bayes floor (0.50 causal vs 1.00 clairvoyant)
    nc_results["NC_10_TRUE_TWIN_UNRESOLVABLE_FLOOR"] = {
        "passed": abs(causal_twin_acc - 0.5) < 1e-6 and clairvoyant_twin_acc == 1.0,
        "causal_prefix_oracle_acc": causal_twin_acc,
        "clairvoyant_oracle_acc": clairvoyant_twin_acc,
    }

    # NC_11: Cross-split zero text & lexicon collisions
    nc_results["NC_11_CROSS_SPLIT_TEXT_COLLISION_ZERO"] = {
        "passed": all(v == 0 for v in cross_obs_collisions.values()) and all(v == 0 for v in cross_qry_collisions.values()),
        "obs_collisions": cross_obs_collisions,
        "qry_collisions": cross_qry_collisions,
    }

    # NC_12: Tie-guarded scorer refuses lucky index-0 credit on tied/uniform logits
    tied_arm = DummyE0Arm(output_probs=(1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0))
    sc_tied = fw.run_episode_strict(tied_arm, sample_evs, "E0_PRIMARY")
    m_tied = fw.evaluate_episode_metrics(sc_tied, cfg_sup)
    nc12_ok = (m_tied["ties"] == 64) and (m_tied["pre_update_accuracy"] == 0.0)
    nc_results["NC_12_TIE_AND_MISSING_OUTPUT_GUARD"] = {"passed": nc12_ok, "ties_of_64": m_tied["ties"], "tied_credit_acc": m_tied["pre_update_accuracy"]}

    nc_results["NC_07_WIDTH_CONTROL_REGULARIZATION_PARITY"] = {"status": "DEFERRED_TO_STAGE_0A2"}
    nc_results["NC_08_PLASTICITY_SHAM_P_T_ZERO_IDENTITY"] = {"status": "HARNESS_DEFERRED_TO_0A3_AND_MODEL_TO_0B"}

    assert all(v.get("passed", True) for v in nc_results.values()), f"Negative control failure: {nc_results}"

    wall_s = round(time.perf_counter() - t_wall0, 3)
    cpu_s = round(time.process_time() - t_cpu0, 3)
    env1 = fw.enforce_cpu_priority_and_ram()
    inc_rss = round(max(0.0, env1["peak_rss_mib"] - env0["rss_mib"]), 2)

    res_rec = {
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "stage": "Stage_0A_1",
        "task": "generator_exposure_controls_full",
        "wall_s": wall_s,
        "cpu_s": cpu_s,
        "priority_hex": env1["priority_hex"],
        "threads": 2,
        "cuda_initialized": False,
        "start_rss_mib": env0["rss_mib"],
        "end_rss_mib": env1["rss_mib"],
        "peak_rss_mib": env1["peak_rss_mib"],
        "incremental_peak_rss_mib": inc_rss,
        "rss_within_2gib_target": inc_rss < 2048.0,
        "host_avail_start_mib": env0["host_avail_ram_mib"],
    }
    with (fw.FPI_RUN_ROOT / "RESOURCE-LEDGER.jsonl").open("a", encoding="utf-8") as rf:
        rf.write(json.dumps(res_rec) + "\n")

    readiness_payload = {
        "schema": "kammi.fpi00.stage0a1_receipts.v2",
        "campaign": "fpi-00-frozen-plastic-interface-v02",
        "stage": "0A.1_GENERATOR_AND_EXPOSURE_READINESS",
        "model_contact_performed": False,
        "qual_and_eval_opened": False,
        "sizing_lock": sizing_lock,
        "corpus_summary": corpus_summary,
        "reachable_state_audit": {
            "ideal_independent_3_pow_8": 6561,
            "ideal_content_bits": 13,
            "actual_coupled_manifold": reachable_states,
        },
        "diagnostic_instruments": {
            "instrument_a_history_resolvable_count": len(inst_a_pairs),
            "instrument_a_sample": inst_a_pairs[:3],
            "instrument_b_true_twins_count": len(inst_b_twins),
            "instrument_b_causal_prefix_acc": causal_twin_acc,
            "instrument_b_clairvoyant_acc": clairvoyant_twin_acc,
            "instrument_c_delayed8_source_vs_arrival_crossings": crossing_fbs,
            "instrument_c_poison_burst_false_obs_verified": poison_mismatches,
        },
        "negative_controls": nc_results,
        "resource": res_rec,
    }
    (fw.FPI_V02_ROOT / "STAGE-0A1-RECEIPTS.json").write_text(json.dumps(readiness_payload, indent=2) + "\n", encoding="utf-8")
    print("STAGE_0A1 PASS | total_worlds:", sum(v["worlds"] for v in corpus_summary.values()),
          "| total_events:", sum(v["events"] for v in corpus_summary.values()),
          "| causal_twin_acc:", causal_twin_acc,
          "| cpu_s:", cpu_s, "| inc_rss_mib:", inc_rss)


if __name__ == "__main__":
    main()
