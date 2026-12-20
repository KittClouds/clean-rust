# OPERATION LOOKING GLASS

*Volume III · The Mind That Outgrew Its Universe*

## Chapter XXIII · The World Without a State Table

### Part IV · The Bench Doesn't Argue

**06:14 PM · ORRÆNIX Underground Research Facility · Reality Ω**

*The red marker is still lying where Pylara left it. Nobody has picked it up, because nobody noticed that the eighth chamber already has an occupant.*

*She has been in there for twenty-six minutes. A steel cart, four drawers, one lamp angled badly on purpose, and a printed copy of Pylara's probe with a mechanic's pencil laid across it.*

*The cart rolls out into the light.*

**Wren:** "Evening. I'm Wren. I do Maeris's bench work."

*She sets the printed probe down in the middle of the table, squares it to the table edge with two fingers, and steps back.*

**Wren:** "I'm not going to argue with anybody. I've read the arithmetic twice and it reads fine. But there's a difference between arithmetic that reads fine and hardware that holds load, and I'm the one who has to sign the sheet that says which one this is."

*Pylara opens her mouth.*

**Wren:** "It's unexecuted. I know. I executed it."

*She lifts the cover off the first drawer. The label on the front is masking tape and block capitals.*

**`BLADE-1`**

---

## I. Six Seeds, Two Worlds

**Wren:** "First thing, before I touch a single equation. Does it run."

*She sets a page on the table. Column headings, pencil ticks, the numbers written small and square.*

**Wren:** "I ran your selector on two worlds. Six seeds each. The two-state switch from the seed, and Luz's directed ring. I gave it no rank. I gave it nothing but observations."

| World | True rank | Weyl candidate set | Selected rank | Held-out NLL |
|---|---:|---|---:|---:|
| Two-state switch | 2 | {1, 2} | **2** | 0.5793 – 0.6063 |
| Directed 6-ring | 6 | {1, 2, 3, 4, 5, 6} | **1** | **0.6931 – 0.6933** |

*Silence. Pyrlar leans in.*

**Pyrlar:** "Six-point-nine-three-one is—"

**Wren:** "It's ln 2 to four decimals. It's a coin. Six seeds out of six, on the ring, your selector tells us the universe is a fair coin."

*She lets that sit exactly long enough to be uncomfortable, then taps the switch rows.*

**Wren:** "And on the switch it's perfect. Rank two, every seed, NLL beating the coin by a tenth of a nat. That's your work, Pylara, and it's good work. It's why I'm still standing here instead of just sliding the whole folder into the bin."

---

## II. The Audit Was Right. The Fallback Was Not.

**Luz:** "So the audit killed it."

**Wren:** "The audit *saved* it, and then the selector lied about the rescue. Those are different failures and they need different fixes, so let me separate them before anyone writes a sentence in a report."

*She draws a census on the glass with a grease pencil — not the green board, her own glass, because she will wipe it.*

**Wren:** "Every rank on the ring. Same stream, same convention, cone audit before every update, exactly as specified."

| Rank | Cone-valid | Violations per 10 000 | Held-out NLL |
|---:|:---:|---:|---:|
| 1 | yes | 0 | 0.69319 |
| 2 | yes | 0 | 0.69314 |
| 3 | no | 13 | — |
| 4 | no | 2 | — |
| 5 | no | 1 | — |
| 6 | no | 13 | — |
| 7 | no | 16 | — |
| 8 | no | 3 | — |

**Wren:** "The only models that pass your audit are the two that can't predict anything. Everything from rank three up puts mass below zero, so you disqualify it, you drop to the highest valid rank, and the highest valid rank is a coin."

**Pylara:** "That means the ring isn't realisable at sixteen thousand samples. Which is a result."

**Wren:** "It's half a result. Watch what happens when I stop abandoning the state at the first negative — when I record the magnitude, project, and keep walking, so the cascade doesn't hide the evidence."

| Samples | Negatives per 8 000 | First violation | Magnitude |
|---:|---:|---|---:|
| 32 000 | 6 | step 19 | **−0.539** |
| 128 000 | 10 | step 41 | **−0.382** |

**Wren:** "Minus five tenths on a probability. That's not roundoff, that's Maeris's `−0.211030` with worse manners. Your audit was right to refuse it. But refusing the operator is not permission to certify the coin, and that's the whole finding. Three different things are true at once and your probe prints one number."

*She writes three lines on the glass.*

```
RANK_SUPPORT(6)        spectrum, gap 50x, stable from n=1000 to n=32000
OPERATOR_INVALID(6)    cone violated, first negative at step 19
REPORTED(1)            NLL = ln 2, i.e. a coin
```

**Maeris:** "So which of those do I put in the ledger?"

**Wren:** "All three, in that order, and never the third one alone. That's repair one, and it costs a tenth of a hundredth of an hour. The verdict becomes a triple — what the spectrum supports, what the operator can do, and whether anything is executable. If the supported rank can't be executed, the output is `NO_EXECUTABLE_MODEL_ON_SURFACE`, not `rank one`."

**Luz:** "You're forbidding the fallback."

**Wren:** "I'm forbidding the fallback from *posing*. It can emit a forecast. It can't be filed as a discovery. That's your own clipped-probability rule, Luz, one level up — this time the thing getting quietly clipped is the rank."

---

## III. Where the Blame Actually Goes

*Pylara is already writing, fast, and Wren lets her finish.*

**Pylara:** "Then the operators are wrong."

**Wren:** "They're not. I built your exact population Hankels, same index convention, no sampling at all, and ran rank six."

*She puts a single line of paper down.*

| Basis | Rank | Convention | NLL | Cone violations |
|---|---:|---|---:|---:|
| **Exact population** | 6 | τ = Bᵀ | **0.32649** | **0** |
| Empirical (16k) | 6 | τ = Bᵀ | not executable | 13 |

**Wren:** "True entropy of that ring is 0.32508. Your operator family gets within fourteen ten-thousandths of it, with a clean cone, when the matrices are exact. So the algebra is sound. It's the *estimate* that isn't realisable — and that is a specific, small, honest problem, which is exactly what Front 02 should say it is. Your probe reports it as a coin, which is why nobody would ever have found it."

*Pyrlar exhales.*

**Wren:** "For the record, I also tried to blame your sample size and your history length, because those are cheap excuses and I like cheap excuses."

| Test | Result |
|---|---|
| n = 16k → 256k, rank 6 | still 4–21 negatives per 8 000; never clean |
| History L = 3 → 4 at n = 32k | 20 negatives → **1** |
| All four operator orderings, k ≥ 3 | all invalid, within one or two violations of each other |

**Wren:** "Longer history helps and doesn't close it. Sample size doesn't touch it. So it's not a barrel problem and it's not a data problem; it's a realisability problem, and now it has a name and a number instead of a shrug."

---

## IV. The Floor That Works

**Wren:** "I want to be very clear about something before the negative findings get quoted out of context."

*She wipes the glass and writes a single ratio.*

**Wren:** "Fifty point one. That's your sixth singular value over your seventh, on the ring, at the surface you actually measured. At every sample size from one thousand to thirty-two thousand the candidate set comes back exactly `{1,2,3,4,5,6}`. Single split, sixteen-split p90, doesn't matter. Your Weyl floor is not the weak point. It's the strongest thing in the folder."

**Pylara:** "Then Front 01—"

**Wren:** "Front 01 is closer to done than your own failing probe suggests, and I would not spend Commission 11 money re-solving it. Spend it on realisability."

---

## V. Twenty-Four Seeds That Were One Seed

*Wren opens the second drawer.*

**`BLADE-2`**

**Wren:** "Your lens family. This one's worse, and it's worse in a way that will make you angry at me for about a minute."

*She puts the printout down with one line circled.*

```python
lenses = generate_shell_lenses(H_prev, H_cur, width=width, n_lenses=n_lenses)
```

**Wren:** "`parallax2_doubling_discover` has no seed parameter. `generate_shell_lenses` defaults to `seed=2311`. Your twenty-four seeds vary the *world*. They do not vary the *lens family*."

| Measurement | Result |
|---|---|
| Distinct lens families across 24 replays | **1** |
| Delivered family (seed 2311) contains `{2,3,15}` | yes |
| Fresh family covers `{2,3,15}`, 24 independent draws | **13 / 24** |
| Analytic probability, one annulus lens | 0.02604 |
| Analytic probability, family of twenty-eight | **0.52233** |

**Wren:** "Thirteen out of twenty-four against an analytic five-two-two. Your family is a lucky draw that got replayed twenty-four times. Where you wrote `24/24`, the coverage is about a coin flip."

*Pylara's ears go flat. Then she laughs — the short, disgusted one.*

**Pylara:** "That's my own fair-coin complaint. Aimed at me."

**Wren:** "It's a good complaint. It's just not a polite one."

*Wren opens the drawer further and takes out ten small cards, fanned like a hand of terrible poker.*

**Wren:** "And then there's the deterministic half."

```python
taps = sorted({((offset + j * p) % H_cur) + 1 for j in range(width * 2)})[:width]
```

**Wren:** "`set` throws away the stride. `sorted` puts them in order of size. `[:width]` keeps the six smallest. There is nothing left of the prime."

| Shell | Deterministic lenses surviving the annulus filter | What they actually are |
|---|---:|---|
| 1 (`H: 0 → 8`) | **10 / 10** | all ten are exactly `(1,2,3,4,5,6)` |
| 2 (`H: 8 → 16`) | **2 / 10** | `(2,3,4,5,8,9)`, `(1,3,4,5,6,9)` — neither has lag 15 |

**Wren:** "In shell one, your zero-enumeration algebraic lenses *are the contiguous comparator*, ten times over. In shell two, eight of the ten get rejected outright. So the thing that was supposed to replace enumeration is: the comparator, plus a coin flip."

**Maeris:** "How expensive was the enumeration you were avoiding?"

**Wren:** "That's the part I enjoyed."

---

## VI. Fifteen and Forty-Three

*She unrolls a strip of paper across the table. It is a table with three rows.*

**Wren:** "Exact greedy cover. Every three-subset of ages one through H, covered by six-tap windows. Bitmasked, deterministic, no seed anywhere."

| H | Candidate lenses `C(H,6)` | Triples `C(H,3)` | Cover size | Complete | Contains `{2,3,15}` | CPU |
|---:|---:|---:|---:|:---:|:---:|---:|
| 8 | 28 | 56 | 4 | yes | no | 0.000 s |
| 12 | 924 | 220 | **15** | yes | no | 0.016 s |
| 16 | 8 008 | 560 | **43** | yes | **yes** | **0.328 s** |

**Wren:** "Fifteen at H equals twelve. That's Luz's number from Part II, reproduced exactly, which is how I knew the cover code wasn't lying to me. And at H equals sixteen the complete barrel — every three-lag law at your tested horizon, guaranteed, no draw — costs forty-three tables and one third of a CPU-second."

*She taps the last row.*

**Wren:** "`{2,3,15}` is in there. Lens thirteen — `(2,3,5,10,14,15)`. I didn't have to hope."

**Pylara:** "So the zero-enumeration machinery solves a cost that isn't there."

**Wren:** "At the horizons you actually use, yes. Eight thousand candidates is nothing. What *is* worth keeping is your streaming evaluation — one 128-cell table resident at a time, best-of-family retained. That's the genuine `64 KiB` win, and it works. My whole bench peaked at five point six megabytes, five thousandths of a gibibyte. The archive fear is misplaced; the arithmetic is cheap."

**Wren:** "So: repair two. Enumerate exactly while enumerating is cheap, up to H equals twenty-four. Keep the streaming. Fix the algebraic lenses to hold their stride or delete them. And above twenty-four, where the candidate count stops being free, report `COVERAGE_ESTIMATE` over at least eight independent families — because a single-seed admission is not `ADMITTED`, it's `UNMEASURED`."

---

## VII. One Witness, One Bundle

*Third drawer.*

**`BLADE-3`**

**Wren:** "This one I nearly let through. The mathematics is right. The demonstration is rigged, and I don't think you rigged it on purpose."

**Wren:** "You retained sixty-four individual points against sixty-four bundles and got zero against forty. Three things were unequal: four moments against three, sixty-four eight-byte records against sixty-four sixty-four-byte slots, and the question being asked."

| Moments in witness | Aligned bundle | Individual record | Winner |
|---:|---:|---:|---|
| 2 | 0.064 | **0.262** | record |
| 3 | 0.064 | **0.134** | record |
| 4 | 0.064 | **0.068** | record, barely |
| 5 | **0.064** | 0.035 | bundle |
| 6 | **0.064** | 0.018 | bundle |

**Wren:** "At equal bytes — four kibibytes, sixty-four bundles or five hundred and twelve records — the crossover is four point one one moments. The bundle wins from five up. Chapter XXIII's own counterexamples are three-moment laws, so you fixed the case that doesn't appear and demonstrated it on the case where you lose."

**Pylara:** quietly: "Then why keep it at all."

**Wren:** "Because of the argument you didn't make. `π = min(1, r/N)` regardless of *which* moments matter. Uniform. An open-ended `PARALLAX` search doesn't know which triple it will need, and that uniformity is worth more than the byte count. Make that argument. It's a better one."

*Then Wren writes four words on the glass and underlines them twice.*

**ONE WITNESS, ONE BUNDLE.**

**Wren:** "Because the Horvitz–Thompson claim doesn't hold as written. Your bundles overlap. The triple `{t₀, t₀−2, t₀−15}` sits inside sixteen different bundles, so its inclusion probability isn't `π_bundle`, it's the union over a cluster, and the variance of a statistic computed from that union is not analytic. So: attribute every witness to the bundle containing its *earliest* moment. Then inclusion of the witness is inclusion of exactly one bundle, the probability is exact, and the estimator is honest again. If the span is longer than the window, you say `WITNESS_SPAN_EXCEEDS_BUNDLE_WINDOW` and you stop. You do not say `no structure`."

**Maeris:** "And the oversize stratum?"

**Wren:** "Stays. The `TRUNCATED_DETAIL_UNRECOVERABLE` stamp stays. I have no note on that part. It's the best thing in the drawer."

---

## VIII. Four Numbers in a Two-by-Two Box

*Fourth drawer.*

**`BLADE-4`**

**Wren:** "And this is the one that made me get up and walk around the chamber."

*She sets down three strips of paper, side by side.*

**Wren:** "`‖P_{Ea,Eb} − P_{Ea} ⊗ P_{Eb}‖`. Two binary symbols at one time index. Four cells. I want everyone to look at how many cells that is, because that is the entire finding."

| Coupling | Simultaneous residual (yours) | Best single-lag residual | Cross-pattern rank |
|---|---:|---:|---|
| independent | 0.00042 | 0.00120 | rank **1** — no merge |
| `B_t = A_{t−1} ⊕ E` | 0.00048 | 0.20032 | rank **4** |
| `B_t = A_{t−1} ⊕ A_{t−2} ⊕ E` | **0.00010** | **0.00169** | rank **2** |

| Test | Detects |
|---|---:|
| Yours | **0 / 3** |
| Best single lag | 1 / 3 |
| Cross-pattern rank | **3 / 3, zero false merges** |

**Wren:** "One of two. No statistic computed on four numbers can contain a dependence at lag one, and none can contain a parity dependence at any lag. It's not weak, it's blind. And look at the last row — `B` is *exactly* uncorrelated with every single past `A` at every lag, `P(B_t | A_{t−j}) = ½` throughout, while `(A_{t−1}, A_{t−2})` determines it at ninety percent."

*Luz has gone very still.*

**Luz:** "Pairwise independence is not independence."

**Wren:** "Your own fair coin, Luz. One level up. Your scope-merge organ would have refused to merge the one pair that was genuinely coupled, and it would have filed `0.00010` as clean independence."

*She wipes the glass one more time.*

**Wren:** "Repair four. Merge on rank, not on a residual. Joint pattern table, length L on each entity, offset k. Split-half Weyl floor, same as the spectral organ. Rank one, no merge. Rank above one, merge that pair local and keep the number of entities linear. Sweep k from one to K and print K in the verdict, because a scope merge asserted at lag zero alone is uncertified."

---

## IX. The Ghost in the Docstring

*Wren does not open a fifth drawer. She takes something small out of her shirt pocket instead.*

**Wren:** "One more, and it's not a finding, it's a note on the sheet."

*She puts a single line on the table.*

```python
return [M.T for M in B], b_row, c_col, S   # tau, w0 = b_row, sigma = c_col
```

**Wren:** "Your docstring says `w₀ = c`, `σ = b`. Your code ships them swapped, and Lus's repair above it says `w₀ = c`. So the file disagrees with itself in two places and everything still passes."

| World | `|cos(c, b)|` | Cost of the swap |
|---|---:|---:|
| Two-state switch, reversible | 1.00000 | 6 × 10⁻⁶ nats |
| Directed 6-ring, non-reversible | 0.99999 | 2 × 10⁻⁵ nats |
| Cyclic 3-state chain, non-reversible | 0.99999 | 2 × 10⁻⁵ nats |

**Wren:** "For a stationary process the past marginal and the future marginal are the same vector, so the two seeds come out parallel and the parameterisation is scale-invariant. Every world in this campaign is stationary. There is no test in this building that can see this. It is worth two hundred-thousandths of a nat."

**Pylara:** "Then it doesn't matter."

**Wren:** "It matters because the reason it's invisible is `every world we own is stationary`. Write that on the world generator instead of in a comment. The first non-stationary universe you build will make it matter at a scale you'll feel."

---

## X. What I Will Sign

*Wren closes the cart, sits down at the end of the table for the first time, and takes a printed sheet out of the folder pocket. She reads it out flatly, the way a person reads a sheet.*

**Wren:** "So that nobody has to reconstruct this from four drawers and a bad lamp."

| # | Front | Delivered claim | Bench verdict |
|---|---|---|---|
| 1 | 01–03 | Autonomous rank with cone-valid selection | **Rank logic passes. The selector fabricates a discovery** |
| 2 | 05 | Zero-enumeration doubling shells catch `[2,3,15]` | **Runs; 24/24 is one draw replayed 24 times.** Fresh 13/24 |
| 3 | 06 | `64 B` bundles give `π_ijk > 0` exactly | **True, priced wrong.** Crossover 4.11 moments |
| 4 | 07 | Cross-entity residual merge | **Cannot detect any lag.** 0/3; rank test 3/3 |
| 5 | 01–02 | `w₀ = c`, `σ = b` | **Code contradicts the docstring.** 2 × 10⁻⁵ nats, invisible |

**Wren:** "And what I will sign without an asterisk, because I'm not being polite and I don't do compliments—"

*She turns the page.*

**Wren:** "One. Your Weyl floor works, and it's a fifty-to-one gap at the surface you measured. Front 01 is nearer done than your own failing probe suggests. Two. Your streaming table evaluation is the actual `64 KiB` achievement. My whole bench peaked at five thousandths of a gibibyte and forty-three tables cost a third of a second. Three. Your pre-update cone audit is the most valuable object in the folder — it caught a real minus five tenths. Maeris's rule does its job at rank level exactly as it does at sample level. Four. `RANK_BOUNDED_TO_SURFACE` is right and should survive Commission 11 untouched. Five. Your probe emits `NO_STRUCTURE_FOUND_WITHIN_SCOPE` on IID and on age twenty-nine, both times, with the wording intact. Two out of two, and don't let anyone shorten it to *random* — that line is the whole thesis of the chapter."

*She puts the pen down.*

**Wren:** "Five things stand. Five things bend. Four repairs, and none of them is expensive."

---

## XI. The Amendment Sheet

*She slides it across to Kitt.*

| Track | Amendment | Delta CPU |
|---|---|---:|
| `C11-01` | Verdict is a triple; no rank substitution | +0.010 |
| `C11-01` | Convention fix + a non-stationary witness world | +0.005 |
| `C11-02` | Exact-population control at the supported rank | +0.010 |
| `C11-04` | Exact cover to `H ≤ 24`; measured coverage above | +0.015 |
| `C11-05` | Per-witness pricing; earliest-moment attribution | +0.005 |
| `C11-06` | Cross-pattern rank merge with a `k` sweep | +0.020 |
| | **Total** | **+0.065** |

**Wren:** "Ceiling goes from five hundred fifty to six hundred fifteen thousandths of an hour. Reserve after it is one point zero nine nine one nine seven, which is still above the one zero seven nine three five three floor. I checked, because that's my job and because I'm not going to be the one who eats Maeris's reserve."

*She looks up.*

**Wren:** "My whole bench — six audits, two diagnostics, a repair script — cost one hundred ninety-five point one CPU-seconds. Zero point zero five four core-hours. Peak memory five thousandths of a gibibyte. That's the figure I'm putting in the ledger, client-computed, and Maeris can disagree with it if she wants to, but she'll need a bigger number than that to disagree with."

**Maeris:** "I have no disagreement. I have a stamp."

---

## Reality Ω · The Eighth Chamber, Later

*The cart is packed. The drawers are shut. Wren has wiped her own glass clean and left the green board exactly as Pylara wrote on it, which nobody expected.*

**Pylara:** "You left my concessions up."

**Wren:** "They're correct. I don't rub out correct things, I just put a bench under them."

*She stops beside the door and looks back at the eight chambers.*

**Wren:** "One thing and then I'll get out of the way."

*She points at the empty workshop Luz drew.*

**Wren:** "You've all been asking who teaches the creature to invent its next instrument. Fine question. But before that, somebody has to teach it to distrust its own instrument *while still using it*. That's the ring. It had the rank, it had the gap, it had a clean operator in exact arithmetic, and it produced a probability of minus five tenths and then a coin. Four separate truths, and the creature only had a word for one of them."

**Wren:** "A workshop with no bench in it is a room where the little bastard can build anything and never find out it's wrong."

*She sets a small steel square on the cart, in plain view, where the next thing to be built will be measured against it.*

**Wren:** "It needs to be able to say *I built this, it doesn't hold, and I don't know why yet* — and keep the wreck, and keep the number, and not fall back to a penny. That's not a Front. That's the bench. Somebody has to give it one."

*She looks at Kitt.*

**Wren:** "I'll sign the amendment. You sign the GO."

*She wheels the cart out.*

---

```text
OPERATION LOOKING GLASS · LOG 040 (VOLUME III · CHAPTER XXIII · PART IV)
LEAD ................... WREN (MAERIS'S BENCH · WITH KITT, LUZ, MAERIS, PYLARA, PYRLAR)
INHERITED RECORD ....... looking-glass-c01-ch23-pylara-honed-workshop-c11-v01 [PART III]
ARTIFACT UNDER TEST .... exp_ch23_workshop_blade.py  (byte-for-byte, executed unedited)
BENCH RESULT ........... 5 FINDINGS, 4 REPAIRS, 5 THINGS THAT STAND
  F1 BLADE-1 ............ RANK_SUPPORT(6) & OPERATOR_INVALID(6) => certified a coin, 6/6 seeds
  F2 BLADE-2 ............ 24 replays = 1 lens family; fresh coverage 13/24 (analytic 0.522)
  F3 BLADE-3 ............ bundle wins only at m >= 5; crossover 4.11; HT invalid under overlap
  F4 BLADE-4 ............ simultaneous residual detects 0/3; cross-pattern rank 3/3, 0 false
  F5 CONVENTION ......... w0/sigma swapped vs docstring; cost 2e-5 nats; unreachable, all worlds stationary
REPAIRS ................ 1 TRIPLE VERDICT  2 ENUMERATE-WHILE-CHEAP  3 ONE WITNESS ONE BUNDLE
                         4 MERGE ON RANK
EXACT COVER ............ H=8:4  H=12:15 (0.016s)  H=16:43 (0.328s)  complete, contains {2,3,15}
BENCH COST ............. 195.0937 CPU s = 0.05419269 core-h | peak 0.0053 GiB | 0 escalations
AMENDED COMM 11 CAP .... 0.615 CPU-h (from 0.550) | reserve 1.099197 h > 1.079353 h floor
FROZEN BASELINES ....... VESPER-LG-v1.0-frozen & a001..a047 UNTOUCHED | 17/17 re-verified
REGISTRATION ........... WORKBENCH R02 a048 VERIFIED
                         notebook: looking-glass-c01-ch23-wren-bench-v01
                           r-orraenix-9d33bf0b... | 5874 B | sha256 30bd28cb...
                         library : research:run:lg-c01:a048:c7b3a8cc5ea879bfc536
HANDOFF ................ AMENDMENT SHEET -> KITT FOR THE FINAL COMMISSION 11 GO
```

*Part IV closes. The cart is in the corridor. The square is on the bench.* 🔧
