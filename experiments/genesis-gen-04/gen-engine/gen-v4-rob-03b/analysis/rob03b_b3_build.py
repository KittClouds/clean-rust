"""ROB-03B B3 controlled functional instrument (V01). Deterministic; writes worlds + truth.

Each root holds five needs (m obligations, k terms per obligation). Obligations are grouped into
bundles of B = 4 (m is a multiple of 4). For obligation o:
  p_o       primary term
  q_o,j     qualifier terms (k-1 of them)
Documents:
  witness        primaries + qualifiers of the 4 obligations of one bundle (designated strong witness;
                 one per bundle, so an obligation is covered when its bundle is delivered)
  near-miss      primaries + qualifiers of 3 of the 4 obligations (designated context; competes)
  distractor-A   a single primary term + noise (matches the primary only)
  distractor-B   qualifier terms of one obligation without its primary + noise
  decoy          primaries of 6 random obligations, no qualifiers (30 per need)
  background     random primary terms of the root's needs + noise (competes for structural depth)
Query classes (same need, different presentation):
  W1  primary terms only (width m)                         reference, concise
  W2  primary terms, each repeated twice (width 2m)        redundant wording, same information
  W3  primary + qualifiers (width m*k)                     wide necessary information
  W4  W3 + 8 common noise terms (width m*k + 8)            wide with misleading additions
  W3r primary + one qualifier per obligation (width 2m)    reduced necessary information
Noise terms are in-vocabulary and occur in many documents.
"""
import json, random, sys, hashlib
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "instrument"
CONS = "bcfhjkmpqvwxyz"
NOISE = ["alpha", "beta", "gamma", "delta", "epsilon", "theta", "kappa", "sigma"]
NEEDS = [(8, 3), (12, 3), (16, 3), (20, 4), (24, 4)]  # (m obligations, k terms per obligation)
ROOTS = [f"dev{i}" for i in range(1, 5)] + [f"aud{i}" for i in range(1, 5)]


def tok(n):
    s = ""
    for _ in range(4):
        s = CONS[n % len(CONS)] + s
        n //= len(CONS)
    return "z" + s


def build_root(root_idx, rng):
    base = root_idx * 1000
    counter = [0]

    def fresh_term():
        counter[0] += 1
        return tok(base + counter[0])

    docs = []  # list of (text, role, need, obligation)
    truth = {"needs": {}}
    queries = {}
    primaries_all = []
    for ni, (m, k) in enumerate(NEEDS):
        primaries, quals = [], []
        for o in range(m):
            p = fresh_term()
            q = [fresh_term() for _ in range(k - 1)]
            primaries.append(p)
            quals.append(q)
        primaries_all.extend(primaries)
        noise = lambda: " ".join(rng.sample(NOISE, 3))
        wit, nm, dA, dB = [], [], [], []
        B = 4
        for g in range(m // B):
            obl = list(range(g * B, g * B + B))
            ptxt = [t for o in obl for t in [primaries[o]] + quals[o]]
            wit.append(len(docs)); docs.append((" ".join(ptxt + ["alpha", "beta"]), "witness", ni, g))
            for _ in range(6):
                sub = rng.sample(obl, 3)
                ntxt = [t for o in sub for t in [primaries[o]] + quals[o]]
                nm.append(len(docs)); docs.append((" ".join(ntxt + [noise()]), "near_miss", ni, g))
        # omnibus decoys: primaries of six random obligations, no qualifiers (dominate in W1, lose in W3)
        dec = []
        for _ in range(30):
            sub = rng.sample(range(m), 6)
            dec.append(len(docs)); docs.append((" ".join([primaries[o] for o in sub] + [noise()]), "decoy", ni, -1))
        for o in range(m):
            p, q = primaries[o], quals[o]
            dA.append(len(docs)); docs.append((f"{p} {noise()}", "distractorA", ni, o))
            dB.append(len(docs)); docs.append((" ".join(q + [noise()]) if q else noise(), "distractorB", ni, o))
        truth["needs"][str(ni)] = {"m": m, "k": k, "B": B, "witness": wit, "near_miss": nm, "decoy": dec, "distractorA": dA,
                                   "distractorB": dB, "primaries": primaries, "qualifiers": quals}
        W1 = primaries
        W2 = primaries + primaries
        W3 = [t for o in range(m) for t in [primaries[o]] + quals[o]]
        W4 = W3 + NOISE[:8]
        W3r = [t for o in range(m) for t in [primaries[o], quals[o][0]]]  # reduced necessary: one qualifier
        queries[str(ni)] = {"W1": W1, "W2": W2, "W3": W3, "W3r": W3r, "W4": W4}
    # background: 40 documents with random primary terms from the whole root plus noise
    for b in range(40):
        pick = rng.sample(primaries_all, rng.choice([1, 2, 3]))
        docs.append((" ".join(pick + [noise_pick(rng)]), "background", -1, -1))
    return docs, truth, queries


def noise_pick(rng):
    return " ".join(rng.sample(NOISE, 3))


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    worlds, truths = [], {}
    for ri, root in enumerate(ROOTS):
        rng = random.Random(20261203 + ri)
        docs, truth, queries = build_root(ri, rng)
        qlist = []
        for ni, (m, k) in enumerate(NEEDS):
            for cls in ["W1", "W2", "W3r", "W3", "W4"]:
                terms = queries[str(ni)][cls]
                qlist.append({"qid": f"{root}:n{ni}:{cls}", "text": " ".join(terms), "need": ni, "class": cls,
                              "width": len(terms)})
        worlds.append({"world_id": root, "passages": [{"text": d[0]} for d in docs],
                       "queries": [{"qid": q["qid"], "text": q["text"]} for q in qlist],
                       "query_meta": qlist})
        truths[root] = {"passage_roles": [{"role": d[1], "need": d[2], "obligation": d[3]} for d in docs],
                        "needs": truth["needs"]}
    doc = {"schema": "rob03b.b3_worlds/v1", "needs": NEEDS, "roots": ROOTS,
           "worlds": worlds}
    raw = json.dumps(doc, sort_keys=True).encode()
    (OUT / "rob03b_b3_worlds_v01.json").write_bytes(raw)
    (OUT / "rob03b_b3_truth_v01.json").write_text(json.dumps(truths, sort_keys=True, indent=1))
    digest = hashlib.sha256(raw).hexdigest()
    (OUT / "rob03b_b3_worlds_sha256_v01.txt").write_text(f"{digest}  rob03b_b3_worlds_v01.json\n")
    widths = sorted({q["width"] for w in worlds for q in w["query_meta"]})
    print("roots", len(worlds), "queries", sum(len(w["query_meta"]) for w in worlds), "widths", widths, "sha256", digest)


if __name__ == "__main__":
    main()
