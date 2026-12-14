"""Compositions of environment B's recurring structures that its histories do not contain.

    python -I -B compositions_b.py --seed <integer> --out <file.jsonl>

The counterpart of the compositions made for environment A: written with knowledge of the other
generator's families and computations, and using its own machinery unchanged for evidence. Each
target is one instance guarded by, or offered beside, one further literal, at cost at most 7. The
generator in ../independent is imported, not modified.
"""
import argparse
import json
import pathlib
import random
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "independent"))
import generate as g  # noqa: E402

PER_SOURCE = 32


def compose(ctx, inner, op):
    """`op` of one instance and one further literal about an entity it mentions."""
    rng = ctx.rng
    near = [a for atom in g.atoms_of(inner) for a in atom[1:]]
    extra = ctx.atom(near)
    if rng.random() < 0.25:
        extra = g.NOT(extra)
    kids = g.rebuild(op, (inner, extra))
    return kids if isinstance(kids, tuple) else (op, tuple(kids))


def build(seed, source, index, label, maker, min_local, op):
    def attempt(rng):
        ctx = g.Ctx(rng, False, min_local=min_local)
        inner = maker(ctx)
        target = compose(ctx, inner, op)
        g.acceptable(target)
        vocab = ctx.vocab(target)
        n, evidence = g.make_evidence(rng, target, vocab, ctx.entities, rng.randint(16, 48))
        return {"family": label, "source": source, "target": target, "vocab": vocab,
                "locals": ctx.locals, "n": n, "evidence": evidence}

    for trial in range(600):
        rng = random.Random("%s|compose|%s|%d|%d" % (seed, source, index, trial))
        try:
            return attempt(rng)
        except g.Retry:
            continue
    return None


def lines(seed, per_source=PER_SOURCE):
    built, skipped = [], []
    for source, table in (("families", g.FAMILIES), ("computation", g.COMPUTATIONS)):
        made, index = 0, 0
        while made < per_source and index < 8 * per_source:
            label, maker, min_local = table[index % len(table)]
            task = build(seed, source, index, label, maker, min_local, ("and", "or")[index // len(table) % 2])
            index += 1
            if task is None:
                skipped.append(label)
                continue
            built.append(task)
            made += 1
    pool = g.local_name_pool(random.Random("%s|compose|names" % seed))
    out = []
    for number, t in enumerate(built):
        table = {"hub": "hub"}
        for ph in t["locals"]:
            table[ph] = pool.pop()

        def key(atom):
            return " ".join((atom[0],) + tuple(table[a] for a in atom[1:]))

        out.append({
            "id": "composed-%02d" % number,
            "stratum": "composed-" + t["source"],
            "family": t["family"],
            "predicates": t["vocab"],
            "entities": ["hub"] + [table[p] for p in t["locals"]],
            "max_size": 7,
            "target": g.to_json(g.rename(t["target"], table.__getitem__)),
            "worlds": t["n"],
            "evidence": {key(a): v for a, v in t["evidence"].items()},
        })
    return out, skipped


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--seed", type=int, required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--per-source", type=int, default=PER_SOURCE)
    args = parser.parse_args()
    out, skipped = lines(args.seed, args.per_source)
    with open(args.out, "w", encoding="utf-8", newline="\n") as handle:
        handle.write("".join(json.dumps(x, separators=(",", ":")) + "\n" for x in out))
    print("wrote %d tasks to %s; %d attempts had no admissible composition" % (len(out), args.out, len(skipped)))


if __name__ == "__main__":
    main()
