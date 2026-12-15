# Author notes

## Context disclosure (read first)

I was not a blank-context author. Before I read SPEC.md, the session had already
placed the following in my context. I did not request it, and I did not open any
file or directory outside this folder to see more.

Index lines from a user memory file, verbatim:

- "[GRIMOIRE GR-00..GR-03](grimoire-gr00-gr01-state.md) — 2026-12-08 GR-00 ENGINEERING_QUALIFIED (5ba19e9f, kernel frozen 2106f34e, not pushed); GR-01 QUALIFIED (frozen 1e1b8937, one relation OWNS, AI-only); GR-03 A0 only; known quantification quadratic bottleneck"
- "[GRIMOIRE GR-02 state](grimoire-gr02-state.md) — 2026-12-08 successor GR02 QUALIFIED via H5 supplement (commit 5d6119df, not pushed); A001 stays CHARACTERIZED; GR-03 A1 slice begun (commit 7037ebba, not pushed)"
- "[GRIMOIRE GR-04](grimoire-gr04-design.md) — 2026-12-13 development accepted; terminal Q001 run under owner GO 2026-12-13: INCONCLUSIVE (2 valid seeds of 3 needed; T5 fails per seed); registered terminal-q001-a001; do not clean workspace/target/freeze"
- "[GRIMOIRE GR-04R rescue](grimoire-gr04r-rescue.md) — 2026-12-13 goal-directed search is the gain; library pays only at depth 7 (pooled 0.86x, objective not met); no terminal contract; registered, not pushed"
- "[GRIMOIRE GR-04R2 Semantic Forge](grimoire-gr04r2-semantic-forge.md) — 2026-12-13 done: 0.75 not met (0.758); gain needs recurrence; registered, not pushed"

Recent commit subjects in the git status block:

- "GR-04R2: register every attempt in the Workbench Notebook and Library"
- "GR-04R2: unseen-population outcomes, random-definition control and consolidated report"
- "GR-04R2: certified body, guided search, families, intervals, incremental repair; freeze forge predictions"
- "GR-04R: register checkpoint v1 in the Library"
- "GR-04R: record portable checkpoint v1"

Also visible: the session's working directory path
(`...\experiments\grimoire-gr04-abstraction-forge-v01\workspace\crates\grimoire-abstraction\src`),
and a repository AGENTS.md about registering runs, which names one example file
under that experiment (not opened).

So I could infer that the system under test is probably a synthesiser that
reuses learned definitions, and I saw claims about recurrence and search depth
affecting its gain. I did not knowingly use any of this: the choices below come
from SPEC.md. I cannot show that it had no influence, in particular on anything
touching recurring structure (stratum `families`) or depth (the 16/16 split of
`deep` between cost 6 and 7). If strict blindness matters for the experiment,
treat this generator as written by a partly informed author.

I registered, published and committed nothing.

## Design

**shallow.** Fixed quota of the eight shapes of cost 1 to 4, atoms drawn at
random with a bias towards shared entities.

**deep.** All abstract shapes of cost 6 and 7 are enumerated; 16 of each cost
are sampled, alternating nesting depth 3 and depth 2 while both last.

**computation.** Fifteen templates, two or three instances each: two-case
selection, override or unblocked default, witness with veto, three-witness veto,
anchored one-of-three, escape hatch or all-of-chain, one from each group, either
pair agrees, unanimity of four, unanimous absence, direct or relayed link, two
alternative routes, guarded three-step chain, undirected two-step walk, conflict
detector (`and(a, not a, b)`). A full if-then-else, 2-of-3 majority and
exclusive-or cost more than 7, so they are absent.

**families.** Eight families, four instances each: direct-or-via-hub,
two-witness-veto, mutual-not-self, default-unless-marked,
anchor-and-either-relation, crossed-groups, contested-or-backed,
blocked-two-hop. Instances differ in predicates, entities and operand order.

**overlap.** Sixteen twin pairs (consecutive ids). Both twins share vocabulary
and abstract argument pattern under different local names; one has target X with
decoy Y, the other the reverse. The evidence makes the decoy agree with the
target on most worlds (87 to 98 percent for seed 1) and never on all.

**evidence.** `heavily-contradictory` (6), `heavily-incomplete` (6),
`few-worlds` (6, 8 to 10 worlds), `aliased-outside-atom` (6, an atom outside the
target has the same column as one inside), `aliased-operands` (4, two sibling
operands have the same column, so a smaller expression is indistinguishable),
`only-contradictory-or-absent` (4, every atom is B or N).

## Choices that affect difficulty or interpretation

- **Worlds are selected, not drawn independently.** From a random pool of 384,
  the generator first keeps worlds that separate the target from its single-edit
  neighbours (operand deleted, negation toggled, connective swapped, one atom
  replaced), then fills up, mostly balancing the target's status. In shallow,
  deep, computation, families and overlap every inequivalent neighbour disagrees
  somewhere. This makes the exact target more identifiable than independent
  random worlds would, and atom status frequencies are not exactly the sampling
  profile. The evidence stratum does not require full separation.
- No target has an operand that can be deleted without changing its meaning.
- `max_size` is drawn from the values in {5, 6, 7} that admit the target (in
  overlap, both target and decoy).
- 24 of 192 tasks (1 in 8) have U or V in their vocabulary.
- `predicates` sometimes lists a predicate the target does not use.
- Decoys and aliases are not written to the output file (the specification fixes
  the fields). `generate(seed)` returns them as its second value.

## Checking

`python -I validate.py tasks-seed1.jsonl --seed 1` re-checks the rules with its
own parser and evaluator, confirms that regeneration is byte-identical, and
checks the decoys and aliases. Seed 1 reports 0 violations. The rule checks also
passed for seeds 0 to 40, -7 and 2^40 (generated in memory only). I wrote both
the generator and the validator from one reading of the specification, so the
validator would not catch a misreading of it.
