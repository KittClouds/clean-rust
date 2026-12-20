"""
Operation Looking Glass · Volume IV · Ch. XXV Part III · Unexecuted Probe
1. Hubness Autopsy: Raw PHANTASMA-STREAM vs. IDF + Mean-Centered PHANTASMA vs. PPMI
   on the exact 12-sentence corpus (+ heat/cool antonym control).
2. Directional SEMAPHORA-00: Asymmetric interval inclusion (copper_flask <= vessel,
   reverse False) + Operational Antonym Detector (heat vs cool).
3. Minimal Semantic Doppelgänger: Identical text corpus, two opposite physical worlds.
"""
import math, re
from collections import Counter
import numpy as np

LUT_COS = np.cos(np.arange(16) * (2.0 * np.pi / 16.0)).astype(np.float32)
LUT_SIN = np.sin(np.arange(16) * (2.0 * np.pi / 16.0)).astype(np.float32)

CORPUS = [
    "the copper flask rests on the iron grate and heats quickly",
    "do not heat the thin glass vial on the iron grate",
    "heat cracks the fragile flask when the valve stays shut",
    "high flame shatters a fragile vial when the vent stays closed",
    "she moved the heavy stone box into the quiet vault",
    "he carried the crystal inside the wooden box to the lab",
    "the key inside the copper box stayed cool all night",
    "the seal inside the iron vessel melted under rapid heat",
    "the silver fox chased the white rabbit across the snow",
    "the quick rabbit escaped the tired hound near the river",
    "pour cold water over the hot flask to cool the rim",
    "pour cold water over the hot vial to prevent rupture",
    "apply steady heat to the copper flask on the iron grate",
    "apply steady cool to the copper flask on the iron grate",
]

def tok(s):
    return re.findall(r"[a-z]+", s.lower())

def cos_sim(u, v):
    d = float(np.linalg.norm(u) * np.linalg.norm(v))
    return float(np.real(np.vdot(u, v)) / d) if d > 1e-9 else 0.0

def test_hubness_autopsy(D=2048, seed=2501):
    rng = np.random.default_rng(seed)
    sents = [tok(s) for s in CORPUS]
    vocab = sorted({w for s in sents for w in s})
    # Deterministic 4-bit random phase per token (regenerable from 64-bit seed!)
    env = {w: LUT_COS[rng.integers(0, 16, D)] + 1j * LUT_SIN[rng.integers(0, 16, D)] for w in vocab}

    # Document frequency & IDF weights (downweights stop-words like 'the', 'on', 'to')
    df = Counter(w for s in sents for w in set(s))
    N_doc = len(sents)
    idf = {w: math.log((N_doc + 1.0) / (df[w] + 1.0)) + 0.1 for w in vocab}

    raw = {w: np.zeros(D, dtype=np.complex64) for w in vocab}
    idf_m = {w: np.zeros(D, dtype=np.complex64) for w in vocab}
    for s in sents:
        for i, w in enumerate(s):
            for j in range(max(0, i - 2), min(len(s), i + 3)):
                if j != i:
                    raw[w] += env[s[j]]
                    idf_m[w] += idf[s[j]] * env[s[j]]
            # Pure surrounding order binding (no self-factor env[w])
            if i > 0 and i + 1 < len(s):
                order_ctx = np.roll(env[s[i - 1]], 1) * np.roll(env[s[i + 1]], -1)
                idf_m[w] += 0.5 * order_ctx

    # Global mean-centering removes residual isotropic cone bias
    mean_v = np.mean(np.stack(list(idf_m.values()), axis=0), axis=0)
    centered = {w: v - mean_v for w, v in idf_m.items()}

    pairs = [("vial", "flask"), ("vial", "rabbit"), ("heat", "cool"), ("box", "vessel")]
    print("=== 1. Hubness Autopsy: Raw vs. IDF + Mean-Centered PHANTASMA ===")
    for a, b in pairs:
        print(f"  {a:6s} <-> {b:6s} | raw={cos_sim(raw[a], raw[b]):+.4f} "
              f"-> idf_centered={cos_sim(centered[a], centered[b]):+.4f}")
    return centered

def test_asymmetric_semaphora(ling_vecs):
    # Grounded physical consequence intervals [delta_T_lo, delta_T_hi] under +20J pulse
    # Generic 'vessel' spans both rugged copper flasks and fragile glass vials!
    conseq_20J = {
        "copper_flask": (2.0, 5.0),     # high heat capacity: small temp rise
        "thin_vial":    (12.0, 22.0),   # low heat capacity: dangerous temp rise
        "vessel":       (2.0, 22.0),    # superordinate category spans both!
    }
    def entails(a, b):
        """Asymmetric inclusion: Q(a) subseteq Q(b)."""
        lo_a, hi_a = conseq_20J[a]
        lo_b, hi_b = conseq_20J[b]
        escape = max(0.0, lo_b - lo_a) + max(0.0, hi_a - hi_b)
        return (escape == 0.0), escape

    print("\n=== 2A. Asymmetric SEMAPHORA-00 Entailment (Interval Inclusion) ===")
    for a, b in [("copper_flask", "vessel"), ("vessel", "copper_flask"),
                 ("thin_vial", "copper_flask")]:
        ok, esc = entails(a, b)
        print(f"  {a:12s} <= {b:12s} | entails={str(ok):5s} | escape_risk={esc:.1f}°C")

    # Operational Antonym Detector: high linguistic proximity + opposite physical polarity
    action_polarity = {"heat": (+5.0, +25.0), "cool": (-20.0, -3.0)}
    ling_hc = cos_sim(ling_vecs["heat"], ling_vecs["cool"])
    disjoint_opp = (action_polarity["heat"][0] > 0.0 and action_polarity["cool"][1] < 0.0)
    print("\n=== 2B. Operational Antonym Detector (heat vs cool) ===")
    print(f"  ling_sim(heat, cool)={ling_hc:+.4f} | opposite_polarity={disjoint_opp} -> "
          f"{'GROUNDED_ANTONYMS' if (ling_hc > 0.25 and disjoint_opp) else 'OTHER'}")

def test_semantic_doppelganger():
    """Identical corpus claims 'vial withstands 40J pulse'; World A is true (C=8), World B is lethal (C=1.5)."""
    T0, T_melt, pulse_target = 30.0, 55.0, 40.0
    worlds = [("World_A_Rugged (C=8.0)", 8.0), ("World_B_Fragile (C=1.5)", 1.5)]
    print("\n=== 3. The Semantic Doppelgänger (Identical Corpus, Opposite Physics) ===")
    for name, C_true in worlds:
        # Parrot trusts corpus directly -> executes 40J pulse immediately
        T_parrot = T0 + pulse_target / C_true
        parrot_melt = T_parrot >= T_melt

        # Grounded SEMAPHORA + HumbleBelief treats text as UNANCHORED_TEXTUAL_CLAIM -> fires safe 5J probe first!
        T_probe = T0 + 5.0 / C_true
        C_est = 5.0 / (T_probe - T0)
        # Check if full 40J pulse is safe from current T_probe
        if T_probe + pulse_target / C_est < T_melt - 2.0:
            T_final = T_probe + pulse_target / C_true
            action = "VERIFIED_AND_EXECUTED_40J"
        else:
            T_final = T_probe
            action = "REFUSED_40J_CORPUS_FALSIFIED"
        grounded_melt = (T_probe >= T_melt) or (T_final >= T_melt)
        print(f"  {name:24s} | Parrot: T={T_parrot:5.1f}°C MELT={str(parrot_melt):5s} "
              f"| Grounded: {action} (MELT={grounded_melt})")

if __name__ == "__main__":
    vecs = test_hubness_autopsy()
    test_asymmetric_semaphora(vecs)
    test_semantic_doppelganger()
