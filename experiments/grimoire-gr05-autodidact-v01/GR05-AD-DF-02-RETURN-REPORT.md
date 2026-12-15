# GR05 AD-DF-02 · Return report (GEMATRIA · The Living Law)

**Campaign:** `grimoire-gr05-autodidact-v01` · **Package:** AD-DF-02 · **Date:** 2026-12-15
**Authority:** local development only. Commits are local; nothing pushed, merged or tagged. Environment C not accessed. Frozen K0,
GR-00..GR-04R2 and the AD-DF-01 receipts are unchanged (all AD-DF-02 code is new, in `sidecar/ad2/`, `sidecar/screens2/`,
`analysis2/`, `receipts2/`). No production, terminal, neural or sibling claim. Review is AI-only; nothing here is independently verified.

## 0. Headline

1. **Experience now matters, and it was verified every time.** With joint anti-unification over the learner's own improvement
   gaps, experience-only acquisition reaches 0.45 to 0.72 pooled minimal-answer rate on fresh targets (no-experience baseline
   0.013; whole-term experience 0.05 to 0.07), with zero wrong answers. The same acquisition without universal verification
   returns 212 to 301 wrong answers per 320 targets. Experience contributed 3 of 3,840 targets in AD-DF-01; here it
   accounts for essentially all of these arms' gain (gain over the library with the experience laws removed: 0.44 to 0.71).
2. **It still does not beat the fixed census.** The depth-7 census (41 laws, 0.2 s, 5,360 constructions) scores 0.959 on the
   same fresh targets, a cheaper depth-6 census (13 laws, 0.016 s) scores 0.744, and a bounded exact memo (depth-6 table,
   peephole, no law library) scores 0.881. Experience laws exceed the census at four atoms only in a small
   exploratory arm (section 5b: +0.016 to +0.022 on two of four fresh histories). The fixed census remains the strong comparator.
3. **Generalised laws do make further laws possible.** Laws adopted from gaps that earlier laws had already shrunk
   (second generation) carry most of the function: removing them drops pooled rate by 0.30 to 0.47 on fresh targets.
4. **Capability follows history on matched families**, with large off-diagonal transfer (section 4); it does not follow the
   history uniformly, and the pooled exchange control is not a clean loss.
5. **Scale:** laws acquired at four atoms apply unchanged at 6, 8, 10 and 12 atoms with zero wrong answers (packed check over
   4^V worlds, V up to 12). Exact tables stay cheap until a memory cap bites: at 10 atoms the depth-6 table is censored at
   1.5 GB, at 12 atoms even depth 4 is censored; laws cost 0.01 to 0.02 s per 120 targets at every V. The crossover is
   memory, not time, and it appears at V ≥ 10. The census laws out-reduce the exact depth-6 memo at V ≥ 6 (4.40 against 4.26 at V = 6).

## 1. AD-DF-01 accepted as proposed sidecar development evidence

Accepted as in the owner's section 1: census laws, exact memoisation, representation controls, guard results, operational
equivalence and causal rule ablations are preserved. The developmental hypothesis stays unestablished by AD-DF-01: the fixed
census explains the measured improvement and experience-family rules were negligible. The 11 frozen passes are not evidence
of experience-driven development, and this report does not use them that way.

## 2. Information boundary of the experience channel (`receipts2/boundary-audit-a001.json`)

Of the 95 AD-DF-01 gap pairs, all 95 answers equal the oracle minimum and are smaller than the target. They were produced by
the learner's own exact semantic table (participant-computed, public task input, exact to size 9) and **that table was not
charged to acquisition**. The evaluator-only oracle was read only for scoring. So no evaluator-only information entered
acquisition, but AD-DF-01's experience channel was cheaper than it looked and, because the solver was exact, it supplied
full-depth exact answers.

AD-DF-02 therefore charges every acquisition operation and bounds the solver below exactness: the learner's improver is a
semantic table to depth 6 with bottom-up peephole replacement (712 constructions at four atoms, plus lookups and equivalence
checks, all counted in `acq`). The oracle (exact to depth 12, 269,664 constructions) is evaluator-only, built separately, and
never passed to any learner method. No diagnostic arm with evaluator-only information was run.

## 3. Joint anti-unification (`sidecar/ad2/au.py`, `pattern.py`)

A generalisation abstracts a set of distinct subterm values on both sides of an equivalent pair with one shared
substitution map: repeated values share one parameter (repeated-variable and equality constraints), commutative alignment is by
value because operands are stored sorted and matching tries both orders. Arms: whole pair; shape-general parameters; typed
parameters (a parameter binds only a subterm of the abstracted subterm's root kind); a residual-pair mode (target's normal
form versus the improved term) and a multi-representation mode (residual and raw pair); a recurrence threshold θ; and an
unverified control. Canonical identity is the minimum over variable permutations (exact up to five parameters). Every
candidate passes: variable closure and strict shrinking with occurrence containment (termination and resource safety),
universal verification over its own 4^k worlds (k ≤ 6, censored beyond), an independent scalar recheck over every world,
random type-respecting substitution instances on the task universe, and instance recovery (the law applied to the original
pair reproduces it). Counterexamples are kept and confirmed with the scalar evaluator. Original gap pairs are immutable
and each adopted law records its supporting gaps, abstraction and adoption point.

**Exhaustive paired census** (3 atoms, terms ≤ 7, 2,007 non-minimal terms paired with their class minimum, exposed;
`receipts2/au-census-exposed-a001.json`):

| mode | distinct valid laws | distinct invalid generalisations | census rules recovered | recheck failures |
|---|---|---|---|---|
| whole | 477 | 0 | 41 / 41 | 0 |
| shape | 477 | 96 | 41 / 41 | 0 |
| typed | 561 | 202 | 41 / 41 | 0 |

All 41 census laws are recovered exactly by pair anti-unification. Shape-general laws add nothing beyond the whole-pair laws
on this closed universe (`shape_laws_not_whole` 0), because the pair already lives over atom variables. The adverse
controls are real: 96 shape and 202 typed generalisations are valid on their instance pair and invalid in general, for
example `(a&b) -> a` abstracted from a pair that only holds on some worlds. A valid instance did not establish its
generalisation, and verification caught every one.

## 4. Developmental results (`receipts2/dev-screen-fresh-a001.json`, frozen predictions F1..F17 17/17)

Fresh stage seeds 4100.. were generated after the freeze commit `91b75527`; thresholds were set after exposed screens
(seeds 9100..), disjoint from them. 4 histories (abs, dist, dem, mixed; 120 tasks, sizes 8..10), 8 test families of 40
(abs, dist, dem, idem, comp, mislead, neutral, repeat; sizes 8..12), 320 targets per arm. Exact-term overlap between history
and tests ≤ 0.025; class-level overlap up to 0.775 (abs history against abs family), inherent to a small class space.

Pooled minimal-answer rate (wrong answers 0 in every arm except `au-unverified`):

| arm | abs | dist | dem | mixed | laws (abs/dist/dem/mixed) |
|---|---|---|---|---|---|
| none | 0.013 | 0.013 | 0.013 | 0.013 | 0 |
| whole-term experience | 0.053 | 0.069 | 0.066 | 0.063 | 90/56/85/101 |
| AU raw pair, shape | 0.116 | 0.166 | 0.284 | 0.494 | 30/48/70/76 |
| AU residual, shape | 0.584 | 0.453 | 0.466 | 0.722 | 20/27/43/54 |
| AU residual, typed | 0.291 | 0.159 | 0.303 | 0.238 | 77/43/69/111 |
| AU shape, θ = 2 | 0.363 | 0.259 | 0.222 | 0.238 | 10/11/14/11 |
| AU multi-representation | 0.584 | 0.491 | 0.644 | 0.741 | 20/27/44/53 |
| AU shape + guarded laws | 0.794 | 0.647 | 0.772 | 0.884 | 15/20/30/34 |
| AU unverified | 0.178 | 0.166 | 0.059 | 0.059 | wrong 263/212/301/301 |
| census depth 6 (matched cheap) | 0.744 | 0.744 | 0.744 | 0.744 | 13 |
| census depth 7 | 0.959 | 0.959 | 0.959 | 0.959 | 41 |
| census 8 / census 7 + whole / AU + census | 0.959 | 0.959 | 0.959 | 0.959 | 41 |
| bounded exact memo (A0b, no laws) | 0.881 (pooled) | | | | table 712 constructions |

- **Experience only (no census):** residual-pair shape AU is the efficient route. Typed parameters are worse (they fit fewer
  instances), recurrence gating at θ = 2 is worse at a 120-task horizon (it recruits 10..14 laws instead of 20..54), the raw
  pair is far worse than the residual, and multi-representation helps in the dem history (0.644 against 0.466) and by 0.00 to 0.04 elsewhere.
- **Experience on top of the census adds nothing measurable** (`au-census` equals `census7` to four decimals; no gaps are
  left for a depth-6 improver). Section 5b tests a deeper improver.
- **Possession control:** supplying copies of the acquired laws gives identical results (`supplied-copy` equals `own` to four
  decimals), so the function is in the laws, not in the learner's state. Reset returns to 0.0125.
- **Size-matched random census subsets:** the experience libraries are not larger than 41 laws only for abs (20) and dist (27);
  there the experience libraries do at least as well as random census subsets of the same size (0.584 against 0.169; 0.453
  against 0.403). For dem (43 laws) and mixed (54 laws) the library is larger than the census, the "random subset" is the whole
  census (0.959), and no size-matched comparison exists. The F12 pass is therefore partly trivial (the threshold was met by
  those two histories); do not read it as superiority.
- **History dependence** (au-shape, fresh families): the abs history gives 0.90 on abs and 0.10 on dist; the dist history 0.725
  on dist and 0.225 on dem; the dem history 0.75 on dem and 0.05 on dist. Transfer is large off the diagonal (abs history
  gives 0.70 on dem, 0.825 on comp); the exchange control is not a clean loss in pooled terms (the abs library beats the dist
  library pooled, 0.584 against 0.453), because absorption laws transfer widely.
- **Growth:** restored checkpoints give 0.41, 0.53, 0.58 (abs), 0.28, 0.41, 0.45 (dist), 0.15, 0.26, 0.47 (dem), 0.23, 0.43,
  0.72 (mixed) at 30, 60 and 120 tasks, so functionality follows accumulated experience, not a checkpoint trigger.
- **Valid-but-irrelevant sham:** libraries of valid laws of matching count (verified census-derived laws unrelated to the
  histories) give 0.059..0.119. They are not inert: they fire 95 to 148 times on the tests, so the sham is "valid, largely
  irrelevant" rather than non-firing. Own libraries are 4 to 10 times higher.
- **Novel sizes:** on the 161 targets of size 11..12 the experience libraries lose little (0.503, 0.460, 0.335, 0.708) and
  the census holds 0.950.
- **Misleading, neutral, repeated and unseen-mechanism families** (`mislead`, `neutral`, `repeat`, `idem`) show 0 wrong
  answers everywhere. Misleading near-misses are not over-generalised because every law is verified over its own variables.
- **Conditional acquisition** (guarded laws via G1/G2 rectangles, counterexample-only): +0.16 to +0.31 pooled over the
  universal-only AU arm, with zero wrong answers. Details in section 6.

### 4.1 Whether generalised laws enable acquiring further laws (`receipts2/bootstrap-fresh-a001.json`)

A second-generation law is one adopted from a gap whose target earlier laws had already shrunk. Removing them from the
final library drops the pooled rate from 0.584 to 0.115 (abs), 0.453 to 0.125 (dist), 0.466 to 0.166 (dem) and 0.722 to
0.266 (mixed); second-generation laws are 9, 16, 21 and 18 of the 20, 27, 43 and 54. Without the residual (raw pairs) there is
little second-generation contribution (0.01 to 0.12). Generalised laws therefore make later gaps shorter and later laws
more general and more useful; whole-term laws did not.

## 5. Where the census still wins, and what "beyond" means

At four atoms the evaluator-measurable ceiling under this test set is 0.959 (the remaining 4% are classes the depth-7 laws
cannot reduce). A matched cheap census (depth 6, 13 laws, 0.016 s, 1,260 constructions, 3,328 checks, 0.744) beats universal-only AU in all four
histories and the guarded arm in the dist history (0.647); the guarded arm is ahead in abs, dem and mixed. Acquisition cost units differ: au-shape spends 712 constructions
but 43,592 to 125,628 checks; the census spends 5,360 constructions and 10,496 checks. Seconds: 0.14 to 0.52 for au-shape,
0.22 for the census, 0.016 for census depth 6. Neither unit dominates; elapsed time favours the census.

### 5b. Post-freeze exploratory arm: experience beyond the census (NOT among F1..F17)

The experience channel in AD-DF-02 is capped by its depth-6 improver, which cannot see anything the depth-7 census does not
already know, so `au-census` equalled `census7`. To test whether experience-derived generalised laws can go beyond the census,
the improver depth was raised to 8 and 9 (acquisition charged: 11,176 and 19,384 constructions in total with the depth-7
census; a depth-8 census costs 21,556 and learns the same 41 laws). This arm was not frozen in F1..F17 and is exploratory
(`receipts2/beyond-census-{exposed,fresh}-a001.json`).

| stage | history | census 7 | census 8 | census 7 + AU, improver 8 (= 9) | extra laws |
|---|---|---|---|---|---|
| fresh | abs | 0.959 | 0.959 | 0.959 | 0 |
| fresh | dist | 0.959 | 0.959 | 0.975 | 2 |
| fresh | dem | 0.959 | 0.959 | 0.959 | 0 |
| fresh | mixed | 0.959 | 0.959 | 0.981 | 4 |
| exposed | dist / mixed | 0.950 | 0.950 | 0.9625 / 0.9563 | 3 / 5 |

Zero wrong answers. The gain is small (0.016 to 0.022 on the two histories that produce any gap) but it is real and is not
reachable by a deeper census at that depth: experience-derived generalised laws are the only arm here that exceeds the
census. A 480-task history run was started and stopped by the operator without output (registered as aborted); the effect of a
longer history is untested.

## 6. Conditional law discovery (`receipts2/cond-screen-exposed-a001.json`)

On the 96 shape generalisations that failed universal verification (3 atoms, exposed), counterexamples are retained and
three guard grammars are tried over the pattern's k ≤ 4 parameters: G1 (one rectangle) and G2 (union of rectangles) through
the counterexample-only verifier of AD-DF-01, and G3 (pairwise-projection closure) as a declared control that reads the
domain. Admissible means nonempty, a strict subset of the space, covering at least half the domain and independently
certified by scalar evaluation. Results: G1 admissible 18, G2 admissible 96 (exact on all 96), G3 admissible 64 and 32 G3
guards failed certification (the pairwise closure is unsound without the check, which is why it is a control and never
adopted). A guarded law carries no universal authority: it applies to an instance only after the bound subterms'
value tuples are checked, on all 256 worlds of the task universe, to lie inside the guard (charged to the run). In the
developmental stage 9 to 24 guarded laws were adopted per history, with zero wrong answers.

## 7. Scale (`receipts2/scale-screen-exposed-a002.json`, exposed screen, 120 targets per V)

Laws acquired once at four atoms (49 AU laws in 0.42 s; census 41 laws in 0.22 s) applied unchanged at V atoms; every
answer is checked by arithmetic packed signatures over 4^V worlds (V = 12: 16.8 million worlds). Mean size reduction per target:

| V | AU laws | census laws | exact memo d5 | exact memo d6 |
|---|---|---|---|---|
| 4 | 4.52 | 5.27 | 4.81 | 5.27 |
| 6 | 3.85 | 4.40 | 3.73 | 4.26 |
| 8 | 3.53 | 4.19 | 3.60 | 3.93 |
| 10 | 3.25 | 3.74 | 3.17 | **censored** (1.5 GB cap, 4.1 s) |
| 12 | 3.39 | 3.91 | **censored** (level 4, 1.9 GB) | **censored** |

Zero wrong answers in every arm. Memo build at depth 6: 0.007 s and 0.1 MB at V = 4; 0.031 s and 1.8 MB at V = 6; 0.22 s and
59 MB at V = 8; depth 5 at V = 10 takes 1.0 s and 350 MB; V = 12 cannot hold level 4 under the cap. Law answering is flat
(0.01 to 0.02 s per 120 targets at every V). Verification of answers by packed signatures dominates at large V (1.35 s per
120 targets at V = 12 for the AU arm, versus 0.02 s of answering): the laws need no per-instance check, the verifier is
the independent evaluator. At V = 6 the exact census to depth 10 exists (379,642 constructions): minimal rates on covered
targets are 0.81 (AU laws), 0.97 (census), 0.64 (memo d5) and 0.88 (memo d6); one target was oracle-censored. No exactness is
claimed at V ≥ 8. Census and memo build counts are different units; none is converted to another. The earlier `Census`
table needs world enumeration and took 240 s at V = 10 depth 5; the arithmetic packed table in the comparator (1 s) is a
fairer exact comparator and is the one reported.

**Lifecycle crossover:** the exact depth-6 memo beats the experience-derived AU laws on reduction through V = 8 (3.93 against 3.53
at V = 8) at ≤ 0.3 s to build, but not the census laws (4.19), whose patterns are larger than the table depth. The crossover
against tables is a feasibility threshold: at V = 10 only depth 5 fits under 1.5 GB and its reduction (3.17) is below the census laws (3.74) and
the AU laws (3.25); at V = 12 no table of useful depth fits and the laws are the only exact-and-sound option measured.

## 8. AD-DF-01 work-package gaps now closed or still open

Closed (exposed or fresh): anti-unification over gap pairs; sham and restore arms; joint relational control G3 (as a control);
scale beyond four atoms. Still open: fresh WP-A, WP-B and WP-D tests and WP-D interventions (defeaters, twins, provenance
withdrawal) remain unrun (the owner told the factorial not to be rerun); the history generator is the author's, not an
independent cohort; no native GR04R2 comparator; Environment C not accessed; G3 never promoted.

## 9. Return questions

1. **Genuine functionality beyond the census?** Not at four atoms. Experience-derived laws alone reach 0.45..0.72 (0.65..0.88
   with guarded laws) of a census ceiling of 0.959, with every acquisition operation charged. The experience channel is real
   (gain 0.44..0.71 over the library without the experience laws) but a cheap fixed census dominates. Beyond the census there
   is a small positive result: with a deeper improver, experience-derived laws lift the census from 0.959 to 0.975 and 0.981 on
   two of four fresh histories (section 5b), with zero wrong answers; it was not frozen and the horizon is short.
2. **Different histories, different transferable capabilities?** Yes on the matched family (0.90/0.10, 0.725/0.225, 0.75/0.05
   diagonal against off-diagonal) with broad transfer; growth with experience is monotone at checkpoints; the pooled
   exchange control is not uniformly a loss.
3. **Do generalised laws enable acquiring further useful laws?** Yes: second-generation laws carry most of the function
   (section 4.1); whole-term laws do not.
4. **Conditional discovery and failure boundaries:** counterexamples are retained; G2 exact on 96/96 failed generalisations,
   G1 18/96, G3 control unsound on 32 of 96; guarded laws help (+0.16..+0.31) with no wrong answers but are instance-checked,
   not universal. Failure boundaries: k ≤ 6 verification cap, k ≤ 4 guard cap.
5. **Scale and lifecycle:** section 7. The exact depth-6 memo beats experience-derived laws through V = 8 and is cheap to build
   there; census laws out-reduce the memo from V = 6; memory censors tables from V = 10 (depth 6) and V = 12 (depth 4); laws
   are flat in V and sound at every V checked.
6. **AD-DF-01 gaps:** section 8.
7. **ANAMNESIS readiness:** the precondition (experience that generalises) is now met at the level of generalised laws that
   transfer and enable second-generation laws. Original records, certificates, lineage and acquired-state snapshots are
   preserved (`gaps`, `pool`, `rejected` per learner; checkpoint law counts). No folded recruitment and no retrospective
   replay were implemented. Whether delayed recognition adds anything remains untested, and the census saturation at four atoms
   means a test needs an environment where the census is not saturated.

## 10. Caveats

- AI-only review; one author. Tasks are planted-gadget families, the author's own generator.
- Thresholds F1..F17 were set after exposed screens with those results in view; the fresh stage is disjoint.
  F12 and F15 were partly trivial or tuned (F15's class-overlap threshold was changed from 0.6 to 0.9 before the freeze).
- `learner.py` gained an `improver_depth` parameter and `gen2.py` an `ATOMS`/`configure` hook after the freeze (defaults
  preserve frozen behaviour; the frozen-stage populations are unchanged).
- Peak memory is `tracemalloc` for table builds only; times are `perf_counter`.

## 11. Registration (Workbench R02 route, agent identity, metadata only)

Eleven attempts, source commit `569503434c92c311a8974faed16579d916b69894`, all `verified: true` and `records_checked: true`
(`manifests/library/REGISTRATIONS.json`; run keys `research:run:grimoire-gr05-autodidact-v01:<attempt>:…`). Status is proposed
evidence; registration does not verify, promote or authorise anything.

| attempt | status |
|---|---|
| ad2-boundary-audit-a001 | completed |
| ad2-au-census-exposed-a001 | completed |
| ad2-cond-screen-exposed-a001 | completed |
| ad2-dev-screen-exposed-a001 | completed |
| ad2-predictions-freeze-a001 | completed |
| ad2-dev-screen-fresh-a001 | completed |
| ad2-bootstrap-fresh-a001 | completed |
| ad2-scale-screen-exposed-a001 | superseded |
| ad2-scale-screen-exposed-a002 | completed |
| ad2-beyond-census-a001 | completed |
| ad2-beyond-census-h480-a001 | aborted (no receipt; stopped without output) |

Nothing pushed, merged or tagged. Local commits `91b75527` (freeze), `56950343` (results) and the registration commit after it.

## 12. Recommendation (not authorised)

1. The developmental hypothesis is now supported in the narrow sense that experience-derived generalised laws are real,
   verified, history-sensitive, enable second-generation laws and in one exploratory arm exceed a census of the same depth.
2. It is not yet supported as an advantage over a strong exact comparator at four atoms. The informative regime is a larger
   atom count where the census is not saturated and the exact table is memory-bound; the scale screen shows that regime starts at
   V = 10. A frozen fresh test there needs an oracle-free scoring plan (packed equivalence plus reduction against a stated
   comparator) and an acquisition horizon longer than 120 tasks; the 480-task attempt here did not finish.
3. ANAMNESIS: the precondition (generalising experience) is met in this sidecar; whether delayed recognition adds anything is
   still untested and is the owner's choice.
