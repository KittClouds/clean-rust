"""Read-only printer summarizing all Fusion I JSON receipts for report authoring and verification."""
import json
from pathlib import Path

ART = Path(__file__).resolve().parent.parent / "artifacts"


def dump_stream1():
    p = ART / "stream1_warped_query_results.json"
    if not p.exists():
        print("stream1 pending")
        return
    data = json.loads(p.read_text(encoding="utf-8"))
    for rep in data:
        print(f"\n=== STREAM I ({rep['model_id']}) ===")
        for r in rep["query_prep_bench"]:
            print(f"  prep {r['tier']:28s}: cold={r['cold_first_us']:.1f} warm={r['warm_mean_us']:.2f} (p95={r['warm_p95_us']:.2f}) err={r['q_unit_rel_err_vs_dense']:.2e}")
        sc = rep["h0_scale_sidecar_stats"]
        print(f"  sidecar(N={sc['corpus_n']}): build={sc['build_ms']:.2f}ms fp32={sc['fp32_bytes']}B fp16={sc['fp16_bytes']}B fp16_max_err={sc['fp16_max_rel_err_vs_fp32']:.2e} fp16_p95_err={sc['fp16_p95_rel_err_vs_fp32']:.2e} r32_err={sc['rank32_max_rel_err_vs_exact']:.2e}")
        print("  h0_scale_fused_latency:")
        for row in rep["h0_scale_fused_latency"]:
            print(f"    {row['policy']:34s} {row['woodbury_tier']:10s} L={row['depth_l']:4d}: R@1={row['exact_oracle_r1']:.3f} R@10={row['exact_oracle_r10']:.3f} cold={row['cold_first_us']:.1f} warm={row['warm_mean_us']:.1f} p95={row['warm_p95_us']:.1f}")
        print("  task_arms (fresh_holdout / eval_entity / eval_campaign / eval_template / eval_natural):")
        by_arm = {}
        for t in rep["task_arms"]:
            by_arm.setdefault(t["arm_id"], {})[t["split"]] = t
        for aid, sdict in by_arm.items():
            line = " | ".join(
                f"{sp[:5]}:er={sdict[sp]['hit1_entity_role']:.3f}/r={sdict[sp]['stayed_root_rate']:.2f}/w={sdict[sp]['wrong_entity_rate']:.2f}/{sdict[sp]['mean_us']:.0f}us"
                for sp in ["eval_entity", "eval_campaign", "eval_template", "eval_natural", "fresh_holdout"]
            )
            print(f"    {aid:42s}: {line}")


def dump_stream2():
    p = ART / "stream2_adaptive_energy_results.json"
    if not p.exists():
        return
    d = json.loads(p.read_text(encoding="utf-8"))
    splits = ["train_dev", "eval_entity", "eval_campaign", "eval_template", "eval_joint", "eval_natural", "eval_final_reserved", "fresh_holdout"]
    for m, mdict in d["models"].items():
        print(f"\n=== STREAM II ({m}) params={mdict['dev_fitted_params']} ===")
        for metric_mode in ["raw", "w_metric"]:
            print(f"  atlas {metric_mode}:")
            for sp in splits:
                a = mdict["interval_atlas"][metric_mode][sp]
                print(f"    {sp:20s}: feas={a['feasible_rate']:.3f} empty={a['empty_rate']:.3f} nar={a['narrow_rate_lt1']:.3f} broad={a['broad_or_unbounded_rate_ge2']:.3f} med_k=[{a['median_kmin']},{a['median_finite_kmax']}] lo={a['lower_blocker_counts']} hi={a['upper_blocker_counts']}")
        print("  policies (w_metric):")
        for pname, spdict in mdict["policies"]["w_metric"].items():
            cells = [
                f"{sp[:5]}:{spdict[sp]['hit1_full']:.3f}(r{spdict[sp]['stayed_root_rate']:.2f},w{spdict[sp]['wrong_entity_rate']:.2f},ab{spdict[sp]['abstain_rate']:.2f})"
                for sp in ["train_dev", "eval_entity", "eval_campaign", "eval_template", "eval_final_reserved", "fresh_holdout"]
            ]
            print(f"    {pname:32s}: " + " | ".join(cells))


def dump_stream3_4():
    p = ART / "stream3_4_anchored_aperture_results.json"
    if not p.exists():
        print("stream3_4 pending")
        return
    for rep in json.loads(p.read_text(encoding="utf-8")):
        print(f"\n=== STREAM III & IV ({rep['model_id']}) skew_err={rep['jv_learned_skew_err']:.2e} max_ang_err={rep['closed_form_vs_3600angle_max_err']:.2e} par={rep['mean_q_par_norm']:.3f} perp={rep['mean_q_perp_norm']:.3f} ===")
        by_m = {}
        for t in rep["task_controls"]:
            by_m.setdefault(t["mechanism"], {})[t["split"]] = t
        for mech, sdict in by_m.items():
            line = " | ".join(
                f"{sp[:5]}:R5={sdict[sp]['recall5_multi_role_ex_root']:.3f}/H1ex={sdict[sp]['hit1_any_role_ex_root']:.3f}/H1fl={sdict[sp]['hit1_any_role_full_pool']:.3f}/sup={sdict[sp]['specific_sup_hit1_ex_root']:.3f}/wrE={sdict[sp]['wrong_entity_rate_ex_root']:.3f}"
                for sp in ["eval_entity", "eval_template", "fresh_holdout"]
            )
            print(f"  {mech:38s}: {line}")
        for e in rep["h0_scale_anchored_economics"]:
            print(f"  econ {e['policy_id']:42s} ({e['provider']}/{e['mode']}): R@10={e['recall10_vs_3proj_exact']:.3f} cert={e['cert_rate']:.3f} viol={e['soundness_violations']} slack={e['mean_bound_slack']:.4f} scans={e['mean_dir_scans']:.1f} refs={e['mean_unique_refined']:.1f} warm={e['mean_us']:.1f}us p95={e['p95_us']:.1f}us")


def dump_stream5():
    p = ART / "stream5_cooperation_results.json"
    if not p.exists():
        print("stream5 pending")
        return
    d = json.loads(p.read_text(encoding="utf-8"))
    print("\n=== STREAM V MULTISCALE ===")
    for r in d["multiscale_economics"]:
        print(f"  {r['model_id']:18s} {r['scale_name']:14s} N={r['corpus_n']:4d}: idx={r['index_bytes']}B sc={r['sidecar_fp16_bytes']}B ord={r['ordinary_tq4_warm_mean_us']:.1f}us warp(cold={r['warped_tq4_sidecar_cold_us']:.1f},warm={r['warped_tq4_sidecar_warm_mean_us']:.1f}) anchM4={r['anchored_m4_tq4_warm_mean_us']:.1f} exW={r['exhaustive_w_warm_mean_us']:.1f}")
    print("\n=== STREAM V SELECTOR TRACE ===")
    for s in d["selector_trace"]:
        print(f"  {s['model_id']:18s} {s['split']:16s} ({s['count']}): {s['counts_by_mechanism']}")
    print("\n=== STREAM V CROSS-PRODUCER RRF ===")
    for r in d["cross_producer_rrf"]:
        print(f"  {r['split']:15s} {r['method']:24s}: H1_er={r['hit1_entity_role']:.3f} H1_ex={r['hit1_exact']:.3f} H10={r['hit10_exact']:.3f} root={r['stayed_root_rate']:.3f} wrE={r['wrong_entity_rate']:.3f}")


if __name__ == "__main__":
    dump_stream1()
    dump_stream2()
    dump_stream3_4()
    dump_stream5()
