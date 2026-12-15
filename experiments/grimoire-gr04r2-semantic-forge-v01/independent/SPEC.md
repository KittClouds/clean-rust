# Workload generator specification

Write `generate.py` in this directory: a task generator for a program synthesis benchmark.
Python 3, standard library only, deterministic.

    python -I generate.py --seed <integer> --out <file.jsonl>

You are asked to be an independent author. The system under test is not described to you on purpose.

## The task

A synthesiser is given evidence about ground atoms in a number of worlds, and the status of one hidden
target expression in each of those worlds. It searches for expressions that reproduce the status.

## Expression grammar

- Predicates: `P(x)`, `V(x)` (unary); `Q(x,y)`, `R(x,y)`, `U(x,y)` (binary).
- Terms are entity names. No variables, no quantifiers, no equality.
- `not` applies to atoms only.
- `and`, `or` take 2 to 4 distinct operands. An `and` never has an `and` child, an `or` never has an
  `or` child (flatten them). No repeated operand. No `true` or `false` constants.
- Cost of an expression: atom 1; `not` 1 + child; `and`/`or` 1 + the sum of the children.

JSON form of an expression:

    {"atom": ["R", "e1", "e2"]}
    {"not": {"atom": ["P", "e1"]}}
    {"and": [<expr>, <expr>, ...]}
    {"or":  [<expr>, <expr>, ...]}

## Evidence semantics

Each ground atom in each world has one of four statuses, a pair (support, opposition):

    T = (1,0)   F = (0,1)   B = (1,1) contradictory   N = (0,0) no evidence

`not` swaps the two bits. `and`: support = all operands support, opposition = any operand opposes.
`or`: support = any operand supports, opposition = all operands oppose. The harness computes the
target's status itself; do not output it.

## One task per line of the output file

    {"id": "...", "stratum": "...", "family": "...",
     "predicates": ["P","Q","R"],
     "entities": ["hub", "k3a", "k3b"],
     "max_size": 7,
     "target": <expr>,
     "worlds": 48,
     "evidence": {"P hub": "TFNB...", "P k3a": "...", "Q hub hub": "...", ...}}

- `predicates`: the vocabulary of the task, 1 to 3 predicates. The usual vocabulary is from
  `P`, `Q`, `R`; up to about one task in six may use `U` or `V`. The target uses only these.
- `entities`: the shared entity `hub` plus 2 to 5 entities local to the task. Local names are unique
  across tasks and are never `a`, `b`, `c` or `d`.
- `max_size`: the search bound given to the synthesiser, 5, 6 or 7. Target cost must not exceed it.
- `worlds`: between 8 and 48.
- `evidence`: one string of length `worlds` for EVERY ground atom over the task's predicates and
  entities (all argument tuples, including repeated arguments), keyed `"<pred> <arg> [<arg>]"`.

## Required strata, 32 tasks each (field `stratum`)

1. `shallow` — target cost at most 4.
2. `deep` — target cost 6 or 7.
3. `computation` — targets that are recognisable small computations you choose yourself
   (for example selection between cases, agreement or threshold among several facts, chains of
   relations through shared entities).
4. `families` — several recurring structural families of your own design; say which in `family`.
5. `overlap` — tasks built to mislead: shared vocabulary and similar shape but different meaning, or
   evidence under which a look-alike expression agrees on most worlds but not all.
6. `evidence` — difficult evidence: heavily contradictory, heavily incomplete, few worlds, or atoms
   made observationally identical so that the target cannot be told apart from another expression.
   Say which condition in `family`.

Vary arguments (distinct and repeated entities, use of `hub`), negation, connectives and depth across
all strata. Targets must be written by your own procedure, not copied from anywhere.

## Also write `AUTHOR-NOTES.md`

A short note: what families you designed, and anything you knew beyond this file that may have
influenced the design.
