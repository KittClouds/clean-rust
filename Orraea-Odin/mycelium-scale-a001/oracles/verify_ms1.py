import json
import sys

def eval_organ_py(b0, b1, amp, tau):
    eu = [0, 1, 3, 4, 6, 7, 0, 1, 2, 3, 4, 5]
    ev = [1, 2, 4, 5, 7, 8, 3, 4, 5, 6, 7, 8]
    k = [19, 80, 18, 89, 69, 45, 19, 20, 10, 32, 35, 10]
    u = [0] * 9
    for t in range(32):
        if (t & 3) == 0:
            if b0: u[0] += amp
            if b1: u[2] += amp
        du = [0] * 9
        for e in range(12):
            i0, i1 = eu[e], ev[e]
            diff = u[i0] - u[i1]
            ad = -diff if diff < 0 else diff
            fm = (k[e] * ad) >> 9
            if diff > 0:
                du[i0] -= fm; du[i1] += fm
            else:
                du[i0] += fm; du[i1] -= fm
        for i in range(9):
            v = u[i] + du[i]
            assert v >= 0
            dm = v >> 4
            if dm == 0 and v > 0: dm = 1
            u[i] = v - dm if v > dm else 0
    return 1 if (u[4] - u[5]) >= tau else 0

def main():
    path = sys.argv[1] if len(sys.argv) > 1 else "C:/orraea-odin-target/mycelium-scale-a001/mycelium_scale_a001_results.json"
    with open(path, "r", encoding="utf-8") as f:
        d = json.load(f)

    assert d["neg_clamps"] == 0, f"neg_clamps={d['neg_clamps']}"
    assert d["det_ok"] is True, "determinism failed"

    w1 = d["w1"]
    assert w1["base_1d_reach"] <= 10, f"W1 base did not hit wall: {w1['base_1d_reach']}"
    assert w1["low_damp_1d_reach"] > w1["base_1d_reach"], "W1A low_damp failed to beat base"
    assert w1["relay_cold_fires"] == 0 and w1["relay_cold_1d_reach"] <= 2, f"W1 cold relay false fire: {w1}"
    assert w1["relay_live_1d_reach"] == 63, f"W1B relay did not reach 63: {w1['relay_live_1d_reach']}"
    assert w1["relay_silent_rest_ok"] is True and w1["relay_warm_probe_ok"] is True, "W1B silent rest facilitation failed"
    assert w1["relay_warm_pulses"] < w1["relay_live_pulses"], "W1B warm traversal not faster than cold carving"
    assert w1["breaker_2d_32_reach"] == 31 and w1["breaker_2d_32_reach"] > w1["base_2d_32_reach"], f"W1C 2D 32x32 failed: {w1}"

    w2 = d["w2"]
    assert w2["base_mean_d_meas"] > 0, "W2 base had zero scars"
    assert w2["stealth_joint_ok"] == 96, f"W2 stealth joint != 96: {w2['stealth_joint_ok']}"
    assert w2["stealth_max_d_meas"] == 0, f"W2 stealth had active scars: {w2['stealth_max_d_meas']}"
    assert w2["stealth_cold_leakage"] == 0, f"W2 stealth leaked into cold background: {w2['stealth_cold_leakage']}"
    assert w2["stealth_carved_rx_min"] > 0, "W2 stealth rx_min == 0"
    assert w2["stealth_joint_ok"] > w2["base_joint_ok"], "W2 stealth did not beat base living joint"

    w3 = d["w3"]
    assert w3["mono_16_max_sig"] == 0 and w3["mono_16_parity4_ok"] == 8, f"W3 mono control unexpected: {w3}"
    assert w3["hier_4bit_ok"] == 16 and w3["hier_4bit_s16_ok"] < 16, f"W3 4-bit failed: {w3}"
    assert w3["hier_8bit_ok"] == 256 and w3["hier_8bit_s16_ok"] < 256, f"W3 8-bit failed: {w3}"

    # Independent Python check of the Granularia micro-organ at A=68 vs S16
    for b0 in (0, 1):
        for b1 in (0, 1):
            assert eval_organ_py(b0, b1, 68, 1) == (b0 ^ b1)
    assert eval_organ_py(1, 1, 68 * 16, 16) != 0, "S16 did not break XOR in Python oracle!"

    print("MYCELIUM_SCALE_A001_ORACLE_OK=True")

if __name__ == "__main__":
    main()
