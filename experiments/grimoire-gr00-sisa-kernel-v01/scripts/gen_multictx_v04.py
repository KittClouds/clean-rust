#!/usr/bin/env python3
"""Seeded multi-context development population generator (GR-00 H10-D, owner directive section 6).

Development evidence only. This is not terminal evidence and it is never used for terminal qualification.

Each FIXTURE is one independent world with four contexts (c0..c3). Each world has 4 people and 8 things,
so 32 ground atoms OWNS(person, thing) per context. Each context gets its own status plan, so the same atom
can hold different statuses in different contexts (contextual noninterference).

Status targets are assigned deliberately by admission counts, not by chance:
    SUPPORTED = one positive admission
    REFUTED   = one negative admission
    BOTH      = one positive and one negative admission (two receipts)
    UNKNOWN   = no admission
BOTH is never obtained by collision of random positive and negative draws.

Strata (32 worlds each, by world index):
    sparse         (w 0..31)    mostly UNKNOWN
    contradiction  (w 32..63)   many BOTH
    skewed         (w 64..95)   mostly SUPPORTED
    balanced       (w 96..127)  equal counts

Usage: python -I gen_multictx_v04.py <out-fixture> <out-manifest-json> [seed]
Standard library only. Deterministic for a given seed.
"""
import hashlib
import json
import os
import random
import sys

SEED_DEFAULT = 20261209
WORLDS = 128
CONTEXTS = ["c0", "c1", "c2", "c3"]
PEOPLE = ["p0", "p1", "p2", "p3"]
THINGS = ["t0", "t1", "t2", "t3", "t4", "t5", "t6", "t7"]
ATOMS = [(p, t) for p in PEOPLE for t in THINGS]  # 32 ground atoms per context

STRATA = [
    ("sparse", 0, 31, {"S": 4, "R": 4, "B": 2, "U": 22}),
    ("contradiction", 32, 63, {"S": 5, "R": 5, "B": 12, "U": 10}),
    ("skewed", 64, 95, {"S": 20, "R": 4, "B": 2, "U": 6}),
    ("balanced", 96, 127, {"S": 8, "R": 8, "B": 8, "U": 8}),
]


def stratum_of(w):
    for name, lo, hi, plan in STRATA:
        if lo <= w <= hi:
            return name, plan
    raise ValueError(w)


def atom(p, t):
    return "(rel OWNS@1 (owner (ref %s)) (property (ref %s)))" % (p, t)


expectations = {}


def status_plan(rng, plan):
    labels = []
    for code, n in plan.items():
        labels.extend([code] * n)
    assert len(labels) == len(ATOMS), "plan must cover all 32 atoms"
    rng.shuffle(labels)
    return labels


def declare_context(lines, ctx):
    lines.append("DOMAIN %s people entity complete %s" % (ctx, " ".join(PEOPLE)))
    lines.append("DOMAIN %s things entity complete %s" % (ctx, " ".join(THINGS)))
    lines.append("DOMAIN %s crowd entity incomplete %s" % (ctx, " ".join(PEOPLE[:2])))
    lines.append("DOMAIN %s nobody entity complete" % ctx)
    lines.append("DOMAIN %s ghosts entity incomplete" % ctx)


def build_world(w, seed, counters):
    stratum, plan = stratum_of(w)
    rng = random.Random(seed * 100003 + w)
    fid = "w%03d" % w
    lines = ["FIXTURE %s" % fid, "# stratum=%s world=%d" % (stratum, w)]
    for e in PEOPLE + THINGS + ["carol"]:
        lines.append("ENTITY %s" % e)
    lines.append("CONCEPT Owner")
    lines.append("PREDICATE OWNS 1 owner:entity property:entity")
    for ctx in CONTEXTS:
        declare_context(lines, ctx)
    lines.append("PUBLISH")

    assertions = {ctx: [] for ctx in CONTEXTS}  # (assertion id, atom)
    for ci, ctx in enumerate(CONTEXTS):
        statuses = status_plan(rng, plan)
        ordered = list(zip(ATOMS, statuses))
        first_positive = None  # the exact positive ADMIT line of the first S or B atom
        for (p, t), st in ordered:
            a = atom(p, t)
            use_assertion = rng.random() < 0.25
            source = "owner:test"
            expectations[(w, ctx, p, t)] = st
            if st == "U" and rng.random() < 0.5:
                # Assertion without admission: must stay UNKNOWN (no automatic evidence admission).
                lines.append("ASSERT %s %s" % (ctx, a))
                assertions[ctx].append(("A%d" % (len(assertions[ctx]) + 1), a))
                continue
            if use_assertion and st in ("S", "R", "B"):
                lines.append("ASSERT %s %s" % (ctx, a))
                aid = "A%d" % (len(assertions[ctx]) + 1)
                assertions[ctx].append((aid, a))
                source = "assertion:%s" % aid
            if st in ("S", "B"):
                # Positive and negative receipts have distinct ids. Receipt keys are (context, id).
                pos_line = "ADMIT %s rp%s%s%s positive %s %s" % (ctx, p, t, ctx, a, source)
                lines.append(pos_line)
                if first_positive is None:
                    first_positive = pos_line
            if st in ("R", "B"):
                lines.append("ADMIT %s rn%s%s%s negative %s %s" % (ctx, p, t, ctx, a, source))
            counters["admissions"] += (st in ("S", "R")) + 2 * (st == "B")
        # Exact replay of the first positive admission, then a reuse of its receipt id with the
        # opposite polarity, which must be RECEIPT_CONFLICT.
        if first_positive is not None:
            lines.append(first_positive)
            counters["replays"] += 1
            reused = first_positive.replace(" positive ", " negative ", 1)
            lines.append(reused)
            counters["conflicts"] += 1
        counters["statuses"][stratum] = counters["statuses"].get(stratum, {})
        for (_, st) in ordered:
            counters["statuses"][stratum][st] = counters["statuses"][stratum].get(st, 0) + 1

    # Rejected admissions in c0, with the state bracketed by STATE lines (rejection atomicity).
    lines.append("STATE c0")
    lines.append("ADMIT c0 rej-nonground positive (and %s %s) owner:test" % (atom("p0", "t0"), atom("p0", "t1")))
    src_id = assertions["c0"][0][0] if assertions["c0"] else "A1"
    lines.append("ADMIT c0 rej-source positive %s assertion:%s" % (atom("p3", "t7"), src_id))
    lines.append("ADMIT c0 rej-badsrc positive %s bogus" % atom("p1", "t1"))
    lines.append("ADMIT c0 rej-unknown positive (rel OWNS@1 (owner (ref zork)) (property (ref t0))) owner:test")
    lines.append("STATE c0")

    # Queries per context: fixed families plus a deterministic sample of atoms.
    for ctx in CONTEXTS:
        sample = rng.sample(ATOMS, 6)
        for k, (p, t) in enumerate(sample):
            lines.append("ASK %s-a%d %s @1 %s" % (ctx, k, ctx, atom(p, t)))
        lines.append("ASK %s-n1 %s @1 (exists $x people (exists $y things (rel OWNS@1 (owner $x) (property $y))))" % (ctx, ctx))
        lines.append("ASK %s-n2 %s @1 (forall $x people (exists $y things (rel OWNS@1 (owner $x) (property $y))))" % (ctx, ctx))
        lines.append("ASK %s-n3 %s @1 (exists $x people (forall $y things (rel OWNS@1 (owner $x) (property $y))))" % (ctx, ctx))
        lines.append("ASK %s-c1 %s @1 (exists $c crowd (rel OWNS@1 (owner $c) (property (ref t0))))" % (ctx, ctx))
        lines.append("ASK %s-e1 %s @1 (forall $n nobody (rel OWNS@1 (owner $n) (property (ref t0))))" % (ctx, ctx))
        lines.append("ASK %s-e2 %s @1 (exists $g ghosts true)" % (ctx, ctx))
        p0, t0, p1, t1 = "p0", "t0", "p1", "t1"
        lines.append("ASK %s-m1 %s @1 (and %s %s)" % (ctx, ctx, atom(p0, t0), atom(p1, t1)))
        lines.append("ASK %s-m2 %s @1 (and %s %s)" % (ctx, ctx, atom(p1, t1), atom(p0, t0)))
        lines.append("ASK %s-m3 %s @1 (not (not %s))" % (ctx, ctx, atom(p0, t0)))
        lines.append("ASK %s-m4 %s @1 (rel OWNS@1 (property (ref %s)) (owner (ref %s)))" % (ctx, ctx, t0, p0))
        lines.append("ASK %s-m5 %s @1 (exists $a people (exists $b things (rel OWNS@1 (owner $a) (property $b))))" % (ctx, ctx))
        lines.append("ASK %s-b1 %s @1 budget=3 (and %s %s %s)" % (ctx, ctx, atom(p0, t0), atom(p1, t1), atom("p2", "t2")))
        lines.append("ASK %s-s1 %s @1 (rel OWNS@1 (owner (ref t0)) (property (ref p0)))" % (ctx, ctx))
        lines.append("FIND %s-f1 %s @1 (find $y things (rel OWNS@1 (owner (ref p0)) (property $y)))" % (ctx, ctx))
        lines.append("FIND %s-f2 %s @1 (find $x people (exists $y things (rel OWNS@1 (owner $x) (property $y))))" % (ctx, ctx))
        lines.append("FIND %s-f3 %s @1 (find $x people (exists $c crowd (equal $x $c)))" % (ctx, ctx))
        lines.append("FIND %s-f4 %s @1 (find $x people (forall $z crowd (rel OWNS@1 (owner $x) (property (ref t0)))))" % (ctx, ctx))
        lines.append("FIND %s-f5 %s @1 (find $p people (exists $q things (rel OWNS@1 (owner $p) (property $q))))" % (ctx, ctx))

    # Second registry generation: new predicate version and a new domain. Evidence and @1 queries stay valid.
    lines.append("PREDICATE OWNS 2 owner:entity property:entity")
    lines.append("DOMAIN c0 pets entity complete p0 p1")
    lines.append("PUBLISH")
    for ctx in CONTEXTS:
        lines.append("ASK %s-g1 %s @1 %s" % (ctx, ctx, atom("p0", "t0")))
        lines.append("ASK %s-g2 %s @2 (rel OWNS@2 (owner (ref p0)) (property (ref t0)))" % (ctx, ctx))
        lines.append("FIND %s-g3 %s @2 (find $x people (exists $y things (rel OWNS@1 (owner $x) (property $y))))" % (ctx, ctx))
    lines.append("STATE c0")
    lines.append("STATE c1")
    return fid, lines


def main(argv):
    if len(argv) not in (3, 4):
        sys.stderr.write("usage: gen_multictx_v04.py <out-fixture> <out-manifest-json> [seed]\n")
        return 2
    out_fixture, out_manifest = argv[1], argv[2]
    seed = int(argv[3]) if len(argv) == 4 else SEED_DEFAULT
    counters = {"admissions": 0, "replays": 0, "conflicts": 0, "statuses": {}}
    body = []
    expectations.clear()
    for w in range(WORLDS):
        fid, lines = build_world(w, seed, counters)
        body.extend(lines)
    with open(out_fixture + ".expectations.json", "w", encoding="utf-8", newline="\n") as fh:
        json.dump(
            {"schema": "grimoire.gr00.hardening.multicontext-plan-expectations.v01",
             "note": "Planned status of each atom per world and context, from the generator's admission plan. "
                     "A generation-derived oracle for atom queries; it is not evaluator output.",
             "plan": [{"world": "w%03d" % w, "context": c, "person": p, "thing": t, "status": s}
                      for (w, c, p, t), s in sorted(expectations.items())]},
            fh, indent=1)
        fh.write("\n")
    text = "\n".join(
        ["# GR-00 H10 multi-context development population (generated, do not edit).",
         "# seed=%d worlds=%d contexts=%d atoms_per_context=%d" % (seed, WORLDS, len(CONTEXTS), len(ATOMS)),
         "# Development evidence only. Not terminal evidence."]
        + body
    ) + "\n"
    os.makedirs(os.path.dirname(os.path.abspath(out_fixture)), exist_ok=True)
    with open(out_fixture, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)
    with open(__file__, "rb") as fh:
        generator_sha = hashlib.sha256(fh.read()).hexdigest()
    with open(out_fixture, "rb") as fh:
        fixture_sha = hashlib.sha256(fh.read()).hexdigest()
    manifest = {
        "schema": "grimoire.gr00.hardening.multicontext-population-manifest.v01",
        "purpose": "development evidence only; not terminal evidence",
        "seed": seed,
        "worlds": WORLDS,
        "contexts_per_world": len(CONTEXTS),
        "ground_atoms_per_context": len(ATOMS),
        "strata": [{"name": n, "worlds": [lo, hi], "planned_statuses": p} for n, lo, hi, p in STRATA],
        "generator": "scripts/gen_multictx_v04.py",
        "generator_sha256": generator_sha,
        "fixture": os.path.basename(out_fixture),
        "fixture_sha256": fixture_sha,
        "fixture_lines": text.count("\n"),
        "admissions_positive_or_negative": counters["admissions"],
        "replay_attempts": counters["replays"],
        "conflict_attempts": counters["conflicts"],
        "planned_status_counts_by_stratum": counters["statuses"],
    }
    with open(out_manifest, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(manifest, fh, indent=2)
        fh.write("\n")
    print("worlds=%d lines=%d fixture_sha256=%s" % (WORLDS, text.count("\n"), fixture_sha))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
