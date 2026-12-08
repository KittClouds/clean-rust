# GR-00 · Terminal contract (frozen before the seed is drawn)

## Frozen identities

The freeze record `manifests/terminal/GR00-TERMINAL-FREEZE.json` holds SHA-256 of the candidate sources and release runner, both Python evaluators (v03 and R3), the generator, the scorer and this file. The commit containing it is made before the seed exists.

## Population

`scripts/terminal/terminal_gen.py <seed>`:

- 10,000 valid closed programs: atoms 1,500; logic 1,500; quantification and scope 2,000; context and generation 1,500; FIND 1,500; identity and canonicalization 1,000; budgets and boundaries 1,000. Unique by the generator's canonical form. Extra repeats in other contexts and generations are checked but not counted.
- 2,000 invalid programs with one fault each, unique by program text.
- 2,000 metamorphic pairs, 200 for each of ten relations.
- 60 format-error files and a fixed set of directed cases (no inference, composite assertion, contradictory member, rejection atomicity).

## Seed custody and exposure

One seed, 32 bytes from the operating system generator, drawn after the freeze commit, written to the exposure ledger before generation. The population is generated once, its hashes recorded, then run once. If anything fails, the attempt is kept as failed, the population becomes development data, and requalification needs a new revision and a new seed.

## Gates

All must hold for the candidate (A) and both evaluators (B, C):

1. every valid program matches the oracle's status, step count, snapshot and FIND classes;
2. every invalid program is rejected with the expected class and code, on the expected statement where the decisions govern it;
3. every metamorphic pair satisfies its relation;
4. every format file exits 2 with no output;
5. A, B and C outputs are byte-identical on valid, invalid, metamorphic and directed files;
6. candidate replay is byte-identical;
7. no two counted valid programs share a semantic identity;
8. all injected defect classes detected (15 of 15, receipt V06, against these sources).

## What the oracle does not check

Identity digests are verified by three-way byte agreement and the identity-sensitivity tests, not by the oracle. The oracle and generator were written by the same agent as the candidate's corrections; the population tests conformance to the contracts, not that the contracts are right. Review is `ai_only`.

## After correctness

Benchmarks (A5). They add a measurement program only and do not change the kernel.
