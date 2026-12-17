"""BCI-02 Phase A fresh confirmation generator and independent Python references."""
import hashlib
import json
import random
import struct
from fractions import Fraction as F
from pathlib import Path

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "populations"
MASTER = 20261224
SALTS = ("finite", "geometry", "composition", "numerical", "integrated", "named")
SCALE = 1 << 149
PRODUCT = 1 << 298

def rng_for(domain):
    digest = hashlib.sha256(f"{MASTER}:{domain}".encode()).digest()
    return random.Random(int.from_bytes(digest, "big"))

def emit(stream, value):
    stream.write(json.dumps(value, separators=(",", ":"), sort_keys=True) + "\n")

def stream(name, mode="x"):
    if "b" in mode:
        return (OUT / name).open(mode)
    return (OUT / name).open(mode, encoding="utf-8", newline="\n")

def feasible(images, masks, context):
    return sum(1 << y for y in {y for y, mask in zip(images, masks) if not mask & context})

def finite():
    r = rng_for("finite")
    with stream("finite.jsonl") as inp, stream("finite-expected.jsonl") as ref:
        for model in range(64):
            images = [r.randrange(16) for _ in range(16)]
            masks = [r.randrange(256) for _ in range(16)]
            masks[0], masks[1], masks[2] = 0, 1, 3
            toggles = [r.randrange(8) for _ in range(64)]
            emit(inp, dict(model=model, images=images, masks=masks, toggles=toggles))
            contexts = [feasible(images, masks, c) for c in range(256)]
            current = 255
            changes = []
            for bit in toggles:
                current ^= 1 << bit
                changes.append(feasible(images, masks, current))
            emit(ref, dict(model=model, contexts=contexts, changes=changes))

def composition():
    r = rng_for("composition")
    with stream("composition.jsonl") as inp, stream("composition-expected.jsonl") as ref:
        for case in range(4096):
            f = [r.randrange(16) for _ in range(16)]
            g = [r.randrange(16) for _ in range(16)]
            if case % 8 == 0:
                f = [x % 4 for x in f]
            a = [r.randrange(16) for _ in range(16)]
            b = [r.randrange(16) for _ in range(16)]
            images = [g[f[z]] for z in range(16)]
            masks = [a[z] | (b[f[z]] << 4) for z in range(16)]
            contexts = [feasible(images, masks, c) for c in range(256)]
            minimal = []
            for y in range(16):
                fiber = set(m for image, m in zip(images, masks) if image == y)
                minimal.append(sorted(m for m in fiber if not any(n != m and n & m == n for n in fiber)))
            emit(inp, dict(case=case, f=f, g=g, a=a, b=b))
            emit(ref, dict(case=case, images=images, masks=masks, minimal=minimal, contexts=contexts))

def hull(points):
    p = sorted(set(points))
    if len(p) <= 1:
        return p
    def cross(a, b, c):
        return (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])
    def half(seq):
        h = []
        for v in seq:
            while len(h) >= 2 and cross(h[-2], h[-1], v) <= 0:
                h.pop()
            h.append(v)
        return h
    return half(p)[:-1] + half(p[::-1])[:-1]

def polygon(rows):
    poly = [(F(-2), F(-2)), (F(2), F(-2)), (F(2), F(2)), (F(-2), F(2))]
    for a, b, c in rows:
        if not poly:
            break
        out = []
        for p, q in zip(poly, poly[1:] + poly[:1]):
            u, v = a*p[0]+b*p[1]-c, a*q[0]+b*q[1]-c
            if u <= 0:
                out.append(p)
            if (u < 0 < v) or (v < 0 < u):
                t = u / (u-v)
                out.append((p[0]+t*(q[0]-p[0]), p[1]+t*(q[1]-p[1])))
        poly = hull(out)
    return [[str(x), str(y)] for x, y in hull(poly)]

def geometry():
    r = rng_for("geometry")
    with stream("geometry.jsonl") as inp, stream("geometry-expected.jsonl") as ref:
        for model in range(48):
            rows = [[r.randrange(-2, 3), r.randrange(-2, 3), r.randrange(-3, 5)] for _ in range(8)]
            if model % 4 == 0:
                rows[0] = rows[1] = [1, 0, 0]
            changes = [r.randrange(8) for _ in range(32)]
            live = 0
            for i in changes:
                live ^= 1 << i
            active = 0
            expected = []
            for i in changes:
                active ^= 1 << i
                expected.append(polygon([row for j, row in enumerate(rows) if active >> j & 1]))
            emit(inp, dict(model=model, rows=rows, changes=changes))
            emit(ref, dict(model=model, polygons=expected))

def decode(bits):
    e, m = (bits >> 23) & 255, bits & 0x7fffff
    if e == 255:
        raise ValueError("nonfinite")
    value = m if e == 0 else ((1 << 23) | m) << (e-1)
    return -value if bits >> 31 else value

def rounded(z):
    sign, a = (0x80000000 if z < 0 else 0), abs(z)
    if not a:
        return 0
    shift = max(149, a.bit_length()-24)
    k, rem = divmod(a, 1 << shift)
    half = 1 << (shift-1)
    k += rem > half or (rem == half and bool(k & 1))
    if k == 1 << 24:
        k >>= 1
        shift += 1
    if shift == 149 and k < 1 << 23:
        return sign | k
    exponent = shift - 148
    return sign | 0x7f800000 if exponent >= 255 else sign | (exponent << 23) | (k-(1 << 23))

def numerical_reference(q, x, Q, X):
    a, b, c, d = [list(map(decode, v)) for v in (q, x, Q, X)]
    dx = sum(abs(v-w) for v, w in zip(b, d))
    dq = sum(abs(v-w) for v, w in zip(a, c))
    old = sum(v*w for v, w in zip(a, b))
    new = sum(v*w for v, w in zip(c, d))
    u = max(map(abs, a))*dx + max(map(abs, d))*dq
    v = max(map(abs, c))*dx + max(map(abs, b))*dq
    bound = min(u, v)
    assert abs(new-old) <= bound
    lo, hi = rounded(old-bound), rounded(old+bound)
    interval = None if (lo & 0x7f800000) == 0x7f800000 or (hi & 0x7f800000) == 0x7f800000 else [lo, hi]
    return dict(dx=str(dx), dq=str(dq), old=str(old), new=str(new), bound=str(bound),
                delivered=rounded(new), interval=interval)

def numerics():
    r = rng_for("numerical")
    edges = [0, 0x80000000, 1, 0x80000001, 0x007fffff, 0x00800000,
             0x3f800000, 0x3f800001, 0x7f7fffff, 0xff7fffff]
    def value(edge=False):
        if edge:
            return r.choice(edges)
        # Exactly representable small binary32 values.
        return struct.unpack("<I", struct.pack("<f", r.randrange(-4096, 4097)/256))[0]
    def mutate(v, edge=False):
        result = list(v)
        for _ in range(1 + r.randrange(min(4, len(v)))):
            result[r.randrange(len(v))] = value(edge)
        return result
    with stream("numerical.bin", "xb") as data, stream("numerical-index.jsonl") as index, stream("numerical-expected.jsonl") as ref:
        def record(d, kind, model, step, q, x, Q, X, cumulative=None):
            offset = data.tell()
            for v in (q, x, Q, X):
                data.write(struct.pack(f"<{d}I", *v))
            emit(index, dict(d=d, kind=kind, model=model, step=step, offset=offset))
            result = numerical_reference(q, x, Q, X)
            if cumulative is not None:
                result["cumulative"] = cumulative
            emit(ref, result)
            return int(result["bound"])
        for d in (1, 8, 64, 768):
            for i in range(1024):
                edge = i % 8 == 0
                q, x = [value(edge) for _ in range(d)], [value(edge) for _ in range(d)]
                Q = mutate(q, edge) if i % 4 else q
                X = mutate(x, edge) if i % 4 != 1 else x
                record(d, "single", i, 0, q, x, Q, X)
            for model in range(32):
                q0, x0 = [value() for _ in range(d)], [value() for _ in range(d)]
                q, x, path = q0, x0, 0
                for step in range(64):
                    if step == 63 and model % 4 == 0:
                        Q, X = q0, x0
                    else:
                        Q = mutate(q) if step % 3 else q
                        X = mutate(x) if step % 3 != 1 else x
                    part = numerical_reference(q, x, Q, X)
                    path += int(part["bound"])
                    net = int(numerical_reference(q0, x0, Q, X)["bound"])
                    record(d, "history", model, step, q, x, Q, X,
                           dict(path=str(path), net=str(net), selected=str(min(path, net))))
                    q, x = Q, X

def integrated():
    r = rng_for("integrated")
    with stream("integrated.jsonl") as inp, stream("integrated-expected.jsonl") as ref:
        for model in range(64):
            images = [r.randrange(16) for _ in range(16)]
            masks = [r.randrange(256) for _ in range(16)]
            active, allowed = 255, 255
            q = [0x3f800000, 0x40000000]
            x = [0x3f800000, 0xbf800000]
            baseline = 0
            for step in range(128):
                bit = r.randrange(8)
                action = step % 4
                if action == 0:
                    active ^= 1 << bit
                elif action == 1:
                    allowed ^= 1 << bit
                elif action == 2:
                    permutation = list(range(16))
                    r.shuffle(permutation)
                    images = [permutation[y] for y in images]
                else:
                    baseline = step + 1
                Q, X = list(q), list(x)
                if action in (1, 2):
                    Q[r.randrange(2)] = r.choice([0, 0x3f800000, 0x40000000, 0xbf800000])
                    X[r.randrange(2)] = r.choice([0, 0x3f800000, 0x40000000, 0xbf800000])
                transport = numerical_reference(q, x, Q, X)
                emit(inp, dict(model=model, step=step+1, action=action, bit=bit,
                               images=images, masks=masks, active=active, allowed=allowed,
                               q=q, x=x, Q=Q, X=X))
                emit(ref, dict(model=model, generation=step+1, baseline=baseline,
                               frontier=step+1, checked=step+1,
                               feasible=feasible(images, masks, active & allowed),
                               transport=transport))
                q, x = Q, X

def main():
    assert __debug__
    OUT.mkdir(exist_ok=False)
    finite()
    geometry()
    composition()
    numerics()
    integrated()
    named = {
        "scope": "Independent named controls required in addition to generated fixtures",
        "finite": ["last exclusion restored", "alternative witness", "contradiction then restoration",
                   "omitted/retracted/foreign witness", "unavailable evidence"],
        "algebra": ["singular transformation", "equal masks", "incomparable masks",
                    "dominated masks", "no reduction", "cancelled movement with retained labels",
                    "foreign identity", "nonadjacent boundaries", "ancestral identity refusal"],
        "geometry": ["simultaneous redundant deletion", "restoration after premise loss",
                     "empty region", "point", "segment", "negative/missing/foreign multiplier"],
        "numerical": ["requested vs realized", "zero movement", "simultaneous movement",
                      "endpoint cancellation", "path tighter", "rounding jump", "double rounding",
                      "subnormal", "signed zero", "midpoint", "overflow", "finite score wide refusal"],
        "continuity": ["missing tail", "stale baseline", "alternative baseline", "invalid batch",
                       "before staging", "before publication", "after publication",
                       "corrupt bytes", "valid hash wrong semantics", "conflicting duplicate"]
    }
    with stream("named-controls.json") as f:
        emit(f, named)
    manifest = {p.name: {"bytes": p.stat().st_size, "sha256": hashlib.sha256(p.read_bytes()).hexdigest()}
                for p in sorted(OUT.iterdir())}
    with stream("MANIFEST.json") as f:
        emit(f, dict(seed=MASTER, salts={s: hashlib.sha256(f"{MASTER}:{s}".encode()).hexdigest()
                                        for s in SALTS}, files=manifest,
                     generator_sha256=hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
                     note="Named controls are obligations; executed controls require separate candidate receipts."))
    print("Frozen confirmation populations", len(manifest), "files")

if __name__ == "__main__":
    main()
