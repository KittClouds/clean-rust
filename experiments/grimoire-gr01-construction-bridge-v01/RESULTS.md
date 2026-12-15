# GR-01 · Results and scientific closeout (2026-12-08)

## Disposition: `GR01_CONSTRUCTION_BRIDGE_QUALIFIED`

Within the declared envelope only. Frozen at commit `1e1b8937` (`GR01-SOURCE-MANIFEST.sha256`). One terminal attempt, `a001`; the replay was byte-identical. Not pushed.

## Read this first: what the perfect score means

Every one of 1,210 cases was exact. That shows the transducer does what one author specified on sentences the same author generated. It does not show comprehension of English.

- **One relation.** Every relational sentence uses `OWNS`.
- **Few distinct forms.** The 1,000 R0 sentences have 54 lemma skeletons; the 200 novel-combination cases cover 24 skeletons and 30 construction trees. The case counts are mostly vocabulary variation.
- **One author** wrote the constructions, generator, gold and scorer. Review is `ai_only`.
- **Clean recognition.** R1 faults are synthetic and say nothing about Pharos.
- 52 R0 sentences also occur in development. None is in the novel stratum.

## Hypotheses (criteria confirmed by the owner before the freeze)

| H | Result | Evidence |
|---|---|---|
| H1 structural correspondence | SUPPORTED | 60/60 active-passive pairs equal and correct |
| H2 role sensitivity | SUPPORTED | 75/75 reversal pairs distinct and correct |
| H3 compositional reuse | SUPPORTED | 200/200 novel; both baselines 0/200 |
| H4 scope | SUPPORTED | 9/9 pairs exact; the evidence world separates all 9 |
| H5 abstention | SUPPORTED | no invented program, no relabelled incompletion, 250/250 classes |
| H6 recognition vs transduction | SUPPORTED | 210/210 R1 cases, 30 for each of 7 operations |

## Gates

| Gate | Result |
|---|---|
| A representation | pass: constructions are data, versioned, registrable without code change |
| B integrity | pass: K0 rejected no emitted program; no admission path; replay identical |
| C correspondence | pass: 12 conformance tests |
| D characterization | done: this document and `GR01-TERMINAL-RECEIPT.json` |
| E engineering and custody | pass: fmt, clippy, tests, manifests, replay, controls, failed attempts kept |

## Baselines and ablations (exact; R0 strata, then R1)

| Method | known 200 | unseen 200 | reversal 150 | novel 200 | ambig. 150 | unknown 100 | R1 210 |
|---|---|---|---|---|---|---|---|
| construction, 21 | 200 | 200 | 150 | 200 | 150 | 100 | 210 |
| B0 lookup, 183 entries | 46 | 0 | 2 | 0 | 1 | 56 | 37 |
| B1 positional, 4 rules | 62 | 70 | 76 | 0 | 0 | 24 | 51 |
| no role maps | 170 | 170 | 76 | 148 | 102 | 100 | 170 |
| depth 1 | 0 | 0 | 0 | 0 | 20 | 24 | 24 |
| composition family removed | 150 | 162 | 150 | 76 | 130 | 100 | 137 |
| first reading only | 200 | 200 | 150 | 200 | 72 | 100 | 170 |
| no guards | 200 | 200 | 150 | 200 | 150 | 100 | 210 |

Construction method: role accuracy 1676/1676, whole binding 652/652, scope 275/275, execution agreement 750/750, ambiguity 156 expected recovered with none extra.

## The ten closeout questions

1. **Calculus:** versioned construction objects (pattern, typed template, guards, support), a bounded bottom-up chart, capture-avoiding instantiation, one renderer into K0.
2. **Correspondences:** active and passive; surface order to named roles; negation, coordination, quantifiers, questions and assertions to K0 programs.
3. **Composition:** property, subject and sentence level, including quantified and coordinated forms never seen as whole sentences.
4. **Distinctions kept:** the seven outcomes, scope order, act (ask, assert, find), occurrence provenance, proposal versus admitted evidence.
5. **Failures:** none on the terminal set. In development, verb form was missing from joined phrases (amendment 01), and predicate slots did not follow the amendment's unknown-form rule (fixed before the freeze).
6. **Unresolvable ambiguity:** quantified passives; competing references; and, without verb-form information, how far "not" reaches. The last is a limit of the input, not grammatical discrimination.
7. **Against baselines:** better on every stratum.
8. **Contributions:** role maps matter for passives; composition for combinations; keeping all readings for ambiguity. **Guards changed no score**: K0 validation already rejects ill-typed programs, so on this population they add only a named reason. Depth 1 is a degenerate ablation.
9. **Cost:** median 0.13 ms and P99 0.71 ms when search completes; envelope decoding 17 µs; K0 validation 8 µs per program; registry load 0.19 ms; sampled peak memory 18 MB. **Inputs that hit a search limit take about 0.22 s**, some 1,700 times the median. Not optimized.
10. **Suitability for acquisition:** constructions are inspectable data with a publication rule, which GR-02 and GR-03 need. Open concerns: one predicate and binary relations only; templates name `first` and `second`; form features cover only two verb forms. Whether the representation can be learned is untested.

## Recommendation

Proceed to GR-02 under its own contracts. Before any claim about breadth, a later experiment should use several predicates of different arity and sentences written by someone else.
