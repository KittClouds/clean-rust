"""Independent checker for dioscuri. Usage: python -I -B verify_dioscuri.py RUN_DIR [BOXED.json]

Shares no code with the hunt. It rolls the pokes by itself, has its own versions of two dozen functions, takes their prints from those,
and looks them up: each must be the print that the hunt gave the function of the house, bit for bit. Then it sorts the functions into
groups again from the bare prints, and counts again."""
import json, math, sys
from collections import defaultdict
from itertools import permutations
from pathlib import Path

M32, M64, OWN = 0xFFFFFFFF, (1 << 64) - 1, 18
bad, checks = [], 0
def same(what, a, b):
    global checks
    checks += 1
    if a != b: bad.append(f"{what}: {str(a)[:90]} and {str(b)[:90]}")

# ---- pokes ----
def stir(x):
    z = (x + 0x9E3779B9) & M32
    z = (z ^ z >> 16) * 0x85EBCA6B & M32
    z = (z ^ z >> 13) * 0xC2B2AE35 & M32
    return z ^ z >> 16
def dice(seed):
    a, b, c, n = stir(seed), stir(seed ^ 0x9E3779B9), seed, 1
    first = 15
    while True:
        x = (a + b + n) & M32
        n = (n + 1) & M32
        a, b, c = b ^ b >> 9, (c + (c << 3)) & M32, (((c << 21 | c >> 11) & M32) + x) & M32
        if first: first -= 1
        else: yield x
def pokes(seed, count, words=()):
    d = dice((seed ^ OWN * 0x9E3779B9) & M32)
    rows = []
    for _ in range(count):
        row = [0] * 8
        for c in range(8):
            v = next(d) << 32
            v |= next(d)
            k = next(d) * 8 >> 32
            if k == 4: v &= 15
            elif k == 5: v = 1 << (v & 63) | 1 << (v >> 6 & 63)
            elif k == 6: v = (M64 if v & 1 else 0) ^ (v >> 1 & 3) ^ ((v >> 3 & 1) << (63 >> (v >> 4 & 3)))
            elif k == 7: v = (row[c - 1] + (v & 3)) & M64 if c else v & 255
            row[c] = v
        rows.append(row)
    j = 0
    for w in words:
        for e in (-1, 0, 1):
            for c in range(8): rows[j][c] = w + e; j += 1
    return rows

# ---- prints ----
WIDTH = {"u8": 8, "u16": 16, "u32": 32, "u64": 64, "i8": 8, "i16": 16, "i32": 32, "i64": 64, "int": 64, "uint": 64, "bool": 1}
def fold(h, v):
    z = (h ^ v) * 0xBF58476D1CE4E5B9 & M64
    z = (z ^ z >> 27) * 0x94D049BB133111EB & M64
    return z ^ z >> 31
def take(v, bits, signed):
    v &= (1 << bits) - 1
    return v - (1 << bits) if signed and v >> bits - 1 else v
def print_of(fn, types, outs, first, second):
    kinds = [(WIDTH[t.lstrip("^")], t.lstrip("^")[0] == "i" and t != "bool", t[0] == "^") for t in types]
    n = len(kinds)
    def through(order, rows):
        h = fold(fold(0x44494F53, n), outs << 8 | OWN)
        for c in range(n):
            bits, signed, cell = kinds[order.index(c)]
            h = fold(h, cell << 9 | signed << 8 | bits)
        for row in rows:
            r = fn(*[take(row[order[i]], kinds[i][0], kinds[i][1]) for i in range(n)])
            for v in r if isinstance(r, tuple) else (r,): h = fold(h, int(v) & M64)
        return h
    best, order = min((through(o, first), k, o) for k, o in enumerate(permutations(range(n))))[::2]
    total = sum(k[0] for k in kinds)
    if total <= 16:
        every = []
        for x in range(1 << total):
            row, at = [0] * 8, 0
            for c in range(n): row[c] = x >> at; at += kinds[order.index(c)][0]
            every.append(row)
        second = every
    return best, through(order, second)

# ---- my own versions ----
def wrap(v, bits=64): return take(v, bits, True)
def finish(x):
    x = (x ^ x >> 30) * 0xBF58476D1CE4E5B9 & M64
    x = (x ^ x >> 27) * 0x94D049BB133111EB & M64
    return x ^ x >> 31
GOLD = 0x9E3779B97F4A7C15
def xorshift(s, steps, bits=64):
    for k in steps: s ^= (s << k if k > 0 else s >> -k) & (1 << bits) - 1
    return s
def cluster(s, c):
    x = (s * 0x9E3779B1 ^ c * 0x85EBCA6B) & M32
    return 1 << ((x ^ x >> 16) & 63)
def anf(t): # each coefficient is the sum over all inputs below it
    b = [t >> i & 1 for i in range(64)]
    for k in range(6): b = [b[i] ^ (b[i ^ 1 << k] if i >> k & 1 else 0) for i in range(64)]
    return sum(v << i for i, v in enumerate(b))
def star(state):
    s = xorshift(state, (-12, 25, -27))
    return s * 0x2545F4914F6CDD1D & M64, s
MINE = [ # the folder and name of one that must be the same, its types, how many answers, my version
    ("act/src", "ac_cbit", ["u16", "u16"], 1, cluster),
    ("act/src", "act_pop64", ["u64"], 1, lambda x: x.bit_count()),
    ("holo_law/src", "abs64", ["i64"], 1, lambda x: wrap(abs(x))),
    ("act_law/src", "abs32", ["i32"], 1, lambda x: wrap(abs(x), 32)),
    ("boundary/src", "bnd_abs_i32_exact", ["i32"], 1, abs),
    ("act_law/src", "mix64", ["u64"], 1, finish),
    ("angelia/src", "mix64", ["u64"], 1, lambda x: finish((x + GOLD) & M64)),
    ("ntt/src", "absorb", ["u64", "u64"], 1, lambda h, w: finish(((h ^ w) + GOLD) & M64)),
    ("arachne/src", "ar_sm64", ["^u64"], 2, lambda s: (finish((s + GOLD) & M64), (s + GOLD) & M64)),
    ("aeon-c1/src", "ae_rng_next", ["^u64"], 2, star),
    ("cbwa-v2/src", "redteam_next", ["^u64"], 2, lambda s: (xorshift(s, (13, -7, 17)),) * 2),
    ("ferryman/src", "lowest", ["u64"], 1, lambda x: (x & -x).bit_length() - 1 if x else 64),
    ("noesis/src", "noe_fnv64_u64", ["u64", "u64"], 1, lambda h, v: (h ^ v) * 0x100000001B3 & M64),
    ("symphonia/src", "gcd", ["u64", "u64"], 1, math.gcd),
    ("attention/src", "attn_isqrt_u64", ["u64"], 1, math.isqrt),
    ("yggdrasil/src", "bit_len", ["u64"], 1, lambda x: x.bit_length()),
    ("camp-fang-a001/src", "fg1_clamp_i64", ["i64", "i64", "i64"], 1, lambda x, lo, hi: lo if x < lo else hi if x > hi else x),
    ("looking-glass-db/src", "directed_group_lower_bound", ["u64", "u64"], 1, lambda a, b: min(a + b, M64)),
    ("mnemosyne-bc01/src", "checked_mul_u64", ["u64", "u64"], 2, lambda a, b: (a * b, 1) if a * b <= M64 else (0, 0)),
    ("nemesis/src", "walsh16", ["u8"], 1, lambda k: sum(((k & i).bit_count() & 1) << i for i in range(16))),
    ("act_law/src", "popcount4", ["u8"], 1, lambda x: x.bit_count()),
    ("docalc/src", "pins6_to_anf", ["u64"], 1, anf),
    ("chrysalis-code/src", "ascii_lower", ["u8"], 1, lambda b: b + 32 if chr(b) in "ABCDEFGHIJKLMNOPQRSTUVWXYZ" else b),
    ("qst/v2", "add", ["u64", "u64"], 1, lambda a, b: (lambda s: s - (2**61 - 1) if s >= 2**61 - 1 else s)((a + b) & M64)),
]

def main():
    run = Path(sys.argv[1])
    raw = json.loads((run / "hunt_raw.json").read_text(encoding="utf-8"))
    boxed = json.loads(Path(sys.argv[2] if len(sys.argv) > 2 else run / "functions.json").read_text(encoding="utf-8"))["functions"]
    about = {f["id"]: f for f in boxed}
    fns = {f["id"]: f for f in raw["fn"]}
    same("the same functions in both files", sorted(about), sorted(fns))
    first, second = pokes(raw["seed"], 4096), pokes(raw["seed"] + 1, len(raw["words"]) * 24 + 4 * 4096, raw["words"])
    at = {(f["folder"], f["name"]): f["id"] for f in boxed}
    known = 0
    folders = {f["folder"] for f in boxed}
    mine = [m for m in MINE if m[0] in folders]
    for folder, name, types, outs, fn in mine:
        h, h2 = print_of(fn, types, outs, first, second)
        f = fns[at[folder, name]]
        same(f"first print of {name}", f["hash"], f"{h:016x}")
        same(f"both prints of {name}", f["levels"][str(OWN)][0], f"{fold(h, h2):016x}")
        known += sum(o["group"] == f["group"] for o in raw["fn"])
    # Sort again.
    groups = defaultdict(list)
    for f in raw["fn"]:
        same("told where it was tried", f["home"] >= 0, bool(f["levels"]))
        if f["home"] < 0: continue
        same("home is the largest", f["home"], max(map(int, f["levels"])))
        mark, tells = f["levels"][str(f["home"])]
        same("speaks", tells, int(f["speaks"] >= 64))
        same("tells", tells, f["tells"])
        if tells: groups[mark].append(f["id"])
        else: same("alone", f["group"], f["id"])
    for mark, ids in groups.items():
        for i in ids: same("group", fns[i]["group"], ids[0])
    # Equal texts with equal types may not be apart.
    text = defaultdict(set)
    for f in raw["fn"]:
        a = about[f["id"]]
        if f["home"] == OWN and f["tells"] and "(" not in a["body"] and not any(w.isupper() and len(w) > 1 for w in a["body"].replace("[", " ").split()): text[a["text"], str(a["args"]), len(a["ret"])].add(f["group"])
    for v in text.values(): same("one text, one group", len(v), 1)
    out = {"checks": checks, "mismatches": len(bad), "own_versions": len(mine), "functions_that_these_explain": known, "groups_of_two_or_more": sum(len(v) > 1 for v in groups.values()), "first_mismatches": bad[:20]}
    (run / "independent_checks.json").write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(f"CHECKS={checks} OWN_VERSIONS={len(mine)} EXPLAIN={known} MISMATCHES={len(bad)}", *bad[:12], sep="\n")
    sys.exit(bool(bad))
if __name__ == "__main__": main()
