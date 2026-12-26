#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle for symbio-fano-tsugi-a001."""
import json
import sys


def main():
    raw_path, out_path = sys.argv[1], sys.argv[2]
    with open(raw_path, "r", encoding="utf-8") as f:
        d = json.load(f)

    a1 = {r["quartet"]: r for r in d["act1_perms"]}
    a2 = {(r["hab"], r["topo"]): r for r in d["act2_tissue7"]}
    a3 = {r["regime"]: r for r in d["act3_memory"]}
    a4p = {r["regime"]: r for r in d["act4_palindromia"]}
    a4t = {r["regime"]: r for r in d["act4_tubulina"]}

    checks = {}
    # 1. Act I: exact Spider permutation invariance + Serpent order spread measured on both champion quartets!
    checks["act1_champion_perms_verified"] = (
        len(a1) == 2
        and all(r["sp_inv"] is True and r["best_ae"] < r["worst_ae"] for r in a1.values())
    )
    # 2. Act II: Fano is 3x sparser than Spider K7; CRC catches 100% of wire-storm corruptions on Fano & Plastic; Plastic performs live grafts & tub repairs!
    fano_ws = a2[("T_H4_WSTM", "G3_FANO_14E")]
    spid_ws = a2[("T_H4_WSTM", "G4_SPID_42E")]
    plas_ws = a2[("T_H4_WSTM", "G5_PLAS_TUB")]
    checks["act2_fano_sparsity_crc_and_plastic_tub"] = (
        fano_ws["msgs"] * 3 == spid_ws["msgs"]
        and fano_ws["crc_caught"] == fano_ws["wire_corrupt"] > 0
        and plas_ws["crc_caught"] == plas_ws["wire_corrupt"] > 0
        and plas_ws["grafts"] > 0
        and plas_ws["tub_repairs"] > 0
    )
    # 3. Act III: Holotsugi (64B) hits 32/32 on ERASE_12, ERASE_23 (SAFE), SCRIBBLE_3, NODE_WIPE; Kintsugi-Fano hits 32/32 on ERASE_12/23/NODE_WIPE!
    checks["act3_holotsugi_and_kintsugi_self_mending"] = (
        a3["D1_ERASE_12"]["holotsugi_ok"] == 32
        and a3["D2_ERASE_23"]["holotsugi_ok"] == 32
        and a3["D4_SCRIBBLE_3"]["holotsugi_ok"] == 32
        and a3["D5_NODE_WIPE"]["holotsugi_ok"] == 32
        and a3["D1_ERASE_12"]["kintsugi_ok"] == 32
        and a3["D2_ERASE_23"]["kintsugi_ok"] == 32
        and a3["D5_NODE_WIPE"]["kintsugi_ok"] == 32
    )
    # 4. Act IV-A: Hybrid HOLOTSUGI -> PALINDROMIA time-rewind beats spatial-only HOLOTSUGI on BOTH R3_HIDDEN_SCRIB3 and R4_WIPE50_TSUGI_PAL!
    r3 = a4p["R3_HIDDEN_SCRIB3"]
    r4 = a4p["R4_WIPE50_TSUGI_PAL"]
    checks["act4_spatial_temporal_hybrid_rescues_beyond_safe"] = (
        a4p["R1_ERASE_8"]["pal_only_ok"] >= 30
        and r3["pal_caught"] == 32
        and r3["hybrid_ok"] == 32
        and r3["hybrid_ok"] > r3["spatial_ok"]
        and r3["hybrid_rewind"] > 0
        and r4["hybrid_ok"] > r4["spatial_ok"]
        and r4["hybrid_ok"] >= 30
        and r4["hybrid_rewind"] > 0
    )
    # 5. Act IV-B: Tubulina-v2 microtubule time-rewind heals 32/32 on 1..16 hidden flips and refuses 32/32 adversarial 2-same-tick flips (0 silent wrong)!
    checks["act4_tubulina_rewind_and_honest_refusal"] = (
        all(a4t[k]["repaired_ok"] == 32 and a4t[k]["silent_wrong"] == 0 for k in ("TUB_FLIP_1", "TUB_FLIP_4", "TUB_FLIP_8", "TUB_FLIP_16"))
        and a4t["TUB_ADV_2SAMETICK"]["refused_ok"] == 32
        and a4t["TUB_ADV_2SAMETICK"]["silent_wrong"] == 0
    )

    failed = [k for k, v in checks.items() if not v]
    out = {
        "SFT_ORACLE_OK": len(failed) == 0,
        "failed": failed,
        "checks": checks,
        "act1_summary": {
            k: {
                "sp_mae": round(r["sp_ae"] / r["tot"], 4),
                "sr_best": [r["best_order"], round(r["best_ae"] / r["tot"], 4)],
                "sr_worst": [r["worst_order"], round(r["worst_ae"] / r["tot"], 4)],
                "sr_beats_of_24": r["sr_beats_of_24"],
            }
            for k, r in a1.items()
        },
        "act4_r4_hybrid": r4,
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    print(f"SFT_ORACLE_OK={out['SFT_ORACLE_OK']} failed={failed}")
    sys.exit(0 if out["SFT_ORACLE_OK"] else 1)


if __name__ == "__main__":
    main()
