"""Independent check of ntt-a001. Usage: python -I -B verify_ntt.py <run_dir> [<second_run_dir>]

Standard library only. Uses no transform: every answer is recomputed from its definition with plain
Python integers. Written by the same AI as the Odin code: a second derivation, not an outside review.
"""
import hashlib, json, os, struct, sys
from collections import defaultdict

RUN = sys.argv[1]
data = json.load(open(os.path.join(RUN, "ntt_run_raw.json")))
M = (1 << 64) - 1
P1, P2, Q = 2**64 - 2**32 + 1, 2**64 - 2**34 + 1, 3 * 2**12 + 1
HALF1, HALF12 = P1 // 2, P1 * P2 // 2
checks = failures = 0


def check(name, good, detail=""):
    global checks, failures
    checks += 1
    failures += not good
    print(("PASS " if good else "FAIL ") + name + (f" :: {detail}" if detail != "" else ""))


# ---- constants ----
def prime(n):
    d, s = n - 1, 0
    while d % 2 == 0:
        d, s = d // 2, s + 1
    for a in (2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37):
        x = pow(a, d, n)
        if x not in (1, n - 1) and not any((x := x * x % n) == n - 1 for _ in range(s - 1)):
            return False
    return True


def prime_factors(n):
    f, p = set(), 2
    while p * p <= n:
        while n % p == 0:
            f.add(p)
            n //= p
        p += 1
    return f | ({n} if n > 1 else set())


check("the three moduli are prime", all(map(prime, (P1, P2, Q))))
check("generators", all(pow(g, (p - 1) // f, p) != 1 for p, g in ((P1, 7), (P2, 10), (Q, 11)) for f in prime_factors(p - 1)))
W1, W2, PSI = pow(7, (P1 - 1) >> 32, P1), pow(10, (P2 - 1) >> 32, P2), 12149
check("roots of unity", W1 == 0x185629DCDA58878C and W2 == 0x805FF23193E9A2A6 and pow(PSI, 64, Q) == Q - 1)
inv = pow(P1, -1, P2)
check("Montgomery and recombination constants", (P2 * 0xFFFFFFFBFFFFFFFF + 1) % 2**64 == 0 and 2**64 % P2 == 0x3FFFFFFFF and 2**128 % P2 == 0x37FFFFFFF1
      and inv == 0xFFFFFFFBAAAAAAAD and inv * 2**64 % P2 == 0xAAAAAAA855555556 and (Q * 12287 + 1) % 65536 == 0 and 2**32 % Q == 10952
      and 64 * 12097 % Q == 1 and 12097 * 65536 // Q == 64512 and PSI * 790 % Q == 1)

# ---- the bare transforms against their definition ----
k = data["kernels"]
rev = lambda i, bits: int(format(i, f"0{bits}b")[::-1], 2)


def value_at(a, x, p):
    v = 0
    for c in reversed(a):
        v = (v * x + c) % p
    return v


w1, w2, psi1 = pow(W1, 2**28, P1), pow(W2, 2**28, P2), pow(W1, 2**27, P1)
a = k["input"]
check("forward transforms, P1 and P2, in bit-reversed order", k["dif_p1"] == [value_at(a, pow(w1, rev(i, 4), P1), P1) for i in range(16)]
      and k["dif_p2"] == [value_at(a, pow(w2, rev(i, 4), P2), P2) for i in range(16)])
check("negacyclic transforms, P1 and 12289", k["negacyclic_p1"] == [value_at(a, pow(psi1, 2 * rev(i, 4) + 1, P1), P1) for i in range(16)]
      and [v % Q for v in k["negacyclic_q"]] == [value_at(k["input_q"], pow(PSI, 2 * rev(i, 6) + 1, Q), Q) for i in range(64)]
      and max(k["negacyclic_q"]) < 4 * Q)


# ---- receipts ----
def mix(z):
    z = (z ^ z >> 30) * 0xBF58476D1CE4E5B9 & M
    z = (z ^ z >> 27) * 0x94D049BB133111EB & M
    return z ^ z >> 31


absorb = lambda h, w: mix((h ^ w) + 0x9E3779B97F4A7C15 & M)


def digest(words):
    h = [0x243F6A8885A308D3, 0x13198A2E03707344, 0xA4093822299F31D0, 0x082EFA98EC4E6C89]
    for i, w in enumerate(words):
        x = (h[i & 3] ^ w) * 0x9E3779B97F4A7C15 & M
        h[i & 3] = x ^ x >> 32
    root = len(words)
    for x in h:
        root = absorb(root, x)
    return root


one = lambda v: [x & M for x in v]
two = lambda v: [part for x in v for part in (x & M, x >> 64 & M)]


def words16(v):
    return list(struct.unpack("<16Q", struct.pack("<64H", *v)))


raw = open(os.path.join(RUN, "ntt_snapshot.bin"), "rb").read()
magic, version, count, start, last = struct.unpack_from("<QIIQQ", raw)
check("snapshot header and SHA-256", raw[:8] == b"NTSNAP01" and version == 1 and len(raw) == 64 + 64 * count
      and hashlib.sha256(raw[:-32]).digest() == raw[-32:])
receipts, root, sound = [], start, True
for i in range(count):
    piece = raw[32 + 64 * i:96 + 64 * i]
    w = struct.unpack("<8Q", piece)
    for j in (0, 1, 2, 3, 4, 6, 7):
        root = absorb(root, w[j])
    r = dict(zip("result aux lo hi epoch root n muls mode status flags".split(), struct.unpack("<6QIIBBB5x", piece)))
    sound &= r["root"] == root and r["epoch"] == i + 1 and piece[59:] == bytes(5)
    receipts.append(r)
check("receipt chain", sound and root == last and count == len(data["tour"]), f"receipts={count}")

STATUS = ["", "OK_EXACT_GOLDILOCKS", "OK_EXACT_CRT2", "OK_MODULAR_RING", "OK_DIRECT_FASTPATH", "REFUSED_OVERFLOW", "REFUSED_INVALID_SIZE",
          "REFUSED_NON_INVERTIBLE", "REFUSED_DIV_BY_ZERO"]
MODE = dict(cyclic=1, linear=1, negacyclic=2, fir=3, correlation=4, hankel=5, poly_inv=6, divmod=6, multipoint=7, bigint=8, swifft=9)


# ---- every call of the tour, redone ----
def product(x, y):
    z = [0] * (len(x) + len(y) - 1)
    for i, u in enumerate(x):
        for j, v in enumerate(y):
            z[i + j] += u * v
    return z


def wrapped(z, n, sign):
    out = [0] * n
    for i, v in enumerate(z):
        out[i % n] += v if i < n or sign > 0 else -v
    return out


def trimmed(a):
    a = list(a)
    while a and a[-1] % P1 == 0:
        a.pop()
    return a


l1 = lambda v: sum(map(abs, v))
power_of_two = lambda n: n > 0 and n & n - 1 == 0
up = lambda n: 1 << max(n - 1, 0).bit_length()
work = lambda n: 3 * (n // 2) * (n.bit_length() - 1) + 2 * n  # three transforms, one product with scaling

state, KEYS = 0x5357494646543131, []
for _ in range(16):
    key = []
    while len(key) < 64:
        state = state + 0x9E3779B97F4A7C15 & M
        v = mix(state) & 0x3FFF
        if 0 < v < Q:
            key.append(v)
    KEYS.append(key)


def expect(t, r):
    """Checks the recorded answer; returns the status, bound, result, aux, length and (or None) the work for the receipt."""
    op = t["op"]
    if op in ("cyclic", "linear", "negacyclic", "hankel", "correlation"):
        x, y = (t["h"], t["x"][::-1]) if op == "hankel" else (t["y"], [t["x"][-i % 64] for i in range(64)]) if op == "correlation" else (t["x"], t["y"])
        if op in ("cyclic", "negacyclic") and not power_of_two(len(x)):
            return 6, 0, 0, 0, len(x), 0
        n = up(len(x) + len(y) - 1) if op == "linear" else up(len(x)) if op == "hankel" else len(x)
        bound = l1(x) * l1(y)
        if bound > (HALF1 if op == "negacyclic" else HALF12):
            assert t["z"] == []
            return 5, min(bound, 2**128 - 1), 0, 0, n, 0
        z = wrapped(product(x, y), n, -1 if op == "negacyclic" else 1)
        z = z[len(y) - 1:2 * len(y) - 1] if op == "hankel" else z[:len(x) + len(y) - 1] if op == "linear" else z
        if op == "hankel":
            assert z == [sum(t["h"][i + j] * v for j, v in enumerate(t["x"])) for i in range(len(t["x"]))]
        assert z == t["z"]
        both = bound > HALF1
        result, aux = digest(one(z) if op == "negacyclic" else two(z)), absorb(digest(one(x)), digest(one(y)))
        if op == "correlation":
            assert z == [sum(t["x"][i] * t["y"][(i + s) % 64] for i in range(64)) for s in range(64)]
            assert t["xor"] == [sum(t["x"][i] * t["y"][i ^ s] for i in range(64)) for s in range(64)]
            result, aux = z.index(max(z)), max(z) & M
            assert result == t["tau"] and r["flags"] == (z.count(max(z)) > 1)
            assert (max(t["xor"]) == max(z) and t["xor"].index(max(z)) == t["tau"]) == (t["tau"] in (0, 32))
        return 1 + both, bound, result, aux, n, 2 * work(n) + len(z) if both else work(n)
    if op == "fir":
        h, x, at = t["h"], t["x"], 256 * t["push"]
        z = [sum(h[j] * x[i - j] for j in range(min(len(h), i + 1))) for i in range(at, at + 256)]
        assert z == t["z"]
        hop, direct = up(len(h)), len(h) <= 64
        bound = l1(h) * l1(x[max(at - hop, 0):])
        assert bound <= HALF1
        return 4 if direct else 1, bound, digest(one(z)), digest(one(x[at:])), 256 if direct else 2 * hop, 256 * len(h) if direct else None
    if op == "poly_inv":
        b, n = t["b"], t["n"]
        if b[0] % P1 == 0:
            return 7, 0, 0, 0, n, 0
        assert len(t["z"]) == n and max(t["z"]) < P1 and [v % P1 for v in product(b, t["z"])[:n]] == [1] + [0] * (n - 1)
        return 4 if n <= 16 else 3, 0, digest(t["z"]), digest(b), n, None
    if op == "divmod":
        a, b, q, rem = trimmed(t["a"]), trimmed(t["b"]), t["q"], t["r"]
        if not b:
            return 8, 0, 0, 0, len(a), 0
        total = product(q, b) + [0] * len(a)
        for i, v in enumerate(rem):
            total[i] += v
        assert all((v - (a[i] if i < len(a) else 0)) % P1 == 0 for i, v in enumerate(total))
        assert len(rem) <= max(1, len(b) - 1) and max(q + rem) < P1 and all(len(v) == 1 or v[-1] for v in (q, rem))
        direct = min(max(len(a) - len(b) + 1, 0), len(b) - 1) <= 16
        return 4 if direct else 3, 0, absorb(digest(q), digest(rem)), absorb(digest(a), digest(b)), len(a), None
    if op == "multipoint":
        f, x = trimmed(t["f"]), t["x"]
        assert t["z"] == [value_at(f, v, P1) for v in x]
        return 4 if min(len(f), len(x)) <= 32 else 3, 0, digest(t["z"]), absorb(digest(f), digest(x)), len(x), None
    if op == "bigint":
        x, y, z = (int(t[name], 16) for name in "xyz")
        assert z == x * y and (z != 0 or t["z"][0] != "-")
        split = lambda v, bits: [abs(v) >> i & (1 << bits) - 1 for i in range(0, abs(v).bit_length(), bits)]
        lx, ly = split(x, 64), split(y, 64)
        aux = absorb(absorb(digest(lx), digest(ly)), (t["x"][0] == "-") + 2 * (t["y"][0] == "-"))
        result = absorb(digest(split(z, 64)), int(z < 0))
        if min(len(lx), len(ly)) < 512:
            return 4, 0, result, aux, len(lx) + len(ly), len(lx) * len(ly)
        n = up(4 * (len(lx) + len(ly)))
        return 1, sum(split(x, 16)) * sum(split(y, 16)), result, aux, n, work(n)
    if op == "swifft":
        total, aux = [0] * 64, len(t["m"])
        for b, word in enumerate(t["m"]):
            bits = [word >> i & 1 for i in range(64)]
            total = [u + v for u, v in zip(total, wrapped(product(bits, KEYS[b]), 64, -1))]
            aux = absorb(aux, digest(words16(bits)))
        total = [v % Q for v in total]
        assert total == t["z"] and sum(v << 14 * i for i, v in enumerate(total)).to_bytes(112, "little") == bytes(t["packed"])
        n = len(t["m"])
        return 3, 0, digest(words16(total)), aux, 64, (n + 1) * 192 + n * 64 + 64
    raise AssertionError(op)


tally, wrong = defaultdict(int), defaultdict(list)
for i, (t, r) in enumerate(zip(data["tour"], receipts)):
    tally[t["op"]] += 1
    try:
        status, bound, result, aux, n, muls = expect(t, r)
        got = (r["mode"], r["status"], r["lo"] | r["hi"] << 64, r["result"], r["aux"], r["n"])
        assert got == (MODE[t["op"]], status, bound, result, aux, n), f"receipt {got}"
        assert t["status"] == STATUS[status] and (muls is None or muls == r["muls"]), f"work {muls} {r['muls']}"
    except (AssertionError, IndexError, ValueError) as e:
        wrong[t["op"]].append((i, str(e)[:160]))
for op, n in tally.items():
    check(f"{op}: answers, routes and receipts", not wrong[op], f"calls={n}" + (f" wrong={wrong[op][:3]}" if wrong[op] else ""))

# ---- the gate counts, as reported ----
g = data["gates"]
check("gate counts", all(data["pass"]) and all(g["G1"][name] == 0 for name in ("reduce_bad", "mul_bad", "unreduced_bad", "p2_bad", "harvey_bad"))
      and g["G1"]["largest_u16"] < 4 * Q and g["G2"]["i32_positive"]["one_prime_wraps"] == 256 and g["G3"]["xor_exact"] == 2 * g["G3"]["signals"]
      and g["G3"]["cyclic_exact"] == 64 * g["G3"]["signals"] and g["G0"]["hot_allocations"] == 0 and g["G6"]["fewest_outputs_changed"] == 64)
largest = P1 * P2 // 2
check("upper limit reached by a real input", any(t["op"] == "cyclic" and r["status"] == 2 and r["lo"] | r["hi"] << 64 == largest for t, r in zip(data["tour"], receipts)))

if len(sys.argv) > 2:
    names = sorted(os.listdir(RUN))
    check("two runs are byte-identical", names == sorted(os.listdir(sys.argv[2])) and all(
        open(os.path.join(RUN, n), "rb").read() == open(os.path.join(sys.argv[2], n), "rb").read() for n in names), " ".join(names))
print(f"ORACLE_VERIFY checks={checks} mismatches={failures}")
sys.exit(failures != 0)
