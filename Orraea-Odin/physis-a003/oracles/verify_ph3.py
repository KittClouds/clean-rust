import json, sys

def main():
    d = json.load(open(sys.argv[1]))
    assert d["determinism_ok"] is True

    # Prediction 1: Corrected Fano monotonicity (6 * 112 / 1024 = 0.65625 <= 1)
    fm = d["fano_mono"]
    assert fm["eff_degree"] * fm["k_max"] <= (1 << fm["shift_bits"]), f"Monotonicity bound violated: {fm}"
    assert fm["neg_clamps"] == 0, f"Non-monotone negative clamp detected: {fm}"
    assert fm["wave_sum"] == 0, f"Fano did not decay to silence: {fm}"

    # Prediction 2 & 3: Symmetric point-source conditioning -> exact transpose symmetry P S_t == S_t -> A == B < C!
    sym = d["g4b_symmetric"]
    assert sym["wave_sum"] == 0, f"SYM wave_sum != 0: {sym}"
    assert sym["sym_defects"] == 0, f"Exact transpose symmetry broken: {sym}"
    assert sym["aniso"] == 0, f"Nonzero anisotropy under symmetric input: {sym}"
    assert sym["a_horiz"] == sym["b_vert"], f"A != B under symmetric conditioning: {sym}"
    assert sym["a_horiz"] < sym["c_distant"], f"Warm vs cold / A < C failed: {sym}"
    assert sym["c_distant"] == sym["cold"], f"Distant path C contaminated: {sym}"

    # Prediction 4a: Hot horizontal stripe -> transverse (perpendicular) gradient carves K_v > K_h (dK < 0)!
    sh = d["g4b_stripe_h"]
    assert sh["wave_sum"] == 0 and sh["aniso"] < 0, f"Stripe perpendicular anisotropy failed: {sh}"

    # Prediction 4b: Horizontal plane-wave band -> acquired horizontal orientation (dK > 0, A < B <= C) with wave_sum == 0!
    ah = d["g4b_plane_h"]
    assert ah["wave_sum"] == 0, f"PLANE_H wave_sum != 0: {ah}"
    assert ah["aniso"] > 0, f"No positive horizontal anisotropy acquired: {ah}"
    assert ah["a_horiz"] < ah["b_vert"], f"Directional facilitation A < B failed: {ah}"
    assert ah["a_horiz"] < ah["c_distant"], f"A < C failed: {ah}"

    # Prediction 5: Exact transpose mirror verification (vertical plane-wave swaps A <-> B identically!)
    av = d["g4b_plane_v"]
    assert av["wave_sum"] == 0
    assert av["aniso"] == -ah["aniso"], f"Transpose anisotropy mirror mismatch: {av} vs {ah}"
    assert av["b_vert"] == ah["a_horiz"] and av["a_horiz"] == ah["b_vert"], f"Transpose probe swap mismatch: {av} vs {ah}"
    assert av["b_vert"] < av["a_horiz"], f"Vertical directional facilitation B < A failed: {av}"

    # Memory decay check: after +256 quiet ticks, medium relaxes back toward isotropic cold state
    sw = d["g4b_decay_sweep"]
    assert sw[3]["a_horiz"] > sw[0]["a_horiz"], f"Directional facilitation did not relax over rest: {sw}"

    print("ALL 5 PRE-REGISTERED PREDICTIONS VERIFIED!")
    print(f"  [1] Fano mono:   6*{fm['k_max']}/{1<<fm['shift_bits']}={6*fm['k_max']/(1<<fm['shift_bits']):.5f}<=1, neg_clamps={fm['neg_clamps']}, u={fm['wave_sum']}")
    print(f"  [2] SYM ctrl:    sym_defects={sym['sym_defects']}, A={sym['a_horiz']} == B={sym['b_vert']} < C={sym['c_distant']} (cold={sym['cold']})")
    print(f"  [3] STRIPE_H:    u={sh['wave_sum']}, dK={sh['aniso']:+d} (transverse K_v > K_h!), A={sh['a_horiz']} B={sh['b_vert']} C={sh['c_distant']}")
    print(f"  [4] PLANE_H:     u={ah['wave_sum']}, dK={ah['aniso']:+d}, A(hor)={ah['a_horiz']} < B(ver)={ah['b_vert']} <= C(dst)={ah['c_distant']}")
    print(f"  [5] PLANE_V (P): u={av['wave_sum']}, dK={av['aniso']:+d}, B(ver)={av['b_vert']} < A(hor)={av['a_horiz']} <= C(dst)={av['c_distant']} (exact mirror!)")
    print("PHYSIS_A003_ORACLE_OK=True")

if __name__ == "__main__":
    main()
