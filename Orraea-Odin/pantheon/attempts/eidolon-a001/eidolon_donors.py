"""
REALITY Σ · EIDOLON-a001 · Exact Integer Donor Ports & Cyclotomic Reference
Pure integer arithmetic (int, tuple, Fraction). ZERO floating-point in any kernel!
Grounded verbatim in:
  - palindromia-a001 (pal_types.odin, pal_engine.odin, pal_codec.odin, pal_retrodict.odin)
  - spectre-a001 (sp_gates.odin, sp_dephase.odin)
  - quantum_mind_ocellus / eye_10_quantum_mind (F2 dual core, Peres-Mermin)
  - reality-sigma-a002 (prime-stride carry_mod32)
"""

MASK64 = 0xFFFF_FFFF_FFFF_FFFF
ROW_R_MASK = 0xFEFE_FEFE_FEFE_FEFE
ROW_L_MASK = 0x0101_0101_0101_0101
ROW_L1_M1  = 0x7F7F_7F7F_7F7F_7F7F
ROW_L1_M2  = 0x8080_8080_8080_8080

RULES = ("HPP", "BBM", "ROT90", "CRITTERS", "FEISTEL2X2")

CONTRACT_BIJECTIVE   = 1 << 0
CONTRACT_INVOLUTION  = 1 << 1
CONTRACT_MASS_STEP   = 1 << 2
CONTRACT_MASS_EVEN_T = 1 << 3
CONTRACT_EVEN_PARITY = 1 << 4
CONTRACT_MOMENTUM_XY = 1 << 5

RULE_CONTRACT = {
    "HPP":        CONTRACT_BIJECTIVE | CONTRACT_INVOLUTION | CONTRACT_MASS_STEP | CONTRACT_EVEN_PARITY | CONTRACT_MOMENTUM_XY,
    "BBM":        CONTRACT_BIJECTIVE | CONTRACT_INVOLUTION | CONTRACT_MASS_STEP | CONTRACT_EVEN_PARITY,
    "ROT90":      CONTRACT_BIJECTIVE | CONTRACT_MASS_STEP,
    "CRITTERS":   CONTRACT_BIJECTIVE | CONTRACT_MASS_EVEN_T,
    "FEISTEL2X2": CONTRACT_BIJECTIVE,
}

VAULT_4X4 = (0x0303, 0x0303, 0x0303, 0x0303)
ORIGIN_COUNT = 12870
ORIGIN_MASS = 8
FEISTEL_T16_RADIUS = 40
FIRST_UNUSED = 0x00FF

# Exact CHOOSE[n][k] for n in 0..15, k in 0..8 (matches pal_types.odin)
CHOOSE = [[0] * 9 for _ in range(16)]
for _n in range(16):
    CHOOSE[_n][0] = 1
    for _k in range(1, min(_n, 8) + 1):
        CHOOSE[_n][_k] = CHOOSE[_n - 1][_k - 1] + CHOOSE[_n - 1][_k]

# Exact inherited LINEAR_ROWS from pal_codec.odin
LINEAR_ROWS = {
    "RANDOM_SYSTEMATIC": [
        (0x8A5107B1C8E00001, 0xD4923F23F090D38B, 0xF891018FE7E432E1, 0xA4B6A194DB576C67),
        (0xD15C4AC7D9678002, 0xC37DF8CF1F30AD76, 0x131EEBD0912B672C, 0x80C7A1F556885468),
        (0xB97E87DE2EB48004, 0x0FA835E11B7AA968, 0xE82DB28CD566BBD4, 0x2D25DF2AB98B3588),
        (0x040A211084174008, 0xB82B879A23154BBC, 0x1CEB8F5981EC1C87, 0xC303220843D9A25D),
        (0x5C2CA76BF068C010, 0xA16066CBA770F99B, 0x9E8C82D28FB957B9, 0x0E8A511992088E7D),
        (0x92E38C76C47B4020, 0x0D493BCBF2210E62, 0xCC521352FBE8ED9C, 0x6EDCC4D639962AD0),
        (0x9F37362EB13D0040, 0x861985C3E08F06E3, 0x17752F3AB1239861, 0x2374014FB7CEC5E8),
        (0x72C248E1EA74C080, 0xEA4B5C9BB687B37D, 0x15A00F7F42B257E2, 0x34C2D515FFCBEB6F),
        (0xDE1E787F91D94100, 0xA11E4AB8F87C5D99, 0x47F0905134C570E8, 0x1540722FA9099E42),
        (0x0B3EFEDA6C39C200, 0x5F7A7076F3030BFD, 0x5D5B9FAADFAB92BA, 0x7AD3D2B9FD25895C),
        (0x5D3F028F894EC400, 0x596FE51A029A454E, 0xA82B6974B8AB4496, 0x1F2E1FC77E7D1054),
        (0xEBB37759EB904800, 0x0A99B344D0619D58, 0x37E64259D55E0D60, 0x3487D3267588D207),
        (0xF0151A9F70635000, 0x12CAF169E25CD0AB, 0xF1DC2429712A07FD, 0x1212383FAA932369),
        (0x1D2E7CCC5BA46000, 0x4E62546636F4A4D3, 0x542FDE13BBA2EFE8, 0xD2DC0ED9165E0E9F),
    ],
    "EXTENDED_BCH": [
        (0xF45DE162E4C28167, 0xC6FE4B3EB8C0CF9B, 0x922D7BE62A06C046, 0x8004D0F680A2ABA5),
        (0xE8BBC2C5C98502CE, 0x8DFC967D71819F37, 0x245AF7CC540D808D, 0x8009A1ED0145574B),
        (0xD177858B930A059C, 0x1BF92CFAE3033E6F, 0x48B5EF98A81B011B, 0x801343DA028AAE96),
        (0xA2EF0B1726140B38, 0x37F259F5C6067CDF, 0x916BDF3150360236, 0x802687B405155D2C),
        (0x45DE162E4C281670, 0x6FE4B3EB8C0CF9BF, 0x22D7BE62A06C046C, 0x804D0F680A2ABA59),
        (0x8BBC2C5C98502CE0, 0xDFC967D71819F37E, 0x45AF7CC540D808D8, 0x809A1ED0145574B2),
        (0x177858B930A059C0, 0xBF92CFAE3033E6FD, 0x8B5EF98A81B011B1, 0x81343DA028AAE964),
        (0x2EF0B1726140B380, 0x7F259F5C6067CDFA, 0x16BDF31503602363, 0x82687B405155D2C9),
        (0x5DE162E4C2816700, 0xFE4B3EB8C0CF9BF4, 0x2D7BE62A06C046C6, 0x84D0F680A2ABA592),
        (0xBBC2C5C98502CE00, 0xFC967D71819F37E8, 0x5AF7CC540D808D8D, 0x89A1ED0145574B24),
        (0x77858B930A059C00, 0xF92CFAE3033E6FD1, 0xB5EF98A81B011B1B, 0x9343DA028AAE9648),
        (0xEF0B1726140B3800, 0xF259F5C6067CDFA2, 0x6BDF315036023637, 0xA687B405155D2C91),
        (0xDE162E4C28167000, 0xE4B3EB8C0CF9BF45, 0xD7BE62A06C046C6F, 0xCD0F680A2ABA5922),
        (0xE2062724B6FAF06A, 0x69562CA07A1B3B3A, 0x7DC412878D1C467C, 0x8003F3DCE48A134D),
    ],
}

# ── Deterministic SplitMix64 PRNG (zero floats) ────────────────────────────
class SplitMix64:
    __slots__ = ("s",)
    def __init__(self, seed: int):
        self.s = seed & MASK64 if seed != 0 else 0x9E37_79B9_7F4A_7C15
    def next_u64(self) -> int:
        self.s = (self.s + 0x9E37_79B9_7F4A_7C15) & MASK64
        z = self.s
        z = ((z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9) & MASK64
        z = ((z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB) & MASK64
        return (z ^ (z >> 31)) & MASK64
    def rand_below(self, m: int) -> int:
        return ((self.next_u64() & 0xFFFF_FFFF) * m) >> 32

# ── PALINDROMIA bitplane helpers ───────────────────────────────────────────
def popcount4(p) -> int:
    return p[0].bit_count() + p[1].bit_count() + p[2].bit_count() + p[3].bit_count()

def distance4(x, y) -> int:
    return (x[0] ^ y[0]).bit_count() + (x[1] ^ y[1]).bit_count() + (x[2] ^ y[2]).bit_count() + (x[3] ^ y[3]).bit_count()

def cell_locate(row: int, col: int):
    return ((row & 1) << 1) | (col & 1), ((row >> 1) << 3) | (col >> 1)

def cell_mask(row: int, col: int):
    pl, b = cell_locate(row, col)
    out = [0, 0, 0, 0]
    out[pl] = 1 << b
    return tuple(out)

def xor4(x, y):
    return (x[0] ^ y[0], x[1] ^ y[1], x[2] ^ y[2], x[3] ^ y[3])

def and4(x, y):
    return (x[0] & y[0], x[1] & y[1], x[2] & y[2], x[3] & y[3])

def not4(x):
    return (x[0] ^ MASK64, x[1] ^ MASK64, x[2] ^ MASK64, x[3] ^ MASK64)

def even_sublattice_parity(p) -> int:
    return (p[0].bit_count() + p[3].bit_count()) & 1

def momentum(p, phase: int):
    a, b, c, d = p[0].bit_count(), p[1].bit_count(), p[2].bit_count(), p[3].bit_count()
    px, py = a + c - b - d, a + b - c - d
    if phase & 1:
        return -px, -py
    return px, py

def _rot_r1(x): return ((x & ROW_R_MASK) >> 1) | ((x & ROW_L_MASK) << 7)
def _rot_l1(x): return ((x & ROW_L1_M1) << 1) | ((x & ROW_L1_M2) >> 7)
def _rot_d1(x): return (x >> 8) | ((x << 56) & MASK64)
def _rot_u1(x): return ((x << 8) & MASK64) | (x >> 56)

def local_rule(mode: str, inverse: bool, a: int, b: int, c: int, d: int):
    if mode == "HPP":
        m2 = (a ^ b) & (~(a ^ d) & MASK64) & (~(b ^ c) & MASK64)
        return (d ^ m2, c ^ m2, b ^ m2, a ^ m2)
    elif mode == "BBM":
        ab0 = (~(a | b)) & MASK64
        cd0 = (~(c | d)) & MASK64
        abx, cdx = a ^ b, c ^ d
        adx, bcx = a ^ d, b ^ c
        m1 = (abx & cd0) | (ab0 & cdx)
        m2 = abx & (~adx & MASK64) & (~bcx & MASK64)
        tad, tbc = (m1 & adx) ^ m2, (m1 & bcx) ^ m2
        return (a ^ tad, b ^ tbc, c ^ tbc, d ^ tad)
    elif mode == "ROT90":
        m1 = ((a ^ b) & (~(c | d) & MASK64)) | ((~(a | b) & MASK64) & (c ^ d))
        nm1 = (~m1) & MASK64
        if inverse:
            return ((a & nm1) | (b & m1), (b & nm1) | (d & m1), (c & nm1) | (a & m1), (d & nm1) | (c & m1))
        else:
            return ((a & nm1) | (c & m1), (b & nm1) | (a & m1), (c & nm1) | (d & m1), (d & nm1) | (b & m1))
    elif mode == "CRITTERS":
        all0 = (~(a | b | c | d)) & MASK64
        all1 = a & b & c & d
        par = a ^ b ^ c ^ d
        flip = (~((~par & MASK64) & (~(all0 | all1) & MASK64))) & MASK64
        m1 = ((a ^ b) & (~(c | d) & MASK64)) | ((~(a | b) & MASK64) & (c ^ d))
        m_rot = m1 if inverse else (par & (~m1 & MASK64))
        tad, tbc = m_rot & (a ^ d), m_rot & (b ^ c)
        return (a ^ tad ^ flip, b ^ tbc ^ flip, c ^ tbc ^ flip, d ^ tad ^ flip)
    elif mode == "FEISTEL2X2":
        if inverse:
            d1, a1, b1, c1 = a, b, c, d
            d0 = d1 ^ b1 ^ c1
            c0 = c1 ^ (a1 & b1)
            b0 = b1 ^ (c0 | a1)
            a0 = a1 ^ (b0 & c0) ^ d0
            return (a0, b0, c0, d0)
        else:
            a1 = a ^ (b & c) ^ d
            b1 = b ^ (c | a1)
            c1 = c ^ (a1 & b1)
            d1 = d ^ b1 ^ c1
            return (d1, a1, b1, c1)
    raise ValueError(mode)

def step_even(mode: str, inverse: bool, p):
    return local_rule(mode, inverse, p[0], p[1], p[2], p[3])

def step_odd(mode: str, inverse: bool, p):
    a, b, c, d = local_rule(mode, inverse, p[3], _rot_r1(p[2]), _rot_d1(p[1]), _rot_r1(_rot_d1(p[0])))
    return (_rot_u1(_rot_l1(d)), _rot_u1(c), _rot_l1(b), a)

def evolve_planes(mode: str, p, t0: int, steps: int):
    cur = p
    t = t0
    for _ in range(steps):
        cur = step_odd(mode, False, cur) if (t & 1) else step_even(mode, False, cur)
        t += 1
    return cur

def reverse_planes(mode: str, p, t_end: int, steps: int):
    cur = p
    t = t_end
    for _ in range(steps):
        t -= 1
        cur = step_odd(mode, True, cur) if (t & 1) else step_even(mode, True, cur)
    return cur

# Independent scalar 2x2 rule (word-stated reference matching pal_engine.odin)
def scalar_block(mode: str, s):
    live = s[0] + s[1] + s[2] + s[3]
    diagonal = (live == 2 and s[0] == s[3])
    half_turn = (s[3], s[2], s[1], s[0])
    negative = (1 - s[0], 1 - s[1], 1 - s[2], 1 - s[3])
    if mode == "HPP":
        return negative if diagonal else half_turn
    if mode == "BBM":
        if live == 1: return half_turn
        return negative if diagonal else s
    if mode == "ROT90":
        return (s[2], s[0], s[3], s[1]) if live == 1 else s
    if mode == "CRITTERS":
        if live == 2: return s
        return (1 - s[3], 1 - s[2], 1 - s[1], 1 - s[0]) if live == 3 else negative
    if mode == "FEISTEL2X2":
        a = s[0] ^ (s[1] & s[2]) ^ s[3]
        b = s[1] ^ (s[2] | a)
        c = s[2] ^ (a & b)
        d = s[3] ^ b ^ c
        return (d, a, b, c)
    raise ValueError(mode)

# ── Origins & Retrodiction (pal_types.odin / pal_retrodict.odin) ───────────
def next_same_weight(x: int) -> int:
    low = x & -x
    ripple = x + low
    tz = (x & -x).bit_length() - 1
    return ripple | (((x ^ ripple) >> 2) >> tz)

def unused_to_planes(unused: int):
    word = (~unused) & 0xFFFF
    out = [0, 0, 0, 0]
    for k in range(4):
        n = (word >> (12 - 4 * k)) & 15
        out[k] = (n >> 3) | (((n >> 2) & 1) << 1) | (((n >> 1) & 1) << 8) | ((n & 1) << 9)
    return tuple(out)

def origin_index_to_planes(index: int):
    if index < 0 or index >= ORIGIN_COUNT:
        raise IndexError(index)
    rest = index
    unused = 0
    n = 15
    for k in range(8, 0, -1):
        while CHOOSE[n][k] > rest:
            n -= 1
        rest -= CHOOSE[n][k]
        unused |= (1 << n)
        n -= 1
    return unused_to_planes(unused)

def planes_to_origin_index(p):
    word = 0
    for k in range(4):
        if p[k] & ~0x0303:
            return None
        n = ((p[k] & 1) << 3) | (((p[k] >> 1) & 1) << 2) | (((p[k] >> 8) & 1) << 1) | ((p[k] >> 9) & 1)
        word |= n << (12 - 4 * k)
    if word.bit_count() != ORIGIN_MASS:
        return None
    unused = (~word) & 0xFFFF
    idx = 0
    for k in range(1, 9):
        tz = (unused & -unused).bit_length() - 1
        idx += CHOOSE[tz][k]
        unused &= unused - 1
    return idx

def iter_all_origins():
    unused = FIRST_UNUSED
    for _ in range(ORIGIN_COUNT):
        yield unused_to_planes(unused)
        if unused != 0xFF00:
            unused = next_same_weight(unused)

def pal_retrodict(seen, erased, vault_mask, mass: int, mode: str, horizon: int):
    known = (seen[0] & ~erased[0], seen[1] & ~erased[1], seen[2] & ~erased[2], seen[3] & ~erased[3])
    positions = []
    for k in range(4):
        left = erased[k]
        while left:
            tz = (left & -left).bit_length() - 1
            positions.append((k, tz))
            left &= left - 1
    n = len(positions)
    limit = 1 << n
    contract = RULE_CONTRACT[mode]
    fixed = (contract & (CONTRACT_MASS_STEP | CONTRACT_MASS_EVEN_T)) != 0
    if fixed:
        final = mass
        if (contract & CONTRACT_MASS_STEP) == 0 and (horizon & 1):
            final = 256 - final
        live = final - popcount4(known)
        completion = limit if (live < 0 or live > n) else ((1 << live) - 1)
    else:
        live = -1
        completion = 0
    fiber = []
    ones = [0] * n
    tried = 0
    not_v = not4(vault_mask)
    while completion < limit:
        comp = list(known)
        for j, (pl, b) in enumerate(positions):
            if (completion >> j) & 1:
                comp[pl] |= (1 << b)
        orig = reverse_planes(mode, tuple(comp), horizon, horizon)
        tried += 1
        if (orig[0] & not_v[0] | orig[1] & not_v[1] | orig[2] & not_v[2] | orig[3] & not_v[3]) == 0 and popcount4(orig) == mass:
            fiber.append((completion, orig))
            for j in range(n):
                ones[j] += (completion >> j) & 1
        if not fixed:
            completion += 1
        elif live == 0:
            break
        else:
            completion = next_same_weight(completion)
    best_q = None
    if len(fiber) > 1:
        best_w = len(fiber) + 1
        for j in range(n):
            w = max(ones[j], len(fiber) - ones[j])
            if w < best_w:
                best_w = w
                best_q = j
    return {
        "erased_positions": positions,
        "fiber": fiber,
        "fiber_count": len(fiber),
        "ones": ones,
        "best_query_idx": best_q,
        "tried": tried,
        "eval_cost": tried * horizon,
        "unique_origin": fiber[0][1] if len(fiber) == 1 else None,
    }

# ── Exact Cyclotomic Field Z[zeta_8] (zero floats!) ────────────────────────
# Element z = (c0, c1, c2, c3) represents c0 + c1*z8 + c2*z8^2 + c3*z8^3, z8^4 = -1.
# z8 = exp(i*pi/4), z8^2 = i, sqrt(2) = z8 - z8^3 = (0, 1, 0, -1).
Z8_ZERO = (0, 0, 0, 0)
Z8_ONE  = (1, 0, 0, 0)
Z8_I    = (0, 0, 1, 0)
Z8_ZETA = (0, 1, 0, 0)
Z8_SQRT2 = (0, 1, 0, -1)

def z8_add(a, b):
    return (a[0]+b[0], a[1]+b[1], a[2]+b[2], a[3]+b[3])

def z8_sub(a, b):
    return (a[0]-b[0], a[1]-b[1], a[2]-b[2], a[3]-b[3])

def z8_neg(a):
    return (-a[0], -a[1], -a[2], -a[3])

def z8_mul(a, b):
    a0, a1, a2, a3 = a
    b0, b1, b2, b3 = b
    return (
        a0*b0 - a1*b3 - a2*b2 - a3*b1,
        a0*b1 + a1*b0 - a2*b3 - a3*b2,
        a0*b2 + a1*b1 + a2*b0 - a3*b3,
        a0*b3 + a1*b2 + a2*b1 + a3*b0,
    )

def z8_conj(a):
    return (a[0], -a[3], -a[2], -a[1])

def z8_phase(k: int):
    # Exact z8^k for any integer k (mod 8)
    m = k & 7
    if m == 0: return (1, 0, 0, 0)
    if m == 1: return (0, 1, 0, 0)
    if m == 2: return (0, 0, 1, 0)
    if m == 3: return (0, 0, 0, 1)
    if m == 4: return (-1, 0, 0, 0)
    if m == 5: return (0, -1, 0, 0)
    if m == 6: return (0, 0, -1, 0)
    return (0, 0, 0, -1)

def z8_norm_sq(a):
    # Returns (u, v) representing u + v*sqrt(2) = |a|^2! Exact real element of Z[sqrt(2)].
    p = z8_mul(a, z8_conj(a))
    assert p[1] == -p[3] and p[2] == 0, f"Non-real norm_sq: {p}"
    return (p[0], p[1])

def qrt2_add(x, y):
    return (x[0] + y[0], x[1] + y[1])

def qrt2_to_str(x, p2: int) -> str:
    u, v = x
    d = 1 << p2
    if v == 0:
        return f"{u}/{d}"
    return f"({u} + {v}*sqrt2)/{d}"

def qrt2_to_float(x, p2: int) -> float:
    # Strictly for external analysis JSON reporting only!
    import math
    return (x[0] + x[1] * math.sqrt(2.0)) / (1 << p2)

class Z8State:
    """Exact n-qubit state vector in Z[zeta_8] / (sqrt(2))^p2. ZERO FLOATS!"""
    def __init__(self, n_qubits: int, basis_idx: int = 0):
        self.n = n_qubits
        self.dim = 1 << n_qubits
        self.amp = [Z8_ZERO] * self.dim
        self.amp[basis_idx] = Z8_ONE
        self.p2 = 0

    def copy(self):
        c = Z8State.__new__(Z8State)
        c.n, c.dim, c.amp, c.p2 = self.n, self.dim, list(self.amp), self.p2
        return c

    def renorm(self):
        while self.p2 >= 2:
            if all(((a[0] | a[1] | a[2] | a[3]) & 1) == 0 for a in self.amp):
                self.amp = [(a[0]>>1, a[1]>>1, a[2]>>1, a[3]>>1) for a in self.amp]
                self.p2 -= 2
            else:
                break

    def norm_sq(self):
        u, v = 0, 0
        for a in self.amp:
            du, dv = z8_norm_sq(a)
            u += du; v += dv
        return (u, v)

    def check_norm(self) -> bool:
        return self.norm_sq() == (1 << self.p2, 0)

    def apply_h(self, q: int):
        step = 1 << q
        out = [Z8_ZERO] * self.dim
        for i in range(self.dim):
            if (i & step) == 0:
                u, v = self.amp[i], self.amp[i | step]
                out[i] = z8_add(u, v)
                out[i | step] = z8_sub(u, v)
        self.amp = out
        self.p2 += 1
        self.renorm()
        return self

    def apply_x(self, q: int):
        step = 1 << q
        for i in range(self.dim):
            if (i & step) == 0:
                self.amp[i], self.amp[i | step] = self.amp[i | step], self.amp[i]
        return self

    def apply_phase_q(self, q: int, k: int):
        # Multiply |1> on qubit q by zeta_8^k (k=4 -> Z, k=2 -> S, k=1 -> T!)
        ph = z8_phase(k)
        step = 1 << q
        for i in range(self.dim):
            if i & step:
                self.amp[i] = z8_mul(self.amp[i], ph)
        return self

    def apply_cx(self, c: int, t: int):
        cm, tm = 1 << c, 1 << t
        for i in range(self.dim):
            if (i & cm) and not (i & tm):
                self.amp[i], self.amp[i | tm] = self.amp[i | tm], self.amp[i]
        return self

    def apply_ry_octant(self, q: int, k: int):
        # Exact RY(k * pi/2) = [[cos, -sin], [sin, cos]] for k in {0,1,2,3} or RY(k*pi/4) via H/S/T!
        # General exact RY(theta) for theta = k * pi/4 using cos(pi/4) = sin(pi/4) = 1/sqrt(2):
        #   k=0: I; k=1: [[1,-1],[1,1]]/sqrt2; k=2: [[0,-1],[1,0]]; k=3: [[-1,-1],[1,-1]]/sqrt2; k=4: -I; ...
        step = 1 << q
        m = k & 7
        if m == 0: return self
        if m == 4:
            self.amp = [z8_neg(a) for a in self.amp]; return self
        out = [Z8_ZERO] * self.dim
        if m in (2, 6):
            sgn = 1 if m == 2 else -1
            for i in range(self.dim):
                if (i & step) == 0:
                    u, v = self.amp[i], self.amp[i | step]
                    out[i] = z8_neg(v) if sgn > 0 else v
                    out[i | step] = u if sgn > 0 else z8_neg(u)
            self.amp = out; return self
        # Odd octants (1, 3, 5, 7): entries in {+1, -1} / sqrt(2)
        c, s = {1: (1, 1), 3: (-1, 1), 5: (-1, -1), 7: (1, -1)}[m]
        for i in range(self.dim):
            if (i & step) == 0:
                u, v = self.amp[i], self.amp[i | step]
                # c*u - s*v, s*u + c*v
                cu = u if c > 0 else z8_neg(u)
                cv = v if c > 0 else z8_neg(v)
                su = u if s > 0 else z8_neg(u)
                sv = v if s > 0 else z8_neg(v)
                out[i] = z8_sub(cu, sv)
                out[i | step] = z8_add(su, cv)
        self.amp = out
        self.p2 += 1
        self.renorm()
        return self

    def prob_basis(self, idx: int):
        return z8_norm_sq(self.amp[idx]), self.p2

    def inner(self, other):
        # <self | other> in Z[zeta_8] / (sqrt(2))^(self.p2 + other.p2)
        acc = Z8_ZERO
        for a, b in zip(self.amp, other.amp):
            acc = z8_add(acc, z8_mul(z8_conj(a), b))
        return acc, self.p2 + other.p2

    def prob_where(self, pred):
        u, v = 0, 0
        for i, a in enumerate(self.amp):
            if pred(i):
                du, dv = z8_norm_sq(a)
                u += du; v += dv
        return (u, v), self.p2

# ── Exact SPECTRE Z[1/sqrt(2)] Dyadic Engine (sp_gates.odin / sp_dephase.odin) ─
SP_PRIME_STRIDES = (37, 73, 19, 101)
SP_ALIAS_STRIDES = (64, 128, 64, 128)

def sp_grover_n4_dephase(gamma_q8: int, bad_pow2: bool = False):
    N_TRAJ = 256
    strides = SP_ALIAS_STRIDES if bad_pow2 else SP_PRIME_STRIDES
    p2_exp = (8, 12, 16, 20)
    num = [0, 0, 0, 0]
    den = [N_TRAJ * (1 << p) for p in p2_exp]
    viols = 0
    for traj in range(N_TRAJ):
        amp = [0] * 16
        amp[0] = 1
        p2 = 0
        carry = [(traj * strides[q]) & 255 for q in range(4)]
        # H^4
        for q in range(4):
            step = 1 << q
            nxt = [0] * 16
            for i in range(16):
                if (i & step) == 0:
                    u, v = amp[i], amp[i | step]
                    nxt[i], nxt[i | step] = u + v, u - v
            amp = nxt; p2 += 1
        while p2 >= 2 and all((a & 1) == 0 for a in amp):
            amp = [a >> 1 for a in amp]; p2 -= 2
        for it in range(4):
            amp[15] = -amp[15]
            sa = sum(amp)
            amp = [sa - 8 * a for a in amp]
            p2 += 6
            while p2 >= 2 and all((a & 1) == 0 for a in amp):
                amp = [a >> 1 for a in amp]; p2 -= 2
            if gamma_q8 > 0:
                for q in range(4):
                    acc = carry[q] + gamma_q8
                    if acc >= 256:
                        step = 1 << q
                        for i in range(16):
                            if i & step:
                                amp[i] = -amp[i]
                    carry[q] = acc & 255
            if sum(a * a for a in amp) != (1 << p2):
                viols += 1
            n_it = amp[15] * amp[15]
            d_it = 1 << p2
            exp_d = 1 << p2_exp[it]
            if d_it <= exp_d:
                num[it] += n_it * (exp_d // d_it)
            else:
                num[it] += n_it // (d_it // exp_d)
    return {"gamma_q8": gamma_q8, "bad_pow2": bad_pow2, "norm_viols": viols, "num": num, "den": den}

# ── Exact GF(2) Solver & Irreducible MUS Dual Core (quantum_mind_ocellus) ──
def gf2_solve_or_dual(rows, rhs):
    pivots = {}
    for i, (a, b) in enumerate(zip(rows, rhs)):
        b &= 1
        comb = 1 << i
        while a:
            p = a.bit_length() - 1
            if p in pivots:
                pa, pb, pcomb = pivots[p]
                a ^= pa; b ^= pb; comb ^= pcomb
            else:
                pivots[p] = (a, b, comb)
                break
        if a == 0 and b == 1:
            return ("UNSAT", 0, comb)
    x = 0
    for p in sorted(pivots.keys()):
        pa, pb, _ = pivots[p]
        if ((pa & x).bit_count() & 1) != pb:
            x |= (1 << p)
    return ("SAT", x, 0)
