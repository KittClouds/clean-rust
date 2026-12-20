# Replays the rob03b_resource.rs query generator (Camp II census) in Python to recover the exact query text.
import re, sys, json
M = (1 << 64) - 1
VOCAB = 50000

class Rng:
    def __init__(self, s): self.s = s & M
    def next(self):
        self.s = (self.s + 0x9E3779B97F4A7C15) & M
        z = self.s
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M
        return z ^ (z >> 31)
    def unit(self):
        return (self.next() >> 11) / float(1 << 53)

def term(n):
    digits = "0123456789abcdefghijklmnopqrstuvwxyz"
    buf = []
    while True:
        buf.append(digits[n % 36]); n //= 36
        if n == 0: break
    return "t" + "".join(reversed(buf))

def sample_id(regime, rng):
    u = rng.unit(); v = float(VOCAB)
    if regime == "ubiquitous": x = int(100 ** u)
    elif regime == "moderate": x = int(100.0 * 50 ** u)
    elif regime == "rare": x = 5000 + int(u * (v - 5000.0))
    else: x = int(v ** u)
    return min(x, VOCAB - 1)

def corpus(docs, length, regime, burst, id_rate, seed):
    rng = Rng(seed); out = []
    for d in range(docs):
        toks = [term(sample_id(regime, rng)) for _ in range(length)]
        if rng.unit() < burst:
            t = term(sample_id(regime, rng))
            for _ in range(4):
                p = rng.next() % length
                toks[p] = t
        if rng.unit() < id_rate:
            p = rng.next() % length
            a = d % 997
            b = (rng.next() % 90) + 10
            toks[p] = f"c{a}-{b}"
        out.append(" ".join(toks))
    return out

def census_query(corp, rng, w):
    d = rng.next() % len(corp)
    words = corp[d].split(" ")
    return " ".join(words[rng.next() % len(words)] for _ in range(w))

def raw_tokens(q):
    return re.findall(r"[a-z0-9_]+", q.lower())  # approximation of tokenize_qps_exact (alnum or _ runs, lowercased)

if __name__ == "__main__":
    regime, seed, ndocs = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
    widths = [int(x) for x in sys.argv[4].split(",")]; nq = int(sys.argv[5])
    corp = corpus(ndocs, 64, regime, 0.1, 0.05, seed)
    rng = Rng(seed ^ 0xCE45_0001)
    rows = []
    for w in widths:
        for q in range(nq):
            text = census_query(corp, rng, w)
            rows.append({"width": w, "q": q, "raw_tokens": len(raw_tokens(text)), "words": w,
                         "query_sha256_prefix": __import__("hashlib").sha256(text.encode()).hexdigest()[:16]})
    print(json.dumps(rows))
