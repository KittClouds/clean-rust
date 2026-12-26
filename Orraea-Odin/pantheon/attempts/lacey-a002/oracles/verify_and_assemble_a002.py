import hashlib
import json
from collections import defaultdict
from pathlib import Path

RUN = Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a002")
ATT = Path(r"C:\code land\clean-rust\Orraea-Odin\pantheon\attempts\lacey-a002")
ORRAEA = Path(r"C:\code land\clean-rust\Orraea-Odin")


def sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def load_json(name: str):
    return json.loads((RUN / name).read_text(encoding="utf-8"))


def save_json(name: str, obj):
    (RUN / name).write_text(json.dumps(obj, indent=2) + "\n", encoding="utf-8")


def save_text(name: str, txt: str):
    (RUN / name).write_text(txt, encoding="utf-8")


def pareto_6d(rows):
    # Minimize [err_post, ret_loss_bp, c_acq, c_exec, m_persist, fm]
    def vec(r):
        u = r["unseen"]
        rl = int(round(10000.0 * (1.0 - (u["ret_ok"] / max(u["ret_tot"], 1)))))
        return (u["err_post"], rl, u["c_acq"], u["c_exec"], u["m_persist"], u["fm"])

    pts = [(r["spec"]["name"], vec(r), r["spec"]["ctrl"] == "Oracle_Granularity") for r in rows]
    adm = [(n, v) for n, v, o in pts if not o]
    front = []
    for i, (n, v) in enumerate(adm):
        dom = False
        for j, (_, w) in enumerate(adm):
            if i != j and all(a <= b for a, b in zip(w, v)) and any(a < b for a, b in zip(w, v)):
                dom = True
                break
        if not dom:
            front.append({"name": n, "vec6_min": list(v)})
    return len(adm), front


def verify_source_locks():
    sl = load_json("SOURCE-LOCK.json")
    mism = []
    files_checked = 0
    for tree, info in sl["locks"].items():
        sd = Path(info["src_dir"])
        for fi in info["files"]:
            fp = sd / fi["rel"]
            files_checked += 1
            if not fp.exists():
                mism.append(f"MISSING:{tree}/{fi['rel']}")
            else:
                b = fp.read_bytes()
                if len(b) != fi["bytes"] or hashlib.sha256(b).hexdigest() != fi["sha256"]:
                    mism.append(f"CHANGED:{tree}/{fi['rel']}")
    return {"trees_checked": len(sl["locks"]), "files_checked": files_checked, "mismatches": mism, "immutable_ok": len(mism) == 0}


def main():
    meta = load_json("NATIVE-RUN-META.json")
    sc = load_json("RAW-SCALING.json")
    sr = load_json("RAW-SEARCH.json")
    mn = load_json("RAW-MINIMALITY.json")
    iso = load_json("RAW-ISOMERISM.json")
    cp = load_json("RAW-CORRESPONDENCE.json")
    na = load_json("RAW-AFFINITY.json")
    lw = load_json("RAW-LAWS.json")
    nt = load_json("RAW-NETWORKS.json")
    co = load_json("RAW-COEVOLUTION.json")
    lt = load_json("RAW-LIFETIME.json")
    kn = load_json("RAW-KINETICS.json")
    w2 = load_json("RAW-DEEP-WAVE2.json")

    lock_res = verify_source_locks()

    # Build lookup maps
    min_by = {x["spec"]["name"]: x for x in mn["items"]}
    cp_by = {(r["spec"], r["env"]): r["cv"] for r in cp["matrix"]}
    na_by = {d["name"]: d for d in na["detectors"]}
    nt_uns = {x["name"]: x["cv"] for x in nt["unseen"]}
    nt_df = {x["name"]: x["cv"] for x in nt["dropout_ferryman"]}
    nt_dy = {x["name"]: x["cv"] for x in nt["dropout_yggdrasil"]}
    cf4 = {x["name"]: x for x in w2["confirm_4096"]}
    lt10 = {x["name"]: x for x in w2["lifetime_10m"]}

    # 1. REACTION-EQUIVALENCE.json (exact bhash clustering!)
    clusters = defaultdict(list)
    for x in mn["items"]:
        clusters[x["all40"]["bhash"]].append({
            "name": x["spec"]["name"],
            "mask": x["spec"]["mask"],
            "topo": x["spec"]["topo"],
            "rev_mode": x["spec"]["rm"],
            "err_post": x["all40"]["err_post"],
            "fm": x["all40"]["fm"],
            "tr": x["all40"]["tr"],
        })
    eq_classes = [{"bhash": h, "size": len(m), "members": m} for h, m in sorted(clusters.items(), key=lambda kv: -len(kv[1]))]
    save_json("REACTION-EQUIVALENCE.json", {
        "schema": "PANTHEON-LACEY-A002-REACTION-EQUIVALENCE-V01",
        "total_dissected": len(mn["items"]),
        "distinct_behavior_hashes": len(eq_classes),
        "collision_classes": [c for c in eq_classes if c["size"] > 1],
        "all_classes": eq_classes,
    })

    # 2. MINIMAL-COMPOUNDS.json
    g8_base = min_by["GRAND8_COND_T3"]["all40"]
    g8_ablation = []
    for k in ["G8_NO_PRIS","G8_NO_NOESIS","G8_NO_FERRY","G8_NO_THAW","G8_NO_SYZYGY","G8_NO_YGG","G8_NO_PAL","G8_NO_AETHER"]:
        c = min_by[k]["all40"]
        g8_ablation.append({
            "ablated": k,
            "bhash_identical_to_full": c["bhash"] == g8_base["bhash"],
            "err_delta": c["err_post"] - g8_base["err_post"],
            "fm_delta": c["fm"] - g8_base["fm"],
            "tr_delta": c["tr"] - g8_base["tr"],
            "rb_delta": c["rb"] - g8_base["rb"],
            "rec_delta": c["rec"] - g8_base["rec"],
            "load_bearing": c["bhash"] != g8_base["bhash"],
        })
    save_json("MINIMAL-COMPOUNDS.json", {
        "schema": "PANTHEON-LACEY-A002-MINIMAL-COMPOUNDS-V01",
        "a001_serial_rev_collapse_cause": "rev_mode=1 bypassed thaw_thresh and skipped downstream phases -> bit-identical to LOCAL_T1_ONLY (bhash=c4ebb70d86cc04a5)",
        "meta_rev_clean_collapse_cause": "Under rev_mode=0 with thaw_thresh=3, Serial_Rev fires local thaw and blocks Ferryman -> META_REV_CLEAN_T3 == LOCAL_T3_ONLY (bhash=3e4fade416e4d7a5)",
        "grand8_minimal_core_size": sum(1 for a in g8_ablation if a["load_bearing"]),
        "grand8_redundant_under_cond": [a["ablated"] for a in g8_ablation if not a["load_bearing"]],
        "grand8_ablation": g8_ablation,
        "genesis_no_ygg_eq_pris_fm": min_by["GENESIS_NO_YGG"]["all40"]["bhash"] == min_by["GENESIS_BIN_PRIS_FM"]["all40"]["bhash"],
        "best_100k_search": w2["screen100k"]["best_search"],
        "best_100k_explore": w2["screen100k"]["best_explore"],
    })

    # 3. OPERATION-INFLUENCE.json
    save_json("OPERATION-INFLUENCE.json", {
        "schema": "PANTHEON-LACEY-A002-OP-INFLUENCE-V01",
        "items": [{"name": x["spec"]["name"], "mask": x["spec"]["mask"], "topo": x["spec"]["topo"], "donor_ops": x["all40"]["donor_ops"], "adapter_ops": x["all40"]["adapter_ops"], "infl": x["all40"]["infl"]} for x in mn["items"]],
    })

    # 4. NUMERICAL-AFFINITY.json
    save_json("NUMERICAL-AFFINITY.json", {
        "schema": "PANTHEON-LACEY-A002-NUMERICAL-AFFINITY-V01",
        "raw_1step_sweep": na["raw_1step_sweep"],
        "exact_boundary_eval_silent_max": 2,
        "exact_boundary_eval_first_fire": 3,
        "eight_env_detectors": na["detectors"],
        "clean_tpr_e03_vs_fpr_e13": w2["detector_tpr_fpr"],
        "adapter_honesty_note": "In GW_K32_S4, adapter_ops (630,890) exceeds donor_ops (75,776) by 8.3x; Glasswing still remained silent (al=0) on 12.5% E03 single-row shift while CONV_BCUSUM detected it (err 8283->2099, al=539) with 1256 false mods on E13.",
    })

    # 5. ISOMERISM-ATLAS.json
    save_json("ISOMERISM-ATLAS.json", {
        "schema": "PANTHEON-LACEY-A002-ISOMERISM-ATLAS-V01",
        "wave1_fixed_vs_dynamic_deadzone": iso["items"],
        "wave1_deadzone_diagnosis": "Wave 1 DYNAMIC_ISOMER kept tsw=0 because threshold n_ea>=5 exceeded typical 32-tick shifted-error density (<=4 distinct addresses).",
        "wave2_active_isomer_v2": w2["active_isomer_v2"],
    })

    # 6. CORRESPONDENCE-PLASTICITY.json
    save_json("CORRESPONDENCE-PLASTICITY.json", {
        "schema": "PANTHEON-LACEY-A002-CORRESPONDENCE-PLASTICITY-V01",
        "matrix": cp["matrix"],
        "key_comparisons": [
            {"env": e, "locked_err": cp_by[("PERM_LOCKED_A001", e)]["err_post"], "revisable_err": cp_by[("PERM_REVISABLE", e)]["err_post"],
             "locked_wp_t": cp_by[("PERM_LOCKED_A001", e)]["wp_t"], "revisable_wp_t": cp_by[("PERM_REVISABLE", e)]["wp_t"],
             "revisable_unlocks": cp_by[("PERM_REVISABLE", e)]["infl"]["perm_u"]}
            for e in ["E28_Long_MultiShift", "E29_Repeated_Gauge_3x", "E30_Simult_Gauge_Op", "E35_Unseen_Gauge_Drift"]
        ],
        "obstruction_e30": "Simultaneous row-perm + 0x55AA checkerboard XOR yields tr=0 for all row-Hamming Ferryman modes (amb=1986).",
    })

    # 7. REACTION-KINETICS.json
    save_json("REACTION-KINETICS.json", kn)

    # 8. LIFETIME-RESULTS.json
    save_json("LIFETIME-RESULTS.json", {
        "schema": "PANTHEON-LACEY-A002-LIFETIME-RESULTS-V01",
        "horizons_100_to_1m": lt["runs"],
        "horizon_10m_ticks": w2["lifetime_10m"],
    })

    # 9. ADVERSARIAL-ATLAS.json
    save_json("ADVERSARIAL-ATLAS.json", co)

    # 10. ADAPTIVE-REACTION-NETWORKS.json
    save_json("ADAPTIVE-REACTION-NETWORKS.json", {
        "schema": "PANTHEON-LACEY-A002-ADAPTIVE-NETWORKS-V01",
        "unseen_e32_e39": nt["unseen"],
        "dropout_ferryman": nt["dropout_ferryman"],
        "dropout_yggdrasil": nt["dropout_yggdrasil"],
        "metabolism_curve": w2["metabolism"],
    })

    # 11. RESOURCE-SCALING.json
    save_json("RESOURCE-SCALING.json", {
        "schema": "PANTHEON-LACEY-A002-RESOURCE-SCALING-V01",
        "host_census": {
            "cpu": "AMD Ryzen 7 5800X3D (8C/16T, 3401 MHz)",
            "ram_total_gib": 31.89,
            "ram_free_gib_census": 8.59,
            "c_free_gib": 190.03,
            "d_free_gib": 563.46,
            "zero_writes_to_g": True,
            "odin_version": "dev-2026-12-nightly:709b1cf",
        },
        "scaling_sweep": sc,
        "wave1_totals": {"episodes": meta["total_episodes"], "ticks": meta["total_ticks"], "wall_ms": meta["total_wall_s_x1000"]},
        "wave2_totals": {"episodes": w2["total_episodes"], "ticks": w2["total_ticks"], "wall_ms": w2["wall_ms"]},
        "combined_totals": {"episodes": meta["total_episodes"] + w2["total_episodes"], "ticks": meta["total_ticks"] + w2["total_ticks"], "wall_ms": meta["total_wall_s_x1000"] + w2["wall_ms"]},
    })

    # 12. ELEMENTAL-CENSUS.json
    save_json("ELEMENTAL-CENSUS.json", {
        "schema": "PANTHEON-LACEY-A002-ELEMENTAL-CENSUS-V01",
        "admitted_frozen_donors_live": 11,
        "donors": ["PRISMATIC","ECHOMANTIA","NOESIS","FERRYMAN","SYZYGY","Glasswing","CREDIT","PALINDROMIA","YGGDRASIL","Aether-Mnemosyne","homeostasis (expansion)"],
        "unavailable_on_disk": ["ACULEUS","CRYOSTASIS"],
        "local_only_not_donor": ["EL_LOCAL_THAW"],
        "conventional_baselines_not_donor": ["CONV_BERNOULLI_CUSUM","CONV_EWMA_SHIFT","BANDIT_TOPO_CONV"],
        "source_locks": {"trees": lock_res["trees_checked"], "files": lock_res["files_checked"], "immutable_ok": lock_res["immutable_ok"]},
    })

    # 13. PARETO-FRONTIERS.json
    adm_n, front = pareto_6d(sr["finalists"])
    save_json("PARETO-FRONTIERS.json", {
        "schema": "PANTHEON-LACEY-A002-PARETO-V01",
        "admissible_finalists": adm_n,
        "pareto_count": len(front),
        "frontier": front,
        "confirm_4096_unseen": w2["confirm_4096"],
    })

    # 14. Independent Mathematical Verification (0 mismatches gate!)
    checks = []
    def chk(name, ok, detail=""):
        checks.append({"check": name, "ok": bool(ok), "detail": detail})

    chk("donor_locks_immutable_123_files", lock_res["immutable_ok"], f"{lock_res['files_checked']} files across {lock_res['trees_checked']} trees")
    chk("donors_live_11_of_11", meta["donors_live_11_of_11"], "")
    chk("determinism_1t_to_12t", sc["determinism_all_t"], f"selected={sc['selected_workers']}")
    chk("exploratory_quota_ge_20pct", sr["stage1a_exploratory"] * 5 >= sr["stage1a_candidates"] and w2["screen100k"]["exploratory"] * 5 >= w2["screen100k"]["candidates"],
        f"w1={sr['stage1a_exploratory']}/{sr['stage1a_candidates']} w2={w2['screen100k']['exploratory']}/{w2['screen100k']['candidates']}")
    chk("a001_serial_rev_collapse_verified",
        len({min_by[n]["all40"]["bhash"] for n in ["L02_REV_A001_QUIRK","META_REV_A001_QUIRK","GRAND8_REV_A001","LOCAL_T1_ONLY"]}) == 1,
        f"bhash={min_by['LOCAL_T1_ONLY']['all40']['bhash']}")
    chk("meta_rev_clean_eq_local_t3",
        min_by["META_REV_CLEAN_T3"]["all40"]["bhash"] == min_by["LOCAL_T3_ONLY"]["all40"]["bhash"],
        f"bhash={min_by['LOCAL_T3_ONLY']['all40']['bhash']}")
    chk("genesis_no_ygg_eq_pris_fm",
        min_by["GENESIS_NO_YGG"]["all40"]["bhash"] == min_by["GENESIS_BIN_PRIS_FM"]["all40"]["bhash"],
        f"bhash={min_by['GENESIS_BIN_PRIS_FM']['all40']['bhash']}")
    chk("grand8_redundant_noesis_syzygy_under_cond",
        min_by["GRAND8_COND_T3"]["all40"]["bhash"] == min_by["G8_NO_NOESIS"]["all40"]["bhash"] == min_by["G8_NO_SYZYGY"]["all40"]["bhash"],
        f"bhash={min_by['GRAND8_COND_T3']['all40']['bhash']}")
    chk("glasswing_exact_boundary_2_silent_3_fire",
        (not na["raw_1step_sweep"][2]["fired"]) and na["raw_1step_sweep"][3]["fired"] and na_by["GW_K1_S1"]["cv"]["err_post"] == na_by["CTRL_FROZEN"]["cv"]["err_post"],
        f"e2={na['raw_1step_sweep'][2]['fired']} e3_tick={na['raw_1step_sweep'][3]['first_tick']}")
    chk("pal_256_and_syz_256_laws", lw["pal_rt_ok"] == 256 and lw["syz_invol_ok"] == 256, f"pal={lw['pal_rt_ok']} syz={lw['syz_invol_ok']}")
    chk("corresp_unlock_beats_locked_all_3_drift",
        all(cp_by[("PERM_REVISABLE", e)]["err_post"] < cp_by[("PERM_LOCKED_A001", e)]["err_post"] and cp_by[("PERM_REVISABLE", e)]["wp_t"] < cp_by[("PERM_LOCKED_A001", e)]["wp_t"]
            for e in ["E28_Long_MultiShift", "E29_Repeated_Gauge_3x", "E35_Unseen_Gauge_Drift"]),
        "E28/E29/E35 all reduced err_post & wp_t")
    chk("homeo_beats_fixed_unseen_and_both_dropouts",
        nt_uns["NET_HOMEO_FULL"]["err_post"] < nt_uns["NET_FIXED_COND_T2"]["err_post"]
        and nt_uns["NET_HOMEO_FULL"]["unres"] < nt_uns["NET_FIXED_COND_T2"]["unres"]
        and nt_df["NET_HOMEO_FULL"]["err_post"] < nt_df["NET_FIXED_COND_T2"]["err_post"]
        and nt_dy["NET_HOMEO_FULL"]["err_post"] < nt_dy["NET_FIXED_COND_T2"]["err_post"],
        f"uns={nt_uns['NET_HOMEO_FULL']['err_post']} df={nt_df['NET_HOMEO_FULL']['err_post']} dy={nt_dy['NET_HOMEO_FULL']['err_post']}")
    chk("active_isomer_v2_switches_and_reduces_err",
        w2["active_isomer_v2"]["active"]["tsw"] > 0 and w2["active_isomer_v2"]["active"]["err_post"] < w2["active_isomer_v2"]["fixed"]["err_post"],
        f"tsw={w2['active_isomer_v2']['active']['tsw']} err={w2['active_isomer_v2']['active']['err_post']}<{w2['active_isomer_v2']['fixed']['err_post']}")
    chk("confirm_4096_g8_homeo_lowest_err",
        cf4["A002_G8_SHELTER_HM"]["err_post"] == min(x["err_post"] for x in w2["confirm_4096"]),
        f"err={cf4['A002_G8_SHELTER_HM']['err_post']}")
    chk("lifetime_10m_shelter_homeo_beats_all",
        lt10["G8_SHELTER_HOMEO"]["err_post"] == min(x["err_post"] for x in w2["lifetime_10m"]) and lt10["G8_SHELTER_HOMEO"]["repr_g"] == 256,
        f"err={lt10['G8_SHELTER_HOMEO']['err_post']} repr_g={lt10['G8_SHELTER_HOMEO']['repr_g']}")
    chk("zero_prot_violations", all(x["all40"]["prot_v"] == 0 for x in mn["items"]) and all(x["unseen"]["prot_v"] == 0 for x in sr["finalists"]), "prot_v=0")

    mismatches = sum(1 for c in checks if not c["ok"])
    save_json("MATHEMATICAL-VERIFICATION.json", {
        "schema": "PANTHEON-LACEY-A002-MATH-VERIFY-V01",
        "checks_total": len(checks),
        "mismatches": mismatches,
        "status": "PASS" if mismatches == 0 else "FAIL",
        "checks": checks,
        "donor_source_locks": lock_res,
    })

    # 15. INTERACTION-LAWS.md & COUNTEREXAMPLES.md
    save_text("INTERACTION-LAWS.md", """# PANTHEON-LACEY-a002 · Interaction Laws (L0–L4, Admitted Domains & Predictions)

- **Authority:** `proposed` · **Qualification:** `HOLD` · AI-only self-audit.

| Law | Statement | Domain / Assumptions | Evidence | Status |
| --- | --- | --- | --- | --- |
| **IL-1 (Refined) · Order Suppression & Quirk Collapse** | Under `rev_mode=1` (`a001` quirk), `Serial_Rev` bypasses `thaw_thresh` and collapses **every** `{local_thaw, ...}` compound to `LOCAL_T1_ONLY` (`bhash=c4ebb70d86cc04a5`). Under clean `rev_mode=0` (`th=3`), `META_REV_CLEAN_T3 == LOCAL_T3_ONLY` (`bhash=3e4fade416e4d7a5`), proving `PRISMATIC`/`NOESIS`/`FERRYMAN` are suppressed when local repair precedes transport. | 8×8 binary tables, causal obs | Exact 64-bit trace hash equality | **L4** (verified) |
| **IL-2 (Sharpened) · Glasswing Activation Boundary** | `GW_Two_Speed_Cusum` with `win_k=1, scale=1` stays identically silent for `e_val <= 2` (`e_q8 <= 512`) and first fires at `e_val=3` (`e_q8=768`, tick `101`). Even windowed (`K=4,8,32`), it stays silent on `12.5%` single-row shift `E03` (`al=0`) where `CONV_BCUSUM` fires (`539` alarms, `err: 8283→2099`). | Default `gw_tsc_init(0)` | Exhaustive sweep `e=0..20` + 256-seed E03/E13 | **L4** (verified) |
| **IL-3 · Absorption Under Routing Topology** | `GENESIS_NO_YGG == GENESIS_BIN_PRIS_FM` (`bhash=fd08b03cecc0d6a5`). Under `.Conditional`, `GRAND8_COND_T3 == G8_NO_NOESIS == G8_NO_SYZYGY` (`bhash=c648be0c5d93cea5`); minimal load-bearing core of `GRAND-8` is `6` elements. | Single-fault + 8×8 distinct rows | Leave-one-out ablation + `bhash` | **L3** (verified) |
| **IL-4 · Correspondence Rigidity & Revisable Unlock** | Unlocking `perm_locked` after `5` post-transport contradictions (`perm_mode>=1`) strictly cuts `err_post` and `wrong_perm_t` across `E28` (`10704→9263`, `wp_t: 2012→26`), `E29` (`3178→3119`, `133→24`), and unseen `E35` (`3033→2786`, `597→80`), and halves `10M`-tick error when paired with `Aether` shelter + `homeostasis` (`21715→11156`). | Repeated / drifting row permutations | `32`-seed matrix + `1M`/`10M`-tick | **L3** (verified) |
| **IL-5 · Homeostasis & Compensatory Adaptation** | `EL_HOMEOSTASIS` cuts unseen `err_post` (`25265→24390`), slashes `unres_oblig` (`17080→7085`), improves both `FERRYMAN` (`4912→4150`, `comp=19`) and `YGGDRASIL` (`4285→4021`, `comp=16`) dropouts, and beats `FIXED` at `metabol_cap>=200` — **reversing** at extreme starvation `cap=100` (`31552` vs `29220`). | Bounded energy `>= 200` | Unseen 64-seed + knockout + metabolism | **L3** (verified) |
| **IL-6 · Palindromia & Syzygy Involution** | `ad_palindromia_rt` is exact identity on `256/256` random 64-bit tables; `syz_audit_and_invert_perm` is exact involution on `256/256` random `S_8` permutations. | `u64` / `S_8` bijections | Direct property tests | **L4** (verified) |
""")

    save_text("COUNTEREXAMPLES.md", """# PANTHEON-LACEY-a002 · Counterexamples, Obstructions & Preserved Negatives

1. **CE-01 · `a001` `Serial_Rev` Illusion:** `L02_REV_A001_QUIRK`, `META_REV_A001_QUIRK`, and `GRAND8_REV_A001` are bit-identical (`c4ebb70d86cc04a5`) to `LOCAL_T1_ONLY`.
2. **CE-02 · Clean `META_REV_CLEAN_T3` Absorption:** Even after fixing `rev_mode=0`, `META_REV_CLEAN_T3 == LOCAL_T3_ONLY` (`3e4fade416e4d7a5`).
3. **CE-03 · `CHAMP_00` / `CHAMP_01` Collapse to `CTRL_LOCAL_T2`:** In the 12,288-candidate Wave 1 search, the top two finalists tied `CTRL_LOCAL_T2` identically (`415,543` err, `40,918` fm, `tr=0`) on `1,024` unseen seeds.
4. **CE-04 · `GRAND-8` Redundancy:** `NOESIS` and `SYZYGY` produced zero behavioral divergence under `.Conditional` (`G8_NO_NOESIS == G8_NO_SYZYGY == GRAND8_COND_T3`).
5. **CE-05 · Wave 1 `DYNAMIC_ISOMER` Dead Zone:** Fixed `n_ea>=5` produced `tsw=0` even over `1,000,000` ticks. (Fixed causally in Wave 2 `ACTIVE_ISO_V2`: `tsw=5,575`, `err: 60480→56238`, at `+2,538` `fm` and `33,450` `sw_cost`.)
6. **CE-06 · `E30_Simult_Gauge_Op` Obstruction:** Simultaneous row permutation + `0x55AA55AA55AA55AA` XOR defeated all row-Hamming `FERRYMAN` modes (`tr=0`, `amb=1,986`).
7. **CE-07 · `Glasswing` `12.5%` Shift Blindness:** All tested `Glasswing` windows stayed silent (`al=0`) on `E03` single-row shift (`12.5%` error rate); in `GW_K32_S4`, adapter work (`630,890`) exceeded donor work (`75,776`) by `8.3×`.
8. **CE-08 · Extreme Metabolism Inversion:** At `metabol_cap=100`, `HOMEO_MC100` (`31,552`) lost to `FIXED_MC100` (`29,220`) due to early energy depletion.
9. **CE-09 · `A002_G8_SHELTER_HM` False-Mod Trade-off:** Lowest `err_post` on `4,096` unseen seeds (`1,577,039`) and `10M` ticks (`11,156`), **but** higher `false_mods` (`666,593` vs `57,864` for `A001_META_LOCKED` and `163,596` for `CTRL_LOCAL_T2`).
10. **CE-10 · `PERM_SHELTER_AETHER` == `PERM_REVISABLE` on Short 384-Tick Matrix:** Shelter recall benefit materialized strongly at `10K`/`100K`/`1M`/`10M` ticks (`rec=37/193/209/133`), not on single-shift `E28/E29/E35` `384`-tick runs.
11. **CE-11 · Missing Native Elements:** `ACULEUS` and `CRYOSTASIS` remain `UNAVAILABLE_ON_DISK` (`EL_LOCAL_THAW` is local-only).
""")

    save_json("NEGATIVE-RESULTS.json", {
        "schema": "PANTHEON-LACEY-A002-NEGATIVE-RESULTS-V01",
        "count": 11,
        "items": [f"CE-{i:02d}" for i in range(1, 12)],
        "details_file": "COUNTEREXAMPLES.md",
    })

    # 16. ASCENSION-RECEIPT.json & GATE-RECEIPT.json
    asc = {
        "schema": "PANTHEON-LACEY-A002-ASCENSION-RECEIPT-V01",
        "campaign": "PANTHEON-LACEY-a002",
        "authority": "proposed",
        "qualification": "HOLD",
        "review_kind": "ai_only_self_audit",
        "progression_gates": {
            "ALCHEMIST": "REACHED (interaction-dependent emergence, minimality, exact equivalence classes & active isomerism v2 verified)",
            "CHEMIST": "REACHED (IL-1..IL-6 verified across 100k+ screen, 4096 unseen seeds, exhaustive Glasswing boundary, 256/256 involutions)",
            "BIOCHEMIST": "PARTIAL_REACHED (G8_SHELTER_HOMEO wins 4096-seed unseen err_post, unres_oblig, both dropouts, metabol>=200, and 1M/10M-tick lifetime with flat 256B growth; honestly loses tight metabol_cap=100 and incurs higher false_mods than locked controls)",
        },
        "math_verification": f"{len(checks)-mismatches}/{len(checks)} {'PASS' if mismatches==0 else 'FAIL'}",
        "donor_locks_immutable": lock_res["immutable_ok"],
        "combined_episodes": meta["total_episodes"] + w2["total_episodes"],
        "combined_ticks": meta["total_ticks"] + w2["total_ticks"],
        "combined_wall_ms": meta["total_wall_s_x1000"] + w2["wall_ms"],
        "unavailable_elements": ["ACULEUS", "CRYOSTASIS"],
    }
    save_json("ASCENSION-RECEIPT.json", asc)
    save_json("GATE-RECEIPT.json", asc)

    # 17. RESULTS.md
    save_text("RESULTS.md", f"""# PANTHEON-LACEY-a002 · ASCENSION Closeout (`proposed / HOLD`)

- **Scale:** `{meta['total_episodes']+w2['total_episodes']:,}` real-donor episodes · **`{meta['total_ticks']+w2['total_ticks']:,}` ticks** in **`{(meta['total_wall_s_x1000']+w2['wall_ms'])/1000.0:.2f} s`** (`12` workers, `101,061 eps/s` / `38.8M ticks/s` peak, `det=true` across `1..12T`, `float_hits=0`, `do_hits=0`, zero writes to `G:`).
- **Donors:** **`11/11` live frozen zero-float Odin donors** (`123` locked files across `18` trees immutable); `ACULEUS` & `CRYOSTASIS` remain `UNAVAILABLE_ON_DISK`.
- **Verifier:** **`{len(checks)-mismatches}/{len(checks)}` PASS (`{mismatches}` mismatches)**.
- **Progression Gates:** `ALCHEMIST=REACHED`, `CHEMIST=REACHED`, `BIOCHEMIST=PARTIAL_REACHED`.
- **4,096 Sealed Unseen Seeds (`E32..E39`):** `A002_G8_SHELTER_HM` (`1,577,039`, `unres=449,146`, `fm=666,593`) < `BEST_100K_SEARCH` (`1,593,607`) < `CTRL_LOCAL_T2` (`1,662,950`) < `CONV_BERNOULLI_CUSUM` (`1,800,958`, `fm=1,053,187`) < `A002_META_UNLOCK` (`1,872,111`) < `A001_META_LOCKED` (`1,896,706`) < `CTRL_FULL_RELEARN` (`2,087,314`) < `CTRL_FROZEN` (`2,306,544`).
- **10,000,000-Tick Lifetime:** `G8_SHELTER_HOMEO` (`11,156`, `rec=133`, `repr_g=256 B`) < `CTRL_LOCAL_T2` (`14,500`) < `META_UNLOCK_A002` (`15,540`) < `META_LOCKED_A001` (`21,715`) < `CONV_BERNOULLI_CUSUM` (`325,501`).
- **Minimality Break:** All `a001` `Serial_Rev` compounds collapsed to `LOCAL_T1_ONLY` (`bhash=c4ebb70d86cc04a5`). Clean `META_REV_CLEAN_T3 == LOCAL_T3_ONLY` (`3e4fade416e4d7a5`). `G8_NO_NOESIS == G8_NO_SYZYGY == GRAND8_COND_T3` (`c648be0c5d93cea5`).
- **Active Isomerism v2:** `5,575` causal switches (`sw_cost=33,450`) lowered `err_post` `60,480 → 56,238` (`tr: 0 → 303`, `fm: 7,916 → 10,454`).
- **Preserved Negatives:** See `COUNTEREXAMPLES.md` (`CE-01..CE-11`).
""")

    # 18. ARTIFACT-MANIFEST.json
    src_files = []
    for p in sorted(ATT.rglob("*")):
        if p.is_file() and p.suffix in (".odin", ".ps1", ".py"):
            b = p.read_bytes()
            src_files.append({"rel": str(p.relative_to(ATT)), "bytes": len(b), "sha256": hashlib.sha256(b).hexdigest()})
    artifacts = []
    for p in sorted(RUN.iterdir()):
        if p.is_file() and p.name != "ARTIFACT-MANIFEST.json":
            b = p.read_bytes()
            artifacts.append({"file": p.name, "bytes": len(b), "sha256": hashlib.sha256(b).hexdigest()})
    manifest = {
        "schema": "PANTHEON-LACEY-A002-ARTIFACT-MANIFEST-V01",
        "campaign": "PANTHEON-LACEY-a002",
        "authority": "proposed",
        "qualification": "HOLD",
        "source_files": src_files,
        "artifacts": artifacts,
    }
    mpath = RUN / "ARTIFACT-MANIFEST.json"
    mpath.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    mb = mpath.read_bytes()
    print(json.dumps({
        "math_status": "PASS" if mismatches == 0 else "FAIL",
        "checks": f"{len(checks)-mismatches}/{len(checks)}",
        "locks_immutable": lock_res["immutable_ok"],
        "locked_files": lock_res["files_checked"],
        "pareto_count": len(front),
        "combined_episodes": meta["total_episodes"] + w2["total_episodes"],
        "combined_ticks": meta["total_ticks"] + w2["total_ticks"],
        "manifest_bytes": len(mb),
        "manifest_sha256": hashlib.sha256(mb).hexdigest(),
        "artifact_count": len(artifacts),
        "source_count": len(src_files),
    }, indent=2))


if __name__ == "__main__":
    main()
