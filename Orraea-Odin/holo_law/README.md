# holo-law-a001

An Odin library that rebuilds erased laws from surviving ones. The relations between the laws are kept in a memory that still
answers after a third of its bits were flipped. Every rebuilt law carries a record of what it rests on, and that record decides
whether it is believed.

Status: `proposed` / `HOLD`. Reviewed only by the AI that wrote it. Whole numbers only, no division in `src/`, no heap use in the
library, Odin standard library only.

## What it does

A **law** is eight bytes: a line on a half-space, a constant on an interval, or a line on a context parity. A **relation** carries
one law of a kind to another: it moves the region and the output, and may turn the output's sign first. Relations can be undone and
chained exactly, and their order matters.

A **net** holds up to 64 laws and 64 relations. Each relation is written into one of 4 to 32 banks of 512, 1,024 or 2,048 bits. A
bank is the bitwise majority of what was written into it.

```odin
net := new(hl.Net)
hl.net_init(net, 2048, 16, 8, node_seed, morph_seed)
m, _ := hl.extract_compact_morphism(laws[0], laws[3])
hl.net_relate(net, 0, 3, m)                       // and so on
hl.net_encode(net)

c := new(hl.Cascade)
hl.cascade_begin(c, records)                      // survivors: hl.original(id, law); erased ones: {}
hl.cascading_resurrect_firewall(net, c)           // c.records, c.unmasked, c.cured, c.blamed_edges, c.settled
```

| Tier | Needs |
| --- | --- |
| `INDEP_INTERNAL` | a strict majority, two witnesses with no common origin, and more separate origins for than against. Only this tier accuses anyone. |
| `DERIVED` | all witnesses agree and rest on two origins or more, but share some |
| `EXT_VERIFIED` | agreed with outside observations at two or more places where the law is not silent, and every rival was ruled out |

`synthesize_analogy_firewall` answers "A is to B as C is to ?". Two relations always fit, so it keeps both answers until observations
rule one out. `select_active_discriminating_probe` names the point where two laws differ most, or says that no point tells them apart.

## Results

| Gate | Result |
| --- | --- |
| G1 | 2-1-1-1 refused, nobody accused; 3-1-1 certified, 3 and 4 accused |
| G2 | 6 of 8 laws burned: all back in 3 waves. 5 burned, one survivor poisoned, 717 of 2,048 bits flipped in every bank: all back in 2 waves. The same with 200 other sets of flips: all back every time, nobody innocent accused |
| G3 | shared ancestor, circle, two bad relations and a plain two-of-three lie are not believed. A concerted two-of-three lie **is** believed by the vote; outside observations refute it |
| G4 to G7 | all refusals as specified; 0 of 100 analogies certified on worthless probes |
| G8 | all 351 cells equal the reference's. Chosen size: 16 of 16 up to 35 % flips, 5 at 45 %, 0 at 50 %; 0 wrong |
| G9 | sealed worlds 18 of 18 clean, 18 of 18 with one liar unmasked |

The checker, written in Python from the rules and by other methods, agrees on 1,120 values and 869 receipt fields.
Timings are in `receipts/timing.json`.

## Where this differs from the reference script

The reference is the owner's Pass III Python script, kept in `reference/`. Seven of its rules let something through. All are changed
here; every result the specification asks for is unchanged.

| The reference | Here |
| --- | --- |
| certifies on two witnesses that name no origin | they do not count |
| keeps a law vouched for by liars after unmasking them | the law is taken back, with everything built on it and every accusation it made |
| never looks again at a law once rebuilt, so the first witnesses win | judged again in every wave, without witnesses that rest on it |
| accuses the witness when a relation is bad | blames the relation if two separate others confirm the witness elsewhere |
| misses the best probe in 2 of 300 random pairs | looks at every point that matters |
| takes one point given twice for two | counts it once |
| calls two laws equal when given no points at all | refuses |

The same 1,200 fresh nets under both sets of rules, 600 with 4 erased laws and 600 with 10 (reference, then here):

| Fault | Erased laws right | Wrong laws believed | Innocent accused |
| --- | --- | --- | --- |
| none | 8,399, 8,400 | 0, 0 | 6, 0 |
| one liar | 8,275, 8,279 | 0, 0 | 5, 0 |
| two separate liars | 6,051, 6,052 | 0, 0 | 2, 0 |
| two liars in concert | 3,642, 1,087 | 2,393, 484 | 1,680, 182 |
| one bad relation | 8,249, 8,197 | 0, 0 | 819, 16 |

The price is in the last two rows: where the evidence is balanced this version answers less often. It also never catches two
liars in concert, while the reference catches 1,239 of them, along with the 1,680 innocents.

## Limits

See `NEGATIVE-RESULTS.md`. The main ones: it is far larger than writing the laws down; the same
space without mixing survives flips better; and a concerted majority is believed until someone looks outside.

- "Certified" by probes means: agrees at the given points and is none of the named rivals. Two points do not fix a threshold.
- More than 12 witnesses for one target are not decided. More than 64 laws or relations are refused, because the masks have 64 bits.
- `c.settled` is false when the six waves ran out first. The receipt carries `FLAG_UNSETTLED` then.
- The file's digest and chain find damage. There is no key, so whoever rewrites everything consistently passes.

## Files and running

`src/` library, `cold/` sealed file, `cli/` gates and timing, `tests/`, `oracles/` checker, `trials/` comparison and planted faults,
`reference/` the script as given, `receipts/` the sealed run.

```powershell
powershell -ExecutionPolicy Bypass -File build-holo-law.ps1
```
