# GR06 Wave 1 — Negative and Partial Results (exposed only, seeds 40000..40999)

Package: `Orraea-Odin/grimoire-trace-ad/` (Odin dev-2026-12, `-o:speed -microarch:native -vet`, bounds checks on).
Authority: **proposed / HOLD**. Review kind: **AI-only** (one AI author; no human or independent review has happened).
Scope: exposed development evidence. No predictions were frozen. No blind seeds (50000..50999) were generated. Nothing was pushed, merged, tagged or promoted. No Environment C access.

Contracts used (pulled from ORRÆNIX Workbench R02, verified by revision, length and SHA-256):
- Four-Seat Charter `grimoire-4seat-consolidation-charter-20261219` @ `r-orraenix-646b5442…ef888fd`, 7,686 B, SHA-256 `355952ed…6723a2`.
- Reframed GR06 plan v02 `grimoire-gr06-reframed-dv-trace-plan-20261219` @ `r-orraenix-01483a79…bd0769249`, 13,556 B, SHA-256 `ef9e6e59…b0630e0`.

## 0. Headline

| Gate | Result |
|---|---|
| F0 custody | PASS. 128/128 files of `cbwa-v2`, `kitsune-trace`, `dragonfly-spanner` re-hash identically at start and at close (manifest SHA-256 `4779140c…2ac1a`). The three package receipts match. No tracked file under `rust/`, `rust-native/`, `systems/` or the frozen packages is modified. |
| F1 T1–T8 | **PASS 8/8**, but only after one learner defect was found by T7 and fixed (§2). Counts: 8/7/13/4/13/31/81/34 checks (fuzz loops count as one check; iteration counts are in §2). |
| F2 atlas | Chasm prevalence **4.81 %** of barriers (target ≥ 5 %): **below target, above the 1 % stop line**. |
| F3-A | The prediction "A > B, C, E" is **not supported**. See §4. |
| F3-B | R2_FNF matches R1 with 0 missed wakes and `sibling_recomputed == 0` at every N_bank. R2_FNF is faster than a stored-key exhaustive scan from N ≈ 100. See §5. |
| F3-C | **DV-Trace-AD loses to DR3 in all four streams** (−354 to −646 utility units per doc). Kill rule (2) fires. |
| F3-D | Ossification signal on regime C and on returning A; none on B. Kill rule (3) fires on the exposed data. |
| Kill rule (1) | 0 unsound relaxations (Par commitments). But committed same-entity **links** were wrong in 14.9 % of firings, and almost all wrong links come from laws that the governor had "discharged". See §6. |

**Net reading:** the reframed GR06 mechanism does not, on these exposed seeds, clear its own pre-registered kill rules. The overlay, the governor integration and the ANAMNESIS key work as engineering. The economic claim does not hold. This is recorded as negative/partial and goes to Grim and Lacey for review. I have not tuned toward a pass.

## 1. What was built

`src/` common (RNG, meter), `dv_trace_world` (generator, exact discourse oracle machine), `relax_overlay` (immutable spine + CoW Pomset_Rope with 4-mask summaries, fences, witnesses, discharge/rollback, R2_FNF key), `dv_learner` (conjunction-term laws, Generality-Weighted MDL, subsumption, governor intake, lexicon bank, calibration), `dv_autodidact` (Dragonfly Layer-2 gate, six systems), `gr06_tests`/`gr06_tests2` (F1). `bench/` F1 gauntlet, F2/F3 harness, two development probes. Zero Transformers, generative decoders, external models, network or GPU.

Read-only imports of frozen packages: `cbwa-v2` (law registry, proposer socket, `authorize_with_radius`, `Sealed_Gen_Envelope`, counterexample guard synthesis), `kitsune-trace` (`Trace_Event`, `footprint_make`, FNF), `dragonfly-spanner` (pattern compiler and scan).

## 2. F1 — one real defect, found and fixed

T7 (gold-plated narrow trap) **failed on its first full run** (1 of 81 checks): on one 5 %-prevalence stream the learner never generalised past the narrow term. Cause: `reevaluate` excluded any term once refuted, so a general law refuted by an early counterexample in a small effective window could never come back, and the learner fragmented into 20+ specialisations. Fix: a refuted term may be re-admitted when fresh evidence clears the (stricter) admission bar; the old governor law stays `Refuted`, a new law is admitted. After the fix T1–T8 all pass. Every F2/F3 number in this document was produced after the fix. Earlier development probes (§9) predate it.

Facts about F1 that a reader needs:
- The exact oracle's observational equivalence is the **answer-log hash only**. The final REG register is excluded because no query of a finite document can observe it. The first T5 definition included it and reported 201/2,876 "unsound" Pars; those were an oracle-definition artifact, not learner errors.
- `verify_diamond_confluence` of `kitsune-trace` was **not used**: it works over a kitsune regex Universe. A local concrete diamond check on the discourse machine replaces it.
- T4 compares R2 keys and layers against kitsune FNF over 400 docs × 5 rope shapes: 0 differences. T5: 600 docs, 0 unsound surviving Pars, discharges/rollbacks/surviving Pars all non-zero, `sibling_recomputed == 0`.
- T6: 11 intake/spoof/replay/cost/origin checks, Narcissus collapse, radius authorisation (`Allow_Sandbox_Probe` only at 0 escaped microbits), history-divergence witness on a real pair of discourse candidates, and a check that no undischarged law is presented as proven.
- T7 grid: prevalence {2, 5, 15} % × {good general law, poisoned general law} × 3 streams. Pass means no negative regression and no nested active terms. **At 2 % prevalence a narrow law is not learned at all** (utility 0 where the narrow-only rule would earn about 3,000): with decay 0.985 the effective window is ~67 probes, below the 6-sample support floor. That is a plasticity/support limit, not a regression.
- T8: Ettin flip 301/301 (100 %); envelope seal/serialise/reload/verify over 6 generations with tamper and chain-break detection, 0 drift, ABI 0x00020500; 11,028 read-path queries over 60 docs with 0 mutations and 0 allocations under a counting allocator; a 60-doc DV lifecycle with 0 leaks and 0 bad frees.
- **Caveat on the Ettin flip:** the system reads the agent from clause syntax, and the twin only swaps the participant tokens, so a 100 % flip is close to guaranteed by construction. It shows the system is not memorising surfaces. It does not show deep role understanding.
- **Caveat on the envelope:** the round trip is a byte copy of the 160-byte envelope struct plus digest verification. It is not a serialisation of the learner's state.

## 3. F2 — opportunity atlas (5,000 traces, regime A)

Trace seeds: each of the 1,000 ledger seeds 40000..40999 gives five replicates, doc seed = `hash_mix(ledger, rep+1)`. Every candidate is counted; no gold repair.

| Item | Result |
|---|---|
| Candidates | 39,284 REG barriers (93.8 % oracle-commuting); 153,993 EQ pairs (78.2 % positive, so 21.8 % are false-positive exposure); 3,755 role clauses (36.1 % passive) |
| (a) order/role reversal | 1,356 passive clauses; a static first-is-agent rule is stuck on every one |
| (b) twin delayed resolution | 12.1 % of mentions are twin mentions; 65.8 % of those are resolved by a later clarification (3,054 across a paragraph boundary); 2,973 are never resolved |
| (c) super-entity / polysemy | 22.1 % of mentions sit in a lane with ≥ 2 true entities; trail mentions 100 % (by construction of nesting); polysemous 21.5 % |
| (d) contradictory witnesses | 32.5 % of mention cues are wrong; 57.3 % of entities with ≥ 2 cues contradict themselves |
| (e) multi-hop chasm | **1,889 / 39,284 = 4.81 %** of barriers (5.12 % of relaxable ones) |

Definitions (mine, not from the contract, please review): barrier = adjacent Mention pair in different lanes (they conflict on the REG register). Relaxable = the exact oracle's swap leaves the answer log unchanged. "Local2-stuck" = a REG-observing pronoun sits at i−2 or i+1. Chasm = relaxable but Local2-stuck, i.e. it needs a guarded relax plus discharge (≥ 2 hops). This is my operationalisation of "hops ≥ 2"; a different one would change the 4.81 % figure.

The 93.8 % commute rate means the world is permissive, which makes the REG relax law easy and low-value (see F3-A).

## 4. F3-A — effect-barred fork (5 replicates, 600 docs, budget 600)

Arms are my adaptation of the AD-DF-04 A–E fork to the discourse domain: A full; B REG laws barred by effect (candidates are not considered at all); C no counterexample-split descendants; D REG laws retracted through the governor at doc 300; E sham REG law firing at 60 % independent of the label.

| Arm | Mean net utility (primary) | sd across replicates |
|---|---|---|
| A full | −113,810 | 31,852 |
| B parent barred | −89,605 | 31,459 |
| C no descendants | −113,810 | 31,852 |
| D parent retracted | −94,002 | 31,369 |
| E sham parent | −149,587 | 55,231 |

- **A > B: not supported.** A − B = −24,205 (se 26,334); A won 1/5 replicates.
- **A > C: no effect.** C is identical to A to the unit, although A made 12 rewrite-lineage children. Descendants have no measurable economic role here.
- **A > E:** A − E = +35,777 (se 22,791, t 1.57), 4/5 replicates. Suggestive, not significant.
- **Arm D:** A − D = −19,808 per run (se 395, 0/5 replicates for A). Retracting the REG law *improves* utility in every replicate. The REG law is net-negative under the primary billing, and also under full cone billing (A − D = −18,269).
- **Parent → descendant inheritance is not exercised.** REG, EQ and ROLE laws share no lineage in the governor graph, so "discharged descendant survives parent retraction" reduces to isolation: after the retraction 0 REG laws were active, the non-REG proven count stayed 1 → 1, and 0 refuted laws remained active.
- **Replicate variance dominates.** Run-to-run sd (~32k) is larger than most arm differences. Single-run comparisons in earlier development probes were therefore unreliable.
- **Contradiction stress (30 % wrong-type witnesses), 5 offsets:** the system stays safe by abstaining: abstentions rise from 2,042–5,345 to 8,570–9,005 of ~9,260 queries, and utility falls from −85k..−163k to −364k..−384k per run. Proven-law wrong links under noise (23–496) are not larger than under no noise (390–603), so I see no runaway promotion *relative to noise-free*. The noise-free baseline is itself unsound (§6).

## 5. F3-B — ANAMNESIS delayed resolution (300 probes)

R0 forward-only; R1 exhaustive (recomputes each witness key under a random rope shape); R1s exhaustive scan of stored keys; R2_FNF hash lookup on (surface, layer-adjacent conflict-edge multiset hash, presence mask).

| N_bank | wakes R1 | wakes R2 | missed R2 | R0 misses | R1 recompute ns/probe | R1s stored-key ns/probe | R2 ns/probe | R2 index build ns/witness |
|---|---|---|---|---|---|---|---|---|
| 10 | 1 | 1 | 0 | 1 | 710 | 37 | 65 | 1,350 |
| 100 | 6 | 6 | 0 | 6 | 7,508 | 129 | 79 | 255 |
| 1,000 | 43 | 43 | 0 | 43 | 60,088 | 993 | 118 | 174 |
| 10,000 | 539 | 539 | 0 | 539 | 682,035 | 15,618 | 548 | 226 |

`sibling_recomputed == 0` throughout. Crossover: R2 beats the recomputing exhaustive baseline at every N; against a stored-key scan it wins from N ≈ 100 per probe (and sooner counting a one-off index build over 300 probes). Wall-clock on this machine, single thread, warm. Caveats: the wake predicate is **structural** (same surface and equal R2 key), not an exact entity-resolution oracle; wake counts are small (1–539) and R0's "misses" are all of them by construction, because the bank holds cross-document witnesses. This shows key invariance across rope shapes and index soundness, not that the wakes are useful.

## 6. F3-C — economics against five incumbents, and dispatch

Equal probe budget (1 per stream doc). Primary billing = one summary descent per query. Sensitivity = also bill every cone event. Utility = 60·correct − 180·wrong − metered cost units.

| Stream (docs) | DR3 | DR0 | Eager | Offline | DV-Trace-AD | DV − DR3 per doc [95 % CI] |
|---|---|---|---|---|---|---|
| stationary (600) | +212 | −432 | −173 | −223 | −142 | −355 [−376, −333] |
| shift at t=250 (600) | −1,145 | −1,388 | −1,745 | −1,696 | −1,650 | −505 [−548, −462] |
| A→B→A (600) | −532 | −959 | −1,000 | −1,185 | −1,118 | −586 [−644, −527] |
| short (40) | +219 | −412 | −63 | −406 | −427 | −646 [−736, −556] |

- **Kill rule (2) fires:** DV does not beat DR3 in any stream, in either billing.
- DV beats Offline in the three 600-doc streams (+47 to +81 per doc, CIs exclude 0) and loses to it, not significantly, on the short stream. DV beats DR0 only in the stationary stream.
- DR3, a simple exact repeated-surface register with calibrated abstention, is the strongest system. DR3 is the only system with positive utility (stationary and short streams). Every learned-trace system (Eager, Offline, DV) is negative in all four streams.
- Library-size sensitivity (|L| ∈ {16, 48, 128, 512}): billing every absent law per evaluation (linear dispatch) makes learned systems lose by orders of magnitude; one trigger-index lookup per evaluation removes that. This is an analytic add-on over the measured evaluation count, not a re-run.
- Wall-clock dispatch microbench (11,476 real candidates, synthetic random trigger libraries, parity 0 violations): for 3-atom triggers linear is fastest at |L| ≤ 48, the trigger index at |L| ≥ 96 (bit-plane gating wins only at |L| = 64 and 128, by small margins). Timings are noisy and hit rates are high (up to 1.0) because the atoms of real candidates are dense; treat the crossover as approximate (|L| between 48 and 96).

**Soundness (kill rule 1).** 0 unsound surviving relaxations in every run. But in the stationary stream DV committed 1,139 wrong same-entity links in 7,654 firings (14.9 %). In F3-D on regime A, 259 of 260 wrong links came from laws with `proven = true`. A "discharge" here means 6 clean concrete re-verifications, and the re-verification only rejects merges that unify conflicting clarifications or types, so it passes many wrong merges. The governor receives a verifier that is weaker than the oracle, and "proven" in the learner does not mean sound. Strictly read, kill rule 1 fires at the link level.

## 7. F3-D — plasticity fork (200 docs per regime A→B→C→A′, +200 probes at each boundary)

H0 on A: 810 committed Pars, 0 unsound; learner sealed into a generation envelope (verdict `Ok`, digest `936b984a…`); a replayed learner hashes to the same digest (drift 0).

| Regime | H1 (first 3 docs) cons / fresh | H32 diff cons − fresh (first 32 docs) | Ceiling diff (last 100 docs) | Ossification signal |
|---|---|---|---|---|
| B | −1,893 / −663 | −117 [−351, +117] | +129 [+45, +213] | no |
| C | −1,587 / −586 | −421 [−658, −183] | −116 [−165, −67] | **yes** |
| A′ | −2,298 / −706 | −283 [−541, −26] | −186 [−254, −119] | **yes** |

- Restoration on A′ (per doc, last 100): continuing consolidated −355, reload-from-A-only −206, fresh −168, end of first A −99. Reload beats continuing by 152 per doc, so what B and C taught the continuing learner hurt it on return.
- H1 is worse for the consolidated learner in every regime: it reacts badly to the first documents of a new regime.
- The **ossification tolerance was not pre-registered**. The signal flag is "upper 95 % CI below zero", my own convention, for Lacey to replace.
- "Reload" is a deterministic replay of the A stream verified against the sealed digest. It is not a serialisation of the learner.
- The fresh baseline for each regime has the same probe budget and a clean lexicon bank. The consolidated learner's lexicon bank (4 snapshots, restoration by snapshot choice) did not prevent the loss.

## 8. Exposed-seed parameter iterations that touched the results (disclosed)

All of these were made while looking at exposed seeds, before the sweeps in this document:
- Probe budget 120 → 200 during development; final sweeps use 1 probe per stream doc. Offline/DR1/DR3/Eager draw 3 per doc up front; DV paces 1–6 by a disagreement EMA.
- `MIN_SUPPORT` 8 → 6; stratified probe draw over kinds (reg, eq, role, type) because random draws almost never probed roles.
- Dragonfly gate: `pat_gap(0,400)` → `pat_gap(0,40)` and custom `GATE_LIMITS` (the default compile limits gave `Program_Too_Large`).
- Lexicon bank: mention cues demoted to noisy votes; only exact clarification cues drive snapshot selection. Before this, DR3's score swung between runs.
- **Primary billing changed from full cone traversal to a summary descent per query** (cone events are kept as a sensitivity counter, weight 0). This decision removes most of the REG relaxation's benefit; under cone billing the REG law is still net-negative (§4).
- T7 learner fix (§2). The `bar_reg` arm first left barred candidates visible, which inflated the disagreement signal and drained the probe budget, making B look worse than A by an artifact. It was fixed so a barred candidate is invisible, and the arms were re-run over five replicates.
- DV role law: in several 600-doc runs the DV learner did not learn the passive-role law while Offline did. With 5 replicates this is probe-draw luck, not a reproduced defect.

## 9. What was not run or not proven

- No Wave 2, no blind seeds, no predictions freeze.
- `Distinction_Origin`/`Missing_Distinction_Witness` were exercised on discourse pairs (T6) but are not wired into the learner's live loop.
- The `sys_probe` and `world_probe` outputs in `receipts/dev-*.stdout.txt` are development probes from before the T7 fix and before the final billing. They are not evidence.
- Wall-clock figures (F3-B, F3-C dispatch) are single-machine and noisy.
- DR1's cost (~1,000 units per doc) comes from billing a ±2-paragraph window scan per mention; a cheaper window implementation would change its rank. It is last in utility regardless.

## 10. Reproduce

```powershell
powershell -File Orraea-Odin\grimoire-trace-ad\build.ps1 -Target f1_gauntlet
powershell -File Orraea-Odin\grimoire-trace-ad\build.ps1 -Target gr06_harness
G:\grimoire-trace-ad-target\f1_gauntlet.exe Orraea-Odin\grimoire-trace-ad\receipts\f1-final.json
G:\grimoire-trace-ad-target\gr06_harness.exe all Orraea-Odin\grimoire-trace-ad\receipts
```

SHA-256 manifest: `receipts/GR06-MANIFEST.sha256` (source, bench, receipts, this file, F0 tree manifest).

## 11. Addendum 2026-12-20: receipt defect and review audit

Added after the Wave 1 commit (56f83f48) and registration (a001–a009). Nothing above is rewritten; corrections are stated here.

### 11.1 The JSON receipts registered in a002–a007 did not parse

Odin's `fmt` reads `{` as the start of a format directive, so every literal brace in the JSON templates was replaced by `%!(MISSING ...)` text (1–111 per file). The registered files `f1-final.json`, `f2-atlas.json`, `f3a-…`, `f3b-…`, `f3c-…`, `f3d-…` are therefore not valid JSON. The values were intact. The emitters now pass literal braces through placeholder bytes (`bench/gr06_harness.odin` `jraw`/`emit`, `bench/f1_gauntlet.odin` `jprintf`). All six receipts were regenerated with the same code and seeds. All six now parse. A key-by-key comparison over 931 (key, value) pairs, excluding wall-clock fields, found 0 differences, and the console text is identical. The old files stay in git history at 56f83f48 with their registered hashes. The same rebuild also cleared a `-vet` warning in the harness that I had missed (the F3-B scratch overlay kept a pointer to a caller's spine; it was never read after scope, and is now cleared before return). `receipts/harness-all.stdout.txt` adds the F3-A and F3-B console output that was not saved before. A second custody gap: the repository ignores `*.txt`, so the `.stdout.txt` receipts registered in a002 and a006–a008 were on disk but not in commit 56f83f48. The addendum commit adds them explicitly.

### 11.2 What "discharged" means here (the 259/260 question)

`learner_note_verify` (`src/dv_learner.odin`) calls `law_discharge` once a term has fired with **6 consecutive concrete checks and 0 failures**. The concrete check (`merge_conflicts`, `src/dv_autodidact.odin`) only rejects a merge that would unify two different clarified types or two different trail marks. It never consults the oracle or a probe label. A merge of two identical-surface twins with no clarification on either side passes it. After discharge, `proven` terms skip the concrete check entirely. A proven term is refuted only if a later oracle probe happens to sample one of its firings and finds it wrong. Every probing system's probe budget is spent by about doc 150–204 of 600 (§11.3). After that, a proven law cannot be refuted for the rest of the stream. Stationary stream: 472 of DV's 1,139 wrong links come from proven laws (4,485 proven firings).

### 11.3 Probe budgets run out before the regime change (confound in F3-C)

`bench/cost_audit.odin` replays the F3-C streams with the same seeds and budgets; output in `receipts/cost-audit.stdout.txt`. It reproduces the F3-C correct/wrong/abstain counts exactly.

| System | Probe budget empty at doc (stationary / shift_t250 / A_B_A / short_40) |
|---|---|
| DR1, DR3, Eager | 199 / 199 / 199 / 13 |
| Offline | 150 / 152 / 150 / 9 |
| DV-Trace-AD | 185 / 166 / 204 / 4 |

So in the shift stream, no system has a single probe left when regime B starts at doc 250. In A_B_A, DV has 4 and the others none. After the shift, DR3 answers 197 right and 3,955 wrong; DV answers 321 right and 4,070 wrong. **The F3-C results for shift_t250 and A_B_A measure what happens when no system may observe the new regime. They do not test adaptation.** In short_40, DV spends its 40 probes by doc 4 and abstains on 621 of 651 queries; that number reflects DV's pacing rule (it starts at the 1–6 probe ceiling), not its learning. F3-D is not affected the same way, because each regime boundary there grants +200 probes.

### 11.4 Why DV loses to DR3 in the stationary stream: cost, not wrong answers

| Stationary, per doc | Answer value (60·correct − 180·wrong) | Metered cost | Net |
|---|---|---|---|
| DR3 | +356 (5,592 right, 676 wrong) | 144 (scan 75, dispatch 29, probes 40) | +212 |
| DV-Trace-AD | +489 (5,965 right, 359 wrong) | 631 | −142 |

DV makes **fewer** wrong answers than DR3 (359 vs 676) and earns 133 more per doc from answers. It loses because the trace machinery costs about 516 units per doc beyond scanning and probes: evidence reads 148, FNF edges 80, verification 76, relaxation 69, dispatch 62, match attempts 54, index updates 20, rollback 5. The cost weights (`COST_WEIGHT`, `src/common.odin`: Verify 8, Relax 4, Fnf_Edge 2, Dispatch 2, probe 40, and so on) are **my own choice**; the contract did not fix them. The stationary verdict reverses if DV's total cost falls below 277 per doc, which means the trace overhead must be about 3.2× cheaper. Kill rule (2) therefore rests on an unregistered exchange rate between cost units and answer value. That rate should be fixed before any Wave 2 freeze.

### 11.5 Replicate variance in F3-A

Arms already share documents and probe seed within each replicate (common random numbers: probe seed k, doc offset 53k). The sd ≈ 32,000 is across replicates for a 600-doc total, i.e. about 53 per doc. When two arms follow the same learning path the paired difference is tight: A − D has se 395. When an arm changes what gets probed (B bars REG candidates, so the pacing and probe draws diverge), the two learners follow different paths and the paired se becomes about 26,000. The variance comes from the learner's path dependence on its probe draws, not from unpaired sampling.

### 11.6 What the 4.81 % chasm number is

The code (`run_f2`) counts a **barrier** as two adjacent Mentions in different lanes. A barrier is a **chasm** if the oracle says the swap commutes AND a pronoun sits at position i−2 or i+1. This is a positional proxy for "needs ≥ 2 hops". No relaxation search was run to measure hop counts. It is not the definition behind AD-DF-04's 0.13 % (a different world and a different measure), so the two numbers are not comparable, and a "37×" ratio between them is not meaningful.
