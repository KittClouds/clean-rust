"""GR-01 terminal population: envelopes and, separately, gold.

Like gen.py it has its own lexicon and semantic specification and never reads the construction
registry or runs the transducer.

usage: python -I gen_terminal.py SEED OUT_DIR DEV_DATA_DIR TEST_SOURCE REGISTRY_JSON
The last three inputs are read only to check novelty and overlap against development.
"""
import hashlib
import json
import os
import random
import re
import sys

SEEN_P, SEEN_O = ["Alice", "Bob", "Carol", "Dana"], ["Key", "Box", "Map", "Coin"]
NEW_P = ["Erin", "Frank", "Grace", "Heidi", "Ivan", "Judy"]
NEW_O = ["Lamp", "Rope", "Drum", "Bell", "Flag", "Ring"]
PEOPLE = SEEN_P + NEW_P + ["Agent7"]
IDS = {n: n.lower() for n in PEOPLE}
IDS.update({n: n.lower() + "1" for n in SEEN_O + NEW_O})
# Concept nouns are lower case, entity names capitalised.
PERSON_C = {"courier": ("Courier", "Couriers"), "guard": ("Guard", "Guards"), "clerk": ("Clerk", "Clerks")}
THING_C = {"key": ("Key", "Keys"), "box": ("Box", "Boxes"), "map": ("Map", "Maps")}
CONCEPTS = dict(PERSON_C, **THING_C)
VERBS = {"owns": "finite", "own": "base", "owned": "participle"}
MARKERS = {"if", "believes", "might", "must", "before"}
A, Q, F = "ASSERT_PROPOSAL", "ASK", "FIND"


def envelope(text, regime="R0"):
    words = text.split(" ")
    tokens, occ, at = [], [], 0
    for i, w in enumerate(words):
        tokens.append({"i": i, "start": at, "end": at + len(w)})
        at += len(w) + 1
        low = w.lower()
        o = {"id": "o%03d" % i, "from": i, "to": i + 1, "anchor": None, "category": None,
             "provenance": "synthetic:r0"}
        if w in CONCEPTS:
            o.update(category="concept", concepts=[CONCEPTS[w][0]])
        elif w in IDS:
            o.update(category="entity", entities=[IDS[w]])
        elif low in VERBS:
            o.update(category="predicate", predicates=["OWNS@1"],
                     anchor={"lemma": "own", "form": VERBS[low]})
        else:
            o["anchor"] = {"lemma": {"is": "be", "does": "do"}.get(low, low)}
            if low in MARKERS:
                o["anchor"]["class"] = "unsupported-marker"
        occ.append(o)
    return {"schema": "grimoire.gr01.envelope.v1",
            "source": {"id": "", "text": text, "sha256": hashlib.sha256(text.encode()).hexdigest()},
            "tokens": tokens, "occurrences": occ, "completeness": "complete",
            "provenance": {"regime": regime, "producer": "gr01-gen-terminal", "version": 1}}


def skeleton(text):
    """Lemma sequence with names and nouns erased. One construction tree gives one skeleton."""
    out, previous = [], ""
    for w in text.split():
        low = w.lower()
        noun = low in CONCEPTS and (w == low or previous in ("a", "every"))
        previous = low
        if noun:
            out.append("C")
        elif w in IDS or w[:1].isupper() and low not in ("a", "every", "there", "who", "does"):
            out.append("E")
        else:
            out.append({"is": "be", "does": "do", "owns": "own", "owned": "own"}.get(low, low))
    return " ".join(out)


# ----- semantics -----
def ref(x):
    return x if x.startswith("$") else "(ref %s)" % IDS[x]


def owns(s, o):
    return "(rel OWNS@1 (owner %s) (property %s))" % (ref(s), ref(o))


def isa(s, c):
    return "(type %s %s)" % (ref(s), CONCEPTS[c][0])


def NOT(p):
    return "(not %s)" % p


def AND(a, b):
    return "(and %s %s)" % (a, b)


def OR(a, b):
    return "(or %s %s)" % (a, b)


def ALL(v, c, p):
    return "(forall %s %s %s)" % (v, CONCEPTS[c][1], p)


def SOME(v, c, p):
    return "(exists %s %s %s)" % (v, CONCEPTS[c][1], p)


def FIND(p):
    return "(find $q Couriers %s)" % p


# Shape: (argument kinds, function -> (text, programs)). s: person, o: thing, c: person noun,
# k: thing noun.
KNOWN = {
    "category": ("sc", lambda s, c: ("%s is a %s ." % (s, c), [(A, isa(s, c))])),
    "not-category": ("sc", lambda s, c: ("%s is not a %s ." % (s, c), [(A, NOT(isa(s, c)))])),
    "negation": ("so", lambda s, o: ("%s does not own %s ." % (s, o), [(A, NOT(owns(s, o)))])),
    "ask": ("so", lambda s, o: ("Does %s own %s ?" % (s, o), [(Q, owns(s, o))])),
    "who": ("o", lambda o: ("Who owns %s ?" % o, [(F, FIND(owns("$q", o)))])),
    "identity": ("ss", lambda s, t: ("%s and %s refer to the same registered identity ." % (s, t),
                                     [(A, "(equal %s %s)" % (ref(s), ref(t)))])),
    "object-and": ("soo", lambda s, o, p: ("%s owns %s and %s ." % (s, o, p),
                                           [(A, AND(owns(s, o), owns(s, p)))])),
    "object-or": ("soo", lambda s, o, p: ("%s owns %s or %s ." % (s, o, p),
                                          [(A, OR(owns(s, o), owns(s, p)))])),
    # Exposed in development (the A4 finding): regression evidence only.
    "neg-then-finite": ("soo", lambda s, o, p: ("%s does not own %s and owns %s ." % (s, o, p),
                                                [(A, AND(NOT(owns(s, o)), owns(s, p)))])),
}
ACTIVE = lambda s, o: ("%s owns %s ." % (s, o), [(A, owns(s, o))])
PASSIVE = lambda s, o: ("%s is owned by %s ." % (o, s), [(A, owns(s, o))])
EVERY_SOME = lambda c, k: ("Every %s owns a %s ." % (c, k), [(A, ALL("$c", c, SOME("$k", k, owns("$c", "$k"))))])
WIDE = lambda c, k: ("There is a %s that every %s owns ." % (k, c),
                     [(A, SOME("$k", k, ALL("$c", c, owns("$c", "$k"))))])

# Compositions that appear in no development sentence. Checked mechanically below.
NOVEL = {
    "neg-object-or": ("soo", lambda s, o, p: ("%s does not own %s or %s ." % (s, o, p),
                                              [(A, NOT(OR(owns(s, o), owns(s, p))))])),
    "passive-agent-and": ("sso", lambda s, t, o: ("%s is owned by %s and %s ." % (o, s, t),
                                                  [(A, AND(owns(s, o), owns(t, o)))])),
    "clause-or-negation": ("soso", lambda s, o, t, p: (
        "%s owns %s or %s does not own %s ." % (s, o, t, p),
        [(A, OR(owns(s, o), NOT(owns(t, p))))])),
    "passive-clause-and": ("soso", lambda s, o, t, p: (
        "%s is owned by %s and %s is owned by %s ." % (o, s, p, t),
        [(A, AND(owns(s, o), owns(t, p)))])),
    "neg-clause-and": ("soso", lambda s, o, t, p: (
        "%s does not own %s and %s does not own %s ." % (s, o, t, p),
        [(A, AND(NOT(owns(s, o)), NOT(owns(t, p))))])),
    "neg-clause-then-clause": ("soso", lambda s, o, t, p: (
        "%s does not own %s and %s owns %s ." % (s, o, t, p),
        [(A, AND(NOT(owns(s, o)), owns(t, p)))])),
    "not-category-and-active": ("sco", lambda s, c, o: (
        "%s is not a %s and owns %s ." % (s, c, o), [(A, AND(NOT(isa(s, c)), owns(s, o)))])),
    "active-and-not-category": ("soc", lambda s, o, c: (
        "%s owns %s and is not a %s ." % (s, o, c), [(A, AND(owns(s, o), NOT(isa(s, c))))])),
    "passive-and-active": ("sso", lambda s, t, o: (
        "%s is owned by %s and owns %s ." % (s, t, o), [(A, AND(owns(t, s), owns(s, o)))])),
    "who-passive": ("s", lambda s: ("Who is owned by %s ?" % s, [(F, FIND(owns(s, "$q")))])),
    "who-category-and": ("co", lambda c, o: ("Who is a %s and owns %s ?" % (c, o),
                                             [(F, FIND(AND(isa("$q", c), owns("$q", o))))])),
    "ask-object-or": ("soo", lambda s, o, p: ("Does %s own %s or %s ?" % (s, o, p),
                                              [(Q, OR(owns(s, o), owns(s, p)))])),
    "ask-every": ("co", lambda c, o: ("Does every %s own %s ?" % (c, o),
                                      [(Q, ALL("$c", c, owns("$c", o)))])),
    "ask-some": ("sk", lambda s, k: ("Does %s own a %s ?" % (s, k),
                                     [(Q, SOME("$k", k, owns(s, "$k")))])),
    "every-some-or-active": ("cko", lambda c, k, o: (
        "Every %s owns a %s or owns %s ." % (c, k, o),
        [(A, ALL("$c", c, OR(SOME("$k", k, owns("$c", "$k")), owns("$c", o))))])),
    "some-subject": ("co", lambda c, o: ("A %s owns %s ." % (c, o), [(A, SOME("$c", c, owns("$c", o)))])),
    "every-category": ("cd", lambda c, d: ("Every %s is a %s ." % (c, d), [(A, ALL("$c", c, isa("$c", d)))])),
    "some-and-active": ("sko", lambda s, k, o: (
        "%s owns a %s and owns %s ." % (s, k, o),
        [(A, AND(SOME("$k", k, owns(s, "$k")), owns(s, o)))])),
    "wide-entity": ("sk", lambda s, k: ("There is a %s that %s owns ." % (k, s),
                                        [(A, SOME("$k", k, owns(s, "$k")))])),
    "wide-some": ("ck", lambda c, k: ("There is a %s that a %s owns ." % (k, c),
                                      [(A, SOME("$k", k, SOME("$c", c, owns("$c", "$k"))))])),
    "passive-some": ("co", lambda c, o: ("%s is owned by a %s ." % (o, c),
                                         [(A, SOME("$c", c, owns("$c", o)))])),
    "every-passive": ("ks", lambda k, s: ("Every %s is owned by %s ." % (k, s),
                                          [(A, ALL("$k", k, owns(s, "$k")))])),
    "neg-some-and-active": ("sko", lambda s, k, o: (
        "%s does not own a %s and owns %s ." % (s, k, o),
        [(A, AND(NOT(SOME("$k", k, owns(s, "$k"))), owns(s, o)))])),
    "who-not-some": ("k", lambda k: ("Who does not own a %s ?" % k,
                                     [(F, FIND(NOT(SOME("$k", k, owns("$q", "$k")))))])),
}

UNKNOWN = ["{s} owns {o} quickly .", "{s} gave {o} away .", "{s} lends {o} to {t} .",
           "{o} belongs to {s} .", "{s} owns {o} but {t} owns {p} .",
           "Neither {s} nor {t} owns {o} .", "{s} owns {o} instead of {p} ."]
UNSUPPORTED = ["{s} believes {t} owns {o} .", "{s} might own {o} .", "{s} must own {o} .",
               "If {s} owns {o} then {t} owns {p} .", "{s} owns {o} before {t} owns {p} ."]


# "does not X and owns Y": only the verb form says that "not" stops at the first conjunct.
FORM_DECIDED = ("neg-then-finite", "neg-some-and-active")


def operands(program):
    """The two operands of a binary connective."""
    body, depth, start, out = program[1:-1], 0, None, []
    for i, ch in enumerate(body):
        if ch == "(":
            if depth == 0:
                start = i
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                out.append(body[start:i + 1])
    assert len(out) == 2, program
    return out


def fill(kinds, rng, people, objects):
    p, o = rng.sample(people, len(people)), rng.sample(objects, len(objects))
    c = rng.sample(sorted(PERSON_C), 3)
    k = rng.choice(sorted(THING_C))
    out = []
    for kind in kinds:
        if kind == "s":
            out.append(p.pop())
        elif kind == "o":
            out.append(o.pop())
        elif kind in "cd":
            out.append(c.pop())
        else:
            out.append(k)
    return out


def main(seed, outdir, devdir, tests, registry):
    rng = random.Random(seed)
    cases, used = [], set()

    def add(stratum, shape, env, outcome, programs=(), **extra):
        sid = "t-%05d" % len(cases)
        env["source"]["id"] = sid
        gold = {"id": sid, "stratum": stratum, "shape": shape, "outcome": outcome,
                "programs": [list(p) for p in programs], "twin": None, "operation": None,
                "pair": None, "pair_kind": None}
        gold.update(extra)
        cases.append((env, gold))
        return gold

    def draw(kinds, make, people, objects):
        for _ in range(2000):
            args = fill(kinds, rng, people, objects)
            text, programs = make(*args)
            if text not in used:
                used.add(text)
                return args, text, programs
        return None

    def take(stratum, table, count, people, objects):
        names, i, n, dry = sorted(table), 0, 0, 0
        while n < count:
            name = names[i % len(names)]
            i += 1
            got = draw(*table[name], people, objects)
            if got is None:
                dry += 1
                assert dry < 10 * len(names), (stratum, n)
                continue
            _, text, programs = got
            add(stratum, name, envelope(text), "RESOLVED", programs)
            n += 1

    def pairs(stratum, count, people, objects):
        """Active and passive forms of one fact (H1)."""
        combos = [(s, o) for s in people for o in objects if s != o]
        rng.shuffle(combos)
        n = 0
        for s, o in combos:
            if n == count:
                break
            first, second = ACTIVE(s, o), PASSIVE(s, o)
            if first[0] in used or second[0] in used:
                continue
            pid = "%s-eq-%d" % (stratum, n)
            for shape, (text, programs) in (("active", first), ("passive", second)):
                used.add(text)
                add(stratum, shape, envelope(text), "RESOLVED", programs, pair=pid, pair_kind="equivalence")
            n += 1
        assert n == count, (stratum, n)

    # known (200): 9 scope pairs, 30 equivalence pairs, the rest from the other known shapes.
    n = 0
    for c in sorted(PERSON_C):
        for k in sorted(THING_C):
            for shape, (text, programs) in (("every-some", EVERY_SOME(c, k)), ("wide-exists", WIDE(c, k))):
                used.add(text)
                add("known", shape, envelope(text), "RESOLVED", programs,
                    pair="scope-%d" % n, pair_kind="scope")
            n += 1
    pairs("known", 30, SEEN_P + SEEN_O, SEEN_P + SEEN_O)
    take("known", KNOWN, 200 - 18 - 60, SEEN_P, SEEN_O)

    # unseen entities (200)
    pairs("unseen-entities", 30, NEW_P, NEW_O)
    take("unseen-entities", {k: v for k, v in KNOWN.items() if k != "neg-then-finite"}, 140, NEW_P, NEW_O)

    # role reversal (150): 75 pairs, alternating active and passive.
    names = PEOPLE + SEEN_O
    ordered = [(a, b) for a in names for b in names if a < b]
    rng.shuffle(ordered)
    n = 0
    for a, b in ordered:
        if n == 75:
            break
        make = ACTIVE if n % 2 == 0 else PASSIVE
        x, y = make(a, b), make(b, a)
        if x[0] in used or y[0] in used:
            continue
        for text, programs in (x, y):
            used.add(text)
            add("role-reversal", "active" if make is ACTIVE else "passive", envelope(text),
                "RESOLVED", programs, pair="rev-%d" % n, pair_kind="reversal")
        n += 1
    assert n == 75

    take("novel-composition", NOVEL, 200, PEOPLE[:-1], SEEN_O + NEW_O)

    # ambiguous or incomplete (150): 18 scope, 20 search limit, 60 two references, 52 missing.
    for c in sorted(PERSON_C):
        for k in sorted(THING_C):
            for subject, agent in (("a", "every"), ("every", "a")):
                text = "%s %s is owned by %s %s ." % (subject.capitalize(), k, agent, c)
                body = owns("$c", "$k")
                if subject == "a":
                    programs = [(A, ALL("$c", c, SOME("$k", k, body))), (A, SOME("$k", k, ALL("$c", c, body)))]
                else:
                    # every K is owned by a C
                    programs = [(A, ALL("$k", k, SOME("$c", c, body))), (A, SOME("$c", c, ALL("$k", k, body)))]
                used.add(text)
                add("ambiguous", "scope-ambiguity", envelope(text), "AMBIGUOUS", programs)
    n = 0
    while n < 20:
        length = 14 + n % 3
        text = " and ".join("%s owns %s" % (rng.choice(PEOPLE), rng.choice(SEEN_O)) for _ in range(length)) + " ."
        if text not in used:
            used.add(text)
            add("ambiguous", "search-limit", envelope(text), "INCOMPLETE")
            n += 1
    for index in range(112):
        everyone = PEOPLE[:-1] + SEEN_O + NEW_O
        args, text, _ = draw("ss", ACTIVE if index % 2 == 0 else PASSIVE, everyone, SEEN_O)
        s, o = args
        env = envelope(text)
        slot = next(x for x in env["occurrences"] if x.get("entities") == [IDS[s]])
        if index < 60:
            other = rng.choice([p for p in PEOPLE if p not in (s, o)])
            slot["entities"] = [IDS[s], IDS[other]]
            add("ambiguous", "two-references", env, "AMBIGUOUS", [(A, owns(s, o)), (A, owns(other, o))])
        else:
            slot["entities"] = []
            add("ambiguous", "missing-reference", env, "UNRESOLVED_REFERENCE")

    # unknown (100): 55 unknown forms, 45 unsupported.
    for count, templates, shape, outcome in (
            (55, UNKNOWN, "unknown-form", "UNKNOWN_CONSTRUCTION"),
            (45, UNSUPPORTED, "unsupported", "UNSUPPORTED_SEMANTIC_TARGET")):
        n = 0
        while n < count:
            s, t = rng.sample(PEOPLE[:-1], 2)
            o, p = rng.sample(SEEN_O + NEW_O, 2)
            text = templates[n % len(templates)].format(s=s, t=t, o=o, p=p)
            if text not in used:
                used.add(text)
                add("unknown", shape, envelope(text), outcome)
                n += 1
    r0 = len(cases)
    assert r0 == 1000, r0

    # R1 (separately counted): 7 operations, 30 twins each.
    eligible = [(e, g) for e, g in cases if g["outcome"] == "RESOLVED"
                and any(x["category"] == "predicate" for x in e["occurrences"])
                and any(x["category"] == "entity" for x in e["occurrences"])]
    nf = [c for c in eligible if c[1]["shape"] == "neg-then-finite"]
    other = [c for c in eligible if c[1]["shape"] != "neg-then-finite"]
    rng.shuffle(other)
    ops = ["omit", "empty", "distractor", "competing", "segmentation", "partial", "drop-form"]
    plan = []
    for op in ops:
        extra = nf[:10] if op == "drop-form" else []
        for case in extra:
            plan.append((op, case))
        for _ in range(30 - len(extra)):
            plan.append((op, other.pop()))
    for op, (env, gold) in plan:
        e = json.loads(json.dumps(env))
        e["provenance"]["regime"] = "R1"
        programs = [tuple(p) for p in gold["programs"]]
        outcome = "RESOLVED"
        ents = [i for i, x in enumerate(e["occurrences"]) if x["category"] == "entity"]
        preds = [i for i, x in enumerate(e["occurrences"]) if x["category"] == "predicate"]
        if op == "omit":
            del e["occurrences"][preds[0]]
            programs, outcome = [], "UNKNOWN_CONSTRUCTION"
        elif op == "empty":
            e["occurrences"][ents[0]]["entities"] = []
            programs, outcome = [], "UNRESOLVED_REFERENCE"
        elif op == "distractor":
            i = preds[0]
            e["occurrences"].append({"id": "x900", "from": i, "to": i + 1, "anchor": None,
                                     "category": "concept", "concepts": ["Courier"],
                                     "provenance": "synthetic:r1"})
        elif op == "competing":
            slot = e["occurrences"][ents[0]]
            first = slot["entities"][0]
            present = {x["entities"][0] for x in e["occurrences"] if x.get("entities")}
            rival = rng.choice(sorted({IDS[p] for p in PEOPLE} - present))
            slot["entities"].append(rival)
            programs += [(a, p.replace("(ref %s)" % first, "(ref %s)" % rival)) for a, p in programs]
            assert len(set(programs)) == 2 * len(gold["programs"])
            outcome = "AMBIGUOUS"
        elif op == "segmentation":
            i = ents[0]
            e["occurrences"].append({"id": "x901", "from": i, "to": i + 2, "anchor": None,
                                     "category": "entity", "entities": ["agent7"],
                                     "provenance": "synthetic:r1"})
        elif op == "partial":
            e["completeness"] = "partial"
        else:
            for i in preds:
                del e["occurrences"][i]["anchor"]["form"]
            if gold["shape"] in FORM_DECIDED:
                # Without forms, "not" may also cover the second conjunct.
                left, right = operands(gold["programs"][0][1])
                assert left.startswith("(not ")
                programs.append((A, NOT(AND(left[len("(not "):-1], right))))
                outcome = "AMBIGUOUS"
        add("r1", gold["shape"], e, outcome, programs, twin=gold["id"], operation=op)

    # ----- integrity -----
    dev = []
    for split in ("dev-a", "dev-b"):
        with open(os.path.join(devdir, split + ".cases.jsonl")) as f:
            dev += [json.loads(line)["source"]["text"] for line in f]
    dev += re.findall(r'"([A-Z][^"\\]*? [.?!])"', open(tests, encoding="utf-8").read())
    dev += [s for c in json.load(open(registry)) for s in c["support"]]
    dev_skeletons = {skeleton(t) for t in dev}
    novel = [e["source"]["text"] for e, g in cases if g["stratum"] == "novel-composition"]
    leaked = sorted({skeleton(t) for t in novel} & dev_skeletons)
    assert not leaked, leaked
    r0_texts = [e["source"]["text"] for e, g in cases[:r0]]
    assert len(set(r0_texts)) == len(r0_texts)

    os.makedirs(outdir, exist_ok=True)
    for suffix, index in (("cases", 0), ("gold", 1)):
        with open(os.path.join(outdir, "terminal.%s.jsonl" % suffix), "w", newline="\n") as f:
            for case in cases:
                f.write(json.dumps(case[index], sort_keys=True) + "\n")

    def count(key, rows):
        out = {}
        for _, g in rows:
            out[g[key]] = out.get(g[key], 0) + 1
        return out

    manifest = {
        "seed": seed, "r0": r0, "r1": len(cases) - r0,
        "strata": count("stratum", cases), "r1_operations": count("operation", cases[r0:]),
        "unique_r0_sources": len(set(r0_texts)),
        "unique_envelopes": len({json.dumps(dict(e, source=e["source"]["text"]), sort_keys=True) for e, _ in cases}),
        "unique_expected_programs": len({tuple(p) for _, g in cases for p in g["programs"]}),
        "unique_skeletons": len({skeleton(t) for t in r0_texts}),
        "novel_skeletons": len({skeleton(t) for t in novel}),
        "novel_skeletons_in_development": len(leaked),
        "unique_ambiguity_sets": len({json.dumps(sorted(g["programs"])) for _, g in cases if g["outcome"] == "AMBIGUOUS"}),
        "r0_sources_also_in_development": len(set(r0_texts) & set(dev)),
        "unsupported": sum(g["shape"] == "unsupported" for _, g in cases[:r0]),
        "search_limit": sum(g["shape"] == "search-limit" for _, g in cases[:r0]),
        "equivalence_pairs": 60, "reversal_pairs": 75, "scope_pairs": 9, "execution_worlds": 1,
        "development_sentences_checked": len(dev),
    }
    with open(os.path.join(outdir, "population.json"), "w", newline="\n") as f:
        json.dump(manifest, f, indent=1)
    print(json.dumps({k: v for k, v in manifest.items() if k != "seed"}))


if __name__ == "__main__":
    main(int(sys.argv[1]), *sys.argv[2:6])
