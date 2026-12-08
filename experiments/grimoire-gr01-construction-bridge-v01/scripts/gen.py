"""GR-01 case generator: envelopes and, separately, gold programs.

It holds its own lexicon and its own semantic specification of each sentence shape. It does not
read the construction registry or call the transducer.

usage: python -I gen.py SEED OUT_DIR
Writes dev-a (known shapes, seen entities) and dev-b (all strata, plus R1 twins).
"""
import hashlib
import json
import os
import random
import sys

SEEN_P, NEW_P = ["Alice", "Bob"], ["Carol", "Dana"]
SEEN_O, NEW_O = ["Key", "Box"], ["Map", "Coin"]
IDS = {"Alice": "alice", "Bob": "bob", "Carol": "carol", "Dana": "dana", "Agent7": "agent7",
       "Key": "key1", "Box": "box1", "Map": "map1", "Coin": "coin1"}
CONCEPTS = {"courier": "Courier", "key": "Key"}
VERBS = {"owns": "finite", "own": "base", "owned": "participle"}
MARKERS = {"if", "believes", "might", "must", "before"}


def occurrences(words):
    out = []
    for i, w in enumerate(words):
        low = w.lower()
        o = {"id": "o%03d" % i, "from": i, "to": i + 1, "anchor": None, "category": None,
             "provenance": "synthetic:r0"}
        noun = i > 0 and words[i - 1].lower() in ("a", "every") and low in CONCEPTS
        if noun or (low == "courier"):
            o.update(category="concept", concepts=[CONCEPTS[low]])
        elif w in IDS:
            o.update(category="entity", entities=[IDS[w]])
        elif low in VERBS:
            o.update(category="predicate", predicates=["OWNS@1"],
                     anchor={"lemma": "own", "form": VERBS[low]})
        else:
            lemma = {"is": "be", "does": "do"}.get(low, low)
            o["anchor"] = {"lemma": lemma}
            if low in MARKERS:
                o["anchor"]["class"] = "unsupported-marker"
        out.append(o)
    return out


def envelope(sid, text, regime="R0"):
    words = text.split(" ")
    tokens, at = [], 0
    for i, w in enumerate(words):
        tokens.append({"i": i, "start": at, "end": at + len(w)})
        at += len(w) + 1
    return {"schema": "grimoire.gr01.envelope.v1",
            "source": {"id": sid, "text": text, "sha256": hashlib.sha256(text.encode()).hexdigest()},
            "tokens": tokens, "occurrences": occurrences(words), "completeness": "complete",
            "provenance": {"regime": regime, "producer": "gr01-gen", "version": 1}}


# ----- semantic specification -----
def owns(s, o):
    s = s if s.startswith("$") else "(ref %s)" % IDS[s]
    o = o if o.startswith("$") else "(ref %s)" % IDS[o]
    return "(rel OWNS@1 (owner %s) (property %s))" % (s, o)


def isa(s, c):
    return "(type %s %s)" % (s if s.startswith("$") else "(ref %s)" % IDS[s], c)


def neg(p):
    return "(not %s)" % p


def both(a, b, w="and"):
    return "(%s %s %s)" % (w, a, b)


def every(var, body, dom="Couriers"):
    return "(forall %s %s %s)" % (var, dom, body)


def some(var, body, dom="Keys"):
    return "(exists %s %s %s)" % (var, dom, body)


def find(body):
    return "(find $q Couriers %s)" % body


A, Q, F = "ASSERT_PROPOSAL", "ASK", "FIND"

# name -> (kind of arguments, function(args) -> (text, [(act, program), ...]))
KNOWN = {
    "active": ("so", lambda s, o: ("%s owns %s ." % (s, o), [(A, owns(s, o))])),
    "passive": ("so", lambda s, o: ("%s is owned by %s ." % (o, s), [(A, owns(s, o))])),
    "category": ("s", lambda s: ("%s is a Courier ." % s, [(A, isa(s, "Courier"))])),
    "not-category": ("s", lambda s: ("%s is not a Courier ." % s, [(A, neg(isa(s, "Courier")))])),
    "negation": ("so", lambda s, o: ("%s does not own %s ." % (s, o), [(A, neg(owns(s, o)))])),
    "ask": ("so", lambda s, o: ("Does %s own %s ?" % (s, o), [(Q, owns(s, o))])),
    "who": ("o", lambda o: ("Who owns %s ?" % o, [(F, find(owns("$q", o)))])),
    "identity": ("s", lambda s: ("%s and Agent7 refer to the same registered identity ." % s,
                                 [(A, "(equal (ref %s) (ref agent7))" % IDS[s])])),
    "object-and": ("soo", lambda s, o, p: ("%s owns %s and %s ." % (s, o, p),
                                           [(A, both(owns(s, o), owns(s, p)))])),
    "object-or": ("soo", lambda s, o, p: ("%s owns %s or %s ." % (s, o, p),
                                          [(A, both(owns(s, o), owns(s, p), "or"))])),
    "every-some": ("", lambda: ("Every courier owns a key .",
                                [(A, every("$c", some("$k", owns("$c", "$k"))))])),
    "wide-exists": ("", lambda: ("There is a key that every courier owns .",
                                 [(A, some("$k", every("$c", owns("$c", "$k"))))])),
}

NOVEL = {
    "neg-object-and": ("soo", lambda s, o, p: ("%s does not own %s and %s ." % (s, o, p),
                                               [(A, neg(both(owns(s, o), owns(s, p))))])),
    "passive-agent-or": ("sso", lambda s, t, o: ("%s is owned by %s or %s ." % (o, s, t),
                                                 [(A, both(owns(s, o), owns(t, o), "or"))])),
    "clause-and": ("soso", lambda s, o, t, p: ("%s owns %s and %s owns %s ." % (s, o, t, p),
                                               [(A, both(owns(s, o), owns(t, p)))])),
    "clause-or-passive": ("soso", lambda s, o, t, p: (
        "%s owns %s or %s is owned by %s ." % (s, o, p, t),
        [(A, both(owns(s, o), owns(t, p), "or"))])),
    "vp-and-category": ("so", lambda s, o: ("%s is a Courier and owns %s ." % (s, o),
                                            [(A, both(isa(s, "Courier"), owns(s, o)))])),
    "every-not": ("o", lambda o: ("Every courier does not own %s ." % o,
                                  [(A, every("$c", neg(owns("$c", o))))])),
    "ask-every-some": ("", lambda: ("Does every courier own a key ?",
                                    [(Q, every("$c", some("$k", owns("$c", "$k"))))])),
    "who-not": ("o", lambda o: ("Who does not own %s ?" % o, [(F, find(neg(owns("$q", o))))])),
    "who-object-or": ("oo", lambda o, p: ("Who owns %s or %s ?" % (o, p),
                                          [(F, find(both(owns("$q", o), owns("$q", p), "or")))])),
    "every-object-and": ("oo", lambda o, p: ("Every courier owns %s and %s ." % (o, p),
                                             [(A, every("$c", both(owns("$c", o), owns("$c", p))))])),
    "not-some": ("s", lambda s: ("%s does not own a key ." % s,
                                 [(A, neg(some("$k", owns(s, "$k"))))])),
    "passive-by-every": ("o", lambda o: ("%s is owned by every courier ." % o,
                                         [(A, every("$c", owns("$c", o)))])),
}

# Finite verb after a coordinated negation. English gives one reading.
PROBE = {
    "neg-then-finite": ("soo", lambda s, o, p: ("%s does not own %s and owns %s ." % (s, o, p),
                                                [(A, both(neg(owns(s, o)), owns(s, p)))])),
}


def fill(kind, rng, people, objects):
    s = rng.sample(people, len(people))
    o = rng.sample(objects, len(objects))
    args = []
    for k in kind:
        args.append((s if k == "s" else o).pop())
    return args


def shapes(rng, table, count, people, objects):
    """Unique sentences, cycling through the shapes."""
    out, seen = [], set()
    names = sorted(table)
    i = misses = 0
    while len(out) < count and misses < 500:
        name = names[i % len(names)]
        i += 1
        kind, make = table[name]
        text, programs = make(*fill(kind, rng, people, objects))
        if text in seen:
            misses += 1
            continue
        misses = 0
        seen.add(text)
        out.append((name, text, programs))
    return out


def main(seed, outdir):
    rng = random.Random(seed)
    people, objects = SEEN_P + NEW_P, SEEN_O + NEW_O
    splits = {"dev-a": [], "dev-b": []}

    def add(split, stratum, shape, env, outcome, programs=(), **extra):
        sid = "%s-%04d" % (split, len(splits[split]))
        env["source"]["id"] = sid
        gold = {"id": sid, "stratum": stratum, "shape": shape, "outcome": outcome,
                "programs": [list(p) for p in programs], "twin": None, "operation": None}
        gold.update(extra)
        splits[split].append((env, gold))
        return sid

    for shape, text, programs in shapes(rng, KNOWN, 80, SEEN_P, SEEN_O):
        add("dev-a", "known", shape, envelope("", text), "RESOLVED", programs)
    seen_texts = {e["source"]["text"] for e, _ in splits["dev-a"]}

    for shape, text, programs in shapes(rng, KNOWN, 40, SEEN_P, SEEN_O):
        add("dev-b", "known", shape, envelope("", text), "RESOLVED", programs)
    new = [x for x in shapes(rng, KNOWN, 200, NEW_P, NEW_O) if x[1] not in seen_texts]
    for shape, text, programs in new[:40]:
        add("dev-b", "unseen-entities", shape, envelope("", text), "RESOLVED", programs)
    for s, t in [(a, b) for a in people for b in people if a < b]:
        for x, y in ((s, t), (t, s)):
            add("dev-b", "role-reversal", "reversal", envelope("", "%s owns %s ." % (x, y)),
                "RESOLVED", [(A, owns(x, y))])
    for shape, text, programs in shapes(rng, NOVEL, 60, people, objects):
        add("dev-b", "novel-composition", shape, envelope("", text), "RESOLVED", programs)
    for shape, text, programs in shapes(rng, PROBE, 6, people, objects):
        add("dev-b", "probe", shape, envelope("", text), "RESOLVED", programs)

    for o in objects[:3]:
        env = envelope("", "A key is owned by every courier .")
        env["occurrences"][0]["provenance"] = "synthetic:%s" % o
        add("dev-b", "ambiguous", "scope", env, "AMBIGUOUS",
            [(A, every("$c", some("$k", owns("$c", "$k")))),
             (A, some("$k", every("$c", owns("$c", "$k"))))])
    for shape, text, _ in shapes(rng, {"active": KNOWN["active"]}, 8, people, objects):
        s, _, o, _ = text.split(" ")
        other = rng.choice([p for p in people if p != s])
        env = envelope("", text)
        env["occurrences"][0]["entities"] = [IDS[s], IDS[other]]
        add("dev-b", "ambiguous", "two-references", env, "AMBIGUOUS",
            [(A, owns(s, o)), (A, owns(other, o))])
        env = envelope("", text)
        env["occurrences"][2]["entities"] = []
        add("dev-b", "ambiguous", "missing-reference", env, "UNRESOLVED_REFERENCE")
    for n in (14, 15):
        text = " and ".join(["Alice owns Key"] * n) + " ."
        add("dev-b", "ambiguous", "search-limit", envelope("", text), "INCOMPLETE")

    for s, o in [(a, b) for a in people for b in objects[:2]]:
        for text in ("%s owns %s quickly ." % (s, o), "%s gave %s away ." % (s, o)):
            add("dev-b", "unknown", "unknown-form", envelope("", text), "UNKNOWN_CONSTRUCTION")
        for text in ("%s believes Bob owns %s ." % (s, o), "%s might own %s ." % (s, o)):
            add("dev-b", "unknown", "unsupported", envelope("", text), "UNSUPPORTED_SEMANTIC_TARGET")

    # R1 twins: one declared operation on an active sentence already in dev-b.
    base = [(e, g) for e, g in splits["dev-b"] if g["shape"] == "active"]
    base += [(e, g) for e, g in splits["dev-b"] if g["shape"] == "reversal"][:6]
    ops = ["omit", "empty", "distractor", "competing", "segmentation", "partial"]
    for i, (env, gold) in enumerate(base):
        op = ops[i % len(ops)]
        e = json.loads(json.dumps(env))
        e["provenance"]["regime"] = "R1"
        programs, outcome = [tuple(p) for p in gold["programs"]], "RESOLVED"
        if op == "omit":
            del e["occurrences"][1]
            programs, outcome = [], "UNKNOWN_CONSTRUCTION"
        elif op == "empty":
            e["occurrences"][0]["entities"] = []
            programs, outcome = [], "UNRESOLVED_REFERENCE"
        elif op == "distractor":
            e["occurrences"].append({"id": "x900", "from": 1, "to": 2, "anchor": None,
                                     "category": "concept", "concepts": ["Courier"],
                                     "provenance": "synthetic:r1"})
        elif op == "competing":
            first = e["occurrences"][0]["entities"][0]
            other = "carol" if first != "carol" else "dana"
            e["occurrences"][0]["entities"].append(other)
            programs.append((A, programs[0][1].replace("(ref %s)" % first, "(ref %s)" % other, 1)))
            outcome = "AMBIGUOUS"
        elif op == "segmentation":
            e["occurrences"].append({"id": "x901", "from": 0, "to": 2, "anchor": None,
                                     "category": "entity", "entities": ["agent7"],
                                     "provenance": "synthetic:r1"})
        else:
            e["completeness"] = "partial"
        add("dev-b", "r1", "r1-" + op, e, outcome, programs, twin=gold["id"], operation=op)

    os.makedirs(outdir, exist_ok=True)
    for split, cases in splits.items():
        for suffix, index in (("cases", 0), ("gold", 1)):
            with open(os.path.join(outdir, "%s.%s.jsonl" % (split, suffix)), "w", newline="\n") as f:
                for case in cases:
                    f.write(json.dumps(case[index], sort_keys=True) + "\n")
        print(split, len(cases))


if __name__ == "__main__":
    main(int(sys.argv[1]), sys.argv[2])
