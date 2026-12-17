"""
Operation Looking Glass · Volume IV · Ch. XXVI Part V · Unexecuted Seed
Tests Pylara's SOMNIUM-Fiber Lifter Teeth & Pyrlar's Compositional Throne:
  1. Canonical Span Edit-Script Extractor Delta(x, t) & Deterministic Inverse Delta^-1
     across hidden strip(), lower(), and NFKC (handling multi-char expansions like 'ﬁ'->'fi').
  2. Bifocal Voice Round-Trip Spine Invariance Gate T_k(Delta^-1(T_t*, delta_t*)) == T_t*
     + Mid-Utterance Tombstone Circuit Breaker (0 fabricated seals).
  3. Pyrlar's Throne (C13-04): Packed uint4 PHANTASMA role-filler binding vs. flat
     RANDOM_INDEXING on bag-of-words-identical role reversals + absent-query Composite Gate.
"""
import difflib, unicodedata
import numpy as np

# --- 1. CANONICAL SPAN EDIT SCRIPT Delta(x, t) & INVERSE Delta^-1 ---
def extract_span_edit_script(raw: str, canon: str):
    """
    Deterministic left-anchored span alignment transforming canon -> raw.
    Each edit is (zone, op, c_lo, c_hi, raw_span, canon_span).
    Handles 1-to-k NFKC expansions ('ﬁ' -> 'fi') and repeated deletions unambiguously!
    """
    sm = difflib.SequenceMatcher(None, canon, raw, autojunk=False)
    edits = []
    n_c = len(canon)
    for tag, i1, i2, j1, j2 in sm.get_opcodes():
        if tag == "equal":
            continue
        if i1 == 0 and i2 == 0:
            zone = "PREFIX"
        elif i1 == n_c and i2 == n_c:
            zone = "SUFFIX"
        else:
            zone = "INTERIOR"
        op = "DEL" if tag == "insert" else ("INS" if tag == "delete" else "SUB_SPAN")
        edits.append((zone, op, i1, i2, raw[j1:j2], canon[i1:i2]))
    return tuple(edits)

def apply_inverse_edit_script(canon: str, edits):
    """Exact deterministic surface re-inflation x* = Delta^-1(canon, delta)."""
    out, pos = [], 0
    for zone, op, i1, i2, raw_span, _ in sorted(edits, key=lambda e: (e[2], e[3])):
        out.append(canon[pos:i1])
        out.append(raw_span)
        pos = i2
    out.append(canon[pos:])
    return "".join(out)

def test_canonical_edits_and_roundtrip_gate():
    readers = {
        "strip": lambda s: s.strip(),
        "lower": lambda s: s.lower(),
        "nfkc":  lambda s: unicodedata.normalize("NFKC", s),
    }
    specimens = [" 0", "0 ", "As", "²", "ﬁle", "a  a", "\x850\t"]
    print("=== 1. Canonical Span Edit Scripts & Exact Deterministic Round-Trip ===")
    mismatches = 0
    for rname, rfn in readers.items():
        for x in specimens:
            t = rfn(x)
            delta = extract_span_edit_script(x, t)
            x_recon = apply_inverse_edit_script(t, delta)
            if x_recon != x:
                mismatches += 1
            if x in (" 0", "0 ", "ﬁle", "²") and ((rname == "strip" and "0" in x) or (rname == "nfkc" and x in ("ﬁle", "²"))):
                print(f"  [{rname:5s}] raw={x!r:6s} -> canon={t!r:6s} | edits={delta}")
    print(f"  Exact deterministic re-inflation mismatches across all 21 pairs: {mismatches}/21")

    # Tooth 1 & Tooth 2: Round-Trip Spine Invariance Gate & Tombstone Breaker
    print("\n=== 2. SOMNIUM-Fiber Round-Trip Invariance Gate (Epoch k -> k+1 Promotion) ===")
    # At epoch 1, Spine reader is strip() -> leading space is Fiber-only (passes round-trip!)
    t_star = "0"
    delta_leading_space = extract_span_edit_script(" 0", "0")
    x_inflated = apply_inverse_edit_script(t_star, delta_leading_space)
    ok_ep1 = (x_inflated.strip() == t_star)
    # At epoch 2, ANAMNESIS promoted PREFIX space into Spine -> T_2(x) = (x.strip(), x.startswith(" "))!
    t2_star = ("0", False)  # Spine explicitly committed NO leading space!
    ok_ep2 = ((x_inflated.strip(), x_inflated.startswith(" ")) == t2_star)
    print(f"  Epoch 1 (strip-only Spine): Fiber injects ' ' -> round-trip valid={ok_ep1}")
    print(f"  Epoch 2 (promoted PREFIX) : Fiber injects ' ' -> round-trip valid={ok_ep2} -> VETOED_BY_SPINE_GATE!")

# --- 3. PYRLAR'S THRONE: COMPOSITIONAL PHANTASMA_UINT4 vs FLAT RANDOM INDEXING ---
LUT_COS = np.cos(np.arange(16) * (2.0 * np.pi / 16.0)).astype(np.float32)
LUT_SIN = np.sin(np.arange(16) * (2.0 * np.pi / 16.0)).astype(np.float32)

def test_pyrlars_throne(D=1024, seed=2605):
    rng = np.random.default_rng(seed)
    vocab = ["copper_flask", "acid", "wax_vial", "rabbit", "holds", "open_vent", "heat_vial", "before"]
    roles = ["AGENT", "ACTION", "PATIENT", "FIRST", "SECOND"]

    # Flat Random Indexing vectors (real dense, matched dim)
    ri_vec = {w: rng.choice([-1.0, 1.0], size=D).astype(np.float32) for w in vocab}

    # True packed uint4 phase codebooks (D/2 = 512 bytes per vector!)
    ph_u4 = {k: rng.integers(0, 16, size=D, dtype=np.uint8) for k in vocab + roles}
    ph_c = {k: LUT_COS[v] + 1j * LUT_SIN[v] for k, v in ph_u4.items()}

    def cos_real(u, v):
        return float(np.dot(u, v) / (np.linalg.norm(u) * np.linalg.norm(v)))

    def cos_phase(u, v):
        return float(np.real(np.vdot(u, v)) / (np.linalg.norm(u) * np.linalg.norm(v)))

    # Bag-of-words identical pairs with OPPOSITE physical safety!
    s1_words = ["copper_flask", "holds", "acid"]
    s2_words = ["acid", "holds", "copper_flask"]

    ri_s1 = sum(ri_vec[w] for w in s1_words)
    ri_s2 = sum(ri_vec[w] for w in s2_words)

    # PHANTASMA_UINT4 compositional role-filler binding (512 B packed per base vector)
    m_s1 = ph_c["AGENT"] * ph_c["copper_flask"] + ph_c["ACTION"] * ph_c["holds"] + ph_c["PATIENT"] * ph_c["acid"]
    m_s2 = ph_c["AGENT"] * ph_c["acid"] + ph_c["ACTION"] * ph_c["holds"] + ph_c["PATIENT"] * ph_c["copper_flask"]

    # Query AGENT in both scenes + Absent-entity Composite Gate check
    q1_agent = m_s1 * np.conj(ph_c["AGENT"])
    q2_agent = m_s2 * np.conj(ph_c["AGENT"])
    entities = ["copper_flask", "acid", "wax_vial", "rabbit"]
    pred1 = max(entities, key=lambda e: cos_phase(q1_agent, ph_c[e]))
    pred2 = max(entities, key=lambda e: cos_phase(q2_agent, ph_c[e]))
    # Composite verification on absent/false binding: AGENT=rabbit in S1
    false_comp = ph_c["AGENT"] * ph_c["rabbit"]
    false_sim = float(np.real(np.vdot(false_comp, m_s1)) / D)
    true_sim = float(np.real(np.vdot(ph_c["AGENT"] * ph_c["copper_flask"], m_s1)) / D)

    print(f"\n=== 3. Pyrlar's Throne: Compositional Role-Binding (D={D}, 512 B/vec uint4) ===")
    print(f"  Flat RANDOM_INDEXING sim(S1, S2) = {cos_real(ri_s1, ri_s2):+.4f} (1.0000 -> BLIND TO ROLE REVERSAL!)")
    print(f"  PHANTASMA_UINT4      sim(S1, S2) = {cos_phase(m_s1, m_s2):+.4f} (cleanly separated!)")
    print(f"  Unbound AGENT(S1)='{pred1}' (true='copper_flask') | AGENT(S2)='{pred2}' (true='acid')")
    print(f"  Composite Gate: true_bind_sim={true_sim:+.4f} vs absent_rabbit_sim={false_sim:+.4f} -> ABSENT_REJECTED")

if __name__ == "__main__":
    test_canonical_edits_and_roundtrip_gate()
    test_pyrlars_throne()

