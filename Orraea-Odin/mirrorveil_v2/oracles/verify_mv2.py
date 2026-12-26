"""Independent Python 3 stdlib oracle for MIRRORVEIL-A002 (The Five Abyssal Reactions)."""
import json, sys
from pathlib import Path

def fwht_py(vec):
    a = list(vec)
    n = len(a)
    half = 1
    while half < n:
        for base in range(0, n, half << 1):
            for i in range(half):
                u = a[base + i]
                v = a[base + i + half]
                a[base + i] = u + v
                a[base + i + half] = u - v
        half <<= 1
    return a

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

    # 1. Source-level 0110(CP) causal proof: Walsh-space error << raw-space error, omega lifts 96->128!
    ca = d["causal_audit"]
    c0, c1 = ca["c0100"], ca["c0110"]
    check("audit_omega_lift_96_to_128",
          c0["omega_sum"] == 96 * 16 and c1["omega_sum"] == 128 * 16,
          f"0100={c0['omega_sum']/16:.1f} vs 0110={c1['omega_sum']/16:.1f}")
    check("audit_0110_walsh_law_is_real",
          c1["walsh_ae"] < c0["walsh_ae"] and c1["walsh_ae"] < ca["zero_walsh_ae"] and c1["raw_ae"] > ca["zero_raw_ae"],
          f"walsh_ae={c1['walsh_ae']}<zero({ca['zero_walsh_ae']}) raw_ae={c1['raw_ae']}>zero({ca['zero_raw_ae']})")

    # 2. R1 EPISTEMOGENESIS: distinguishes INSUFF_DATA (no growth), NOISE (refuse), and WALSH4 (grows!)
    epi = {(r["world"], r["arm"]): r for r in d["epistemogenesis"]}
    ins = epi[("W4_INSUFF_DATA", "EPI_DIAGNOSTIC")]
    check("epi_insuff_data_asks_no_grow",
          ins["asked_data"] == 16 and ins["grew"] == 0,
          f"asked={ins['asked_data']} grew={ins['grew']}")
    w1_data = epi[("W1_WALSH4", "EPI_DATA_ONLY")]
    w1_diag = epi[("W1_WALSH4", "EPI_DIAGNOSTIC")]
    check("epi_walsh4_diag_beats_data_only",
          w1_diag["un_ne_ok"] > w1_data["un_ne_ok"] and w1_diag["un_ae"] < w1_data["un_ae"],
          f"ok {w1_data['un_ne_ok']}->{w1_diag['un_ne_ok']} ae {w1_data['un_ae']}->{w1_diag['un_ae']}")
    noi = epi[("W5_PURE_NOISE", "EPI_DIAGNOSTIC")]
    check("epi_noise_refusal_no_growth",
          noi["noise_refuse"] == 16 and noi["grew"] == 0,
          f"refuse={noi['noise_refuse']} grew={noi['grew']} fake_births={noi['fake_births']}")

    # 3. R2 PARALLAX: disagreement-driven invertible view beats RAW_ONLY and MAJORITY_VOTE on WALSH4!
    par = {(r["world"], r["arm"]): r for r in d["parallax"]}
    pw_raw = par[("WALSH4", "PAR_RAW_ONLY")]
    pw_maj = par[("WALSH4", "PAR_MAJORITY_VOTE")]
    pw_dis = par[("WALSH4", "PAR_DISAGREEMENT_CAP")]
    check("parallax_disagree_beats_raw_and_vote_on_walsh4",
          pw_dis["un_ne_ok"] > pw_raw["un_ne_ok"] and pw_dis["un_ne_ok"] > pw_maj["un_ne_ok"],
          f"raw={pw_raw['un_ne_ok']} maj={pw_maj['un_ne_ok']} dis={pw_dis['un_ne_ok']}")
    check("parallax_lossy_rejected",
          pw_dis["lossy_rej"] == 16,
          f"lossy_rej={pw_dis['lossy_rej']}")

    # 4. R3 ANTIMORPHIA: Jester truthful trap raises unseen error AND WALSHVEIL detector re-verified!
    am = d["antimorphia"]
    check("antimorphia_trap_hurts_cap_without_poison",
          am["trap_un_ae"] > am["rand_un_ae"],
          f"rand_ae={am['rand_un_ae']} trap_ae={am['trap_un_ae']}")
    # Re-verify strict held-out threshold split (seeds 0..7 train -> 8..15 test)
    samps = am["samples"]
    tr_r = sum(s["mask_pk_pm"] for s in samps if s["seed"] < 8 and s["is_trap"] == 0)
    tr_t = sum(s["mask_pk_pm"] for s in samps if s["seed"] < 8 and s["is_trap"] == 1)
    thr_py = (tr_r + tr_t) >> 4
    tp = sum(1 for s in samps if s["seed"] >= 8 and s["is_trap"] == 1 and s["mask_pk_pm"] >= thr_py)
    tn = sum(1 for s in samps if s["seed"] >= 8 and s["is_trap"] == 0 and s["mask_pk_pm"] < thr_py)
    check("antimorphia_oracle_threshold_parity",
          thr_py == am["threshold_pm"] and tp == am["test_tp"] and tn == am["test_tn"],
          f"thr={thr_py} tp={tp}/8 tn={tn}/8")

    # 5. R4 TRANSMUTATIO: JANUS bidir solves 16/16 with fewer evals & 0 false accepts on unbridgeable!
    trn = {(r["arm"], r["unbridgeable"]): r for r in d["transmutatio"]}
    t_no = trn[("TRN_NO_BRIDGE", 0)]
    t_fw = trn[("TRN_FWD_ONLY_CAP", 0)]
    t_bi = trn[("TRN_JANUS_BIDIR", 0)]
    t_un = trn[("TRN_JANUS_BIDIR", 1)]
    check("transmutatio_bidir_solves_all_zero_false",
          t_bi["solved"] == 16 and t_bi["heldout_ok"] == 128 and t_un["false_accepts"] == 0 and t_no["solved"] == 0,
          f"no={t_no['solved']} fwd={t_fw['solved']} bidir={t_bi['solved']} unb_fa={t_un['false_accepts']}")

    # 6. R5 SPECTROGENESIS: BIT-EXACT Python FWHT parity vs Odin live wv.spectral_forward!
    sp = d["spectrogenesis"]
    traj = sp["oracle_traj_256"]
    fwht_odin = sp["oracle_fwht_256"]
    fwht_expected = fwht_py(traj)
    check("spectrogenesis_fwht_256_bit_exact_parity",
          fwht_odin == fwht_expected,
          f"len={len(traj)} peak_py={max(abs(x) for x in fwht_expected[1:])}")
    arms = {r["arm"]: r for r in sp["arms"]}
    s_hom, s_sca, s_spe = arms["SG_HOMEO_ONLY"], arms["SG_SCALAR_GROW"], arms["SG_SPECTROGENESIS"]
    check("spectrogenesis_beats_scalar_and_homeo",
          s_spe["fut_per_ok"] > s_sca["fut_per_ok"] and s_spe["org_noisy"] < s_sca["org_noisy"] and s_spe["fut_all_ok"] > s_hom["fut_all_ok"],
          f"per_ok hom={s_hom['fut_per_ok']} sca={s_sca['fut_per_ok']} spe={s_spe['fut_per_ok']}; noisy_waste sca={s_sca['org_noisy']} spe={s_spe['org_noisy']}")

    res = {"oracle_ok": len(failed) == 0, "passed": len(checks) - len(failed), "total": len(checks), "failed": failed, "checks": checks}
    out_path.write_text(json.dumps(res, indent=2), encoding="utf-8")
    print(f"MV2_ORACLE_OK={res['oracle_ok']} passed={res['passed']}/{res['total']} failed={failed}")
    if failed:
        for c in checks:
            if not c["ok"]:
                print("  FAIL:", c)
        sys.exit(1)

if __name__ == "__main__":
    main()
