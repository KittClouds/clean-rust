"""Independent Python 3 stdlib oracle for CHRONO-VAULT-A001."""
import json, sys
from pathlib import Path

def main():
    raw_path = Path(sys.argv[1])
    out_path = Path(sys.argv[2])
    d = json.loads(raw_path.read_text(encoding="utf-8"))
    checks = []
    failed = []

    def check(name, ok, detail=""):
        checks.append({"check": name, "ok": bool(ok), "detail": detail})
        if not ok:
            failed.append(name)

    # 1. Palindromia FEISTEL2X2 H=16 Tier-2: 100% up to radius 40, 0 miscorr inside radius!
    t2 = {r["flips"]: r for r in d["pal_feistel16_t2"]}
    check("pal_feistel16_radius40_exact",
          all(t2[f]["repaired"] == 32 and t2[f]["miscorr"] == 0 for f in (8, 16, 24, 32, 40)),
          f"f40={t2[40]['repaired']}/32 f44={t2[44]['repaired']}/32 mc44={t2[44]['miscorr']}")

    # 2. Multi-Palindromia 3-rule consensus heals 100% single-bank strikes up to 64 flips!
    pm = d["pal_multi_3rule"]
    check("pal_multi_3rule_heals_64flips",
          all(r["tri_heal"] == 64 and r["tri_mis"] == 0 for r in pm),
          f"f64_tri_heal={pm[-1]['tri_heal']}/64")

    # 3. ANAMNESIS-KODI dyn_codebook: 0 rev errors, 100% inside radius, 5-qubit 15/15 single faults!
    ak = d["anamnesis_kodi_ca"]
    check("ak_dyn_codebook_rev_and_radius",
          all(r["rev_err"] == 0 and r["rad_ok"] == 64 and r["rad_mc"] == 0 for r in ak if r["radius"] > 0),
          f"s16_dmin={ak[4]['d_min']} s16_rad={ak[4]['radius']} s16_past_mc={ak[4]['past_mc']}")
    c5 = d["anamnesis_code5"]
    check("ak_code5_15_single_90_double_limit",
          c5["single_ok"] == 15 and c5["single_tot"] == 15 and c5["double_tot"] == 90 and c5["double_ok"] == 0,
          f"1f={c5['single_ok']}/15 2f_ok={c5['double_ok']}/90 fooled={c5['double_fooled']}/90")

    # 4. ENTROPIA DFS protects all 8 octants under collective noise!
    dfs = d["entropia_dfs"]
    check("entropia_dfs_collective_8of8",
          dfs["collective_ok"] == 8 and dfs["unencoded_ok"] < 8 and dfs["independent_ok"] < 8,
          f"coll={dfs['collective_ok']}/8 unenc={dfs['unencoded_ok']}/8 ind={dfs['independent_ok']}/8")

    # 5. TUBULINA-V2 2 B/tick: 100% on 1..16 flips, 100% honest refusal on 2 same-tick, 0 silent wrong!
    tub = d["tubulina_v2"]
    check("tubulina_v2_rewind_and_refusal",
          all(r["ok"] == 64 and r["silent_wrong"] == 0 for r in tub[:6]) and
          tub[6]["refused"] == 64 and tub[6]["silent_wrong"] == 0,
          f"f16={tub[5]['ok']}/64 adv_same_ref={tub[6]['refused']}/64")

    # 6. IRON-CLAD VAULT: 100% healed & auth up to 40 flips, 0 silent_wrong across ALL 256 trials, 32/32 swaps caught!
    iv = d["iron_vault"]
    iv_sw = d["iron_vault_swap"]
    check("iron_vault_zero_silent_wrong_and_swaps",
          all(r["ok"] == 32 for r in iv[:6]) and
          all(r["silent_wrong"] == 0 for r in iv) and
          iv_sw["caught"] == iv_sw["tot"],
          f"f40={iv[5]['ok']}/32 f48={iv[6]['ok']}/32 f64={iv[7]['ok']}/32 sw={iv_sw['caught']}/{iv_sw['tot']}")

    # 7. HEPHAESTUS RTX 3080 Vulkan GPU: 0 val errors, 0 leaks, 0 CPU/GPU mismatches, 100% clean round-trip!
    gpu = d["hephaestus_gpu"]
    check("hephaestus_gpu_bit_exact_zero_leaks",
          gpu["gpu_ok"] and gpu["val_errors"] == 0 and gpu["live_leaks"] == 0 and
          all(r["clean_exact"] == r["pop"] and r["cpu_gpu_mm"] == 0 and r["corrupt_det"] == r["pop"] for r in gpu["rows"]),
          f"rows={len(gpu['rows'])} h64_det={gpu['rows'][-1]['corrupt_det']}/{gpu['rows'][-1]['pop']} val={gpu['val_errors']} leaks={gpu['live_leaks']}")

    res = {"oracle_ok": len(failed) == 0, "passed": len(checks) - len(failed), "total": len(checks), "failed": failed, "checks": checks}
    out_path.write_text(json.dumps(res, indent=2), encoding="utf-8")
    print(f"CV_ORACLE_OK={res['oracle_ok']} passed={res['passed']}/{res['total']} failed={failed}")
    if failed:
        for c in checks:
            if not c["ok"]: print("  FAIL:", c)
        sys.exit(1)

if __name__ == "__main__":
    main()
