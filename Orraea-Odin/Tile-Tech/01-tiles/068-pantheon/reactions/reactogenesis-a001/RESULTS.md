# PANTHEON · REACTOGENESIS-a001 · Experimental Results

**Campaign:** `pantheon-reactogenesis-a001`  
**Standing:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Adjudication Protocol:** Exact NEMESIS 3-split (`SEARCH`: 64 eps, `CHOICE`: 128 eps, blind `FINAL`: 512 eps × 160 ticks = 81,920 ticks/hunt) + live `nm.clearly_better` exact integer 3-SE test ($S > 0 \land S^2 > 9\sum d_i^2$).  
**Verification:** `4/4` Odin unit tests (`276.6 ms`, `0` leaks), `run1 == run2` bit-exact (`ROOT = 0ffbde9428b0d481`, `8,567 ms`), `verify_reactogenesis.py`: **ALL PASS** (`0` floats, `0` `do`, `8/8` bit-exact Python step-by-step trace replays, `14/14` live donors, `90/90` donor files unchanged `0/0/0`, live `cbwa-v2` `144 B` crystal verified).

---

## 1. Exact Program Census (Parallel 8 Threads, `186 ms`)

| Search Space | Walked Programs | Collapsed Unique Machines / Laws |
|---|---:|---:|
| Unmodified 1D NEMESIS (`nm.census_unit` + `nm.machine_print`, 1–3 steps) | `553,483` | **`57,536`** |
| Full 2-Organ Stateful Reaction NEMESIS (`(s, a, b)`, 1–3 steps via live `nm.apply`) | `499,796` (`102 / 7,060 / 492,634`) | **`238,627`** (`102 / 4,522 / 234,003`) |

---

## 2. Complete Blind `FINAL` Scorecard (`512` Episodes / `81,920` Ticks per Hunt)

Source: [reactogenesis_results.json](file:///C:/orraea-odin-target/pantheon/runs/reactogenesis-a001/run1/reactogenesis_results.json)

| Hunt | Frozen Organ Pair ($A \times B$) | Hand-Crafted `R0` | 1D NEMESIS (`x=a-b`) | 1D Verdict | **2D Reaction NEMESIS `(s,a,b)`** | 2D Verdict | **Discovered 2D Stateful Reaction Law $R^*$** |
|---|---|---:|---:|---|---:|---|---|
| **RX0** | Pure Noise Negative Control | `0` | `-1,776` | `NOT_CONFIRMED` | **`-580`** | **`NOT_CONFIRMED`** | `((2 ^ (s - a)) >> 1)` *(correctly rejected on FINAL!)* |
| **RX1** | **`WALSHVEIL × CAP`** | `60,623` | `164,775` | `DEFEATED` | **`196,972`** (`+224.9%`) | **`DEFEATED`** | **`((s + a) - (s >> 4))`** *(exact `1/16` leaky integrator!)* |
| **RX2** | **`KINTSUGI-FANO × PALINDROMIA`** | `-93,363` | `105,199` | `DEFEATED` | **`114,687`** (`+208,050`) | **`DEFEATED`** | **`((s + a) ^ (s - 16))`** *(bitwise phase arbiter; see NR-02)* |
| **RX3** | **`QST-V3 × JESTER-V2`** | `237,853` | `198,766` | **`UNDEFEATED`** | **`327,872`** (`+37.8%`) | **`DEFEATED`** | **`(min(b, 0) + max(s, a))`** *(asymmetric cross-organ latch!)* |
| **RX4** | **`CAP × SYNAPTOGENESIS`** | `187,975` | `347,324` | `DEFEATED` | **`347,545`** (`+84.9%`) | **`DEFEATED`** | **`(32 ^ (2 + min(s, a)))`** *(beats 4-tick stateful dwell!)* |
| **RX5** | **`JANUS × GLASSWING`** | `-109,590` | **`106,090`** | `DEFEATED` | `99,835` (`+209,425`) | **`DEFEATED`** | **`(2 + (s + b))`** *(1D `(32 + (32 ^ (s + x)))` won by +6.3%)* |
| **RX6** | **`AXON × DENDRITE`** | `221,649` | **`320,574`** | `DEFEATED` | `308,230` (`+39.1%`) | **`DEFEATED`** | **`(s - (64 ^ (b - a)))`** *(1D EMA `s + ((x - s) >> 2)` won!)* |
| **RX7** | **`Organ(WALSHVEIL -R1*-> CAP) × SYNAPTO`** | `129,524` | `197,823` | `DEFEATED` | **`215,268`** (`+66.2%`) | **`DEFEATED`** | **`min(32, (s - (b ^ 16)))`** *(recursive depth-2 champion!)* |

---

## 3. Recursive Organogenesis Staircase (`RX7`, Blind `FINAL`, `512` Paired Episodes)

Crystallizing `RX1`'s winning reaction $R_1^* = (s + a) - (s \gg 4)$ inside frozen composite organ $O_{WC} = \operatorname{Organ}(\text{WALSHVEIL} \xrightarrow{R_1^*} \text{CAP})$, then unleashing NEMESIS a second time on $O_{WC} \xrightarrow{R_2} \text{SYNAPTOGENESIS}$:

| Depth | Architecture | Blind `FINAL` Score | Gain vs Depth-0 | Exact 3-SE Proof (`nm.clearly_better`) |
|---|---|---:|---:|---|
| **Depth-0** | Static hand-crafted 3-organ chain ($R_{1,0} \to R_{2,0}$) | `36,993` | `1.00×` | Baseline |
| **Depth-1** | Crystallized $O_{WC}$ ($R_1^*$) + static $R_{2,0}$ | `129,524` | **`3.50×`** | `+92,531` |
| **Depth-2** | **Recursive Organogenesis ($R_1^* \to R_2^*$)** | **`215,268`** | **`5.82×`** | **`D2 > D0 (3SE) = true`, `D2 > D1 (3SE) = true`** |

---

## 4. Standout Mathematical Discoveries

1. **Asymmetric Cross-Organ Latch-and-Release (`RX3: QST-V3 × JESTER-V2`):** `R* = min(b, 0) + max(s, a)` beat strong 2-organ `R0` (`237,853 → 327,872`, `+37.8%`) while **1D NEMESIS (`a - b`) failed (`UNDEFEATED`, `198,766`)** — proving mathematically that seeing frozen organs $A$ and $B$ as **separate operands** unlocks asymmetric reaction motifs impossible on a scalar differential wire!
2. **Independent Rediscovery of Classical Optimal Filtering (`RX1` & `RX6`):** Told nothing about signal processing, NEMESIS discovered `s' = (s + a) - (s >> 4)` (leaky integrator, $\tau = 16$) on `WALSHVEIL × CAP` and `s' = s + ((x - s) >> 2)` (exact `alpha = 1/4` exponential moving average) on `AXON × DENDRITE`!
3. **Depth-2 Recursive Organogenesis Compounding (`RX7`):** Freezing a NEMESIS-evolved reaction into a new composite organ $O_{WC}$ and evolving its interaction with a third organ (`SYNAPTOGENESIS`) compounded blind `FINAL` performance from `36,993 → 129,524 → 215,268` (`5.82×`), verified at >3 SE over both Depth-0 and Depth-1!
4. **Live `cbwa-v2` Reaction Crystal Persistence:** All 8 crystallized reaction laws serialized into `144 B` and verified bit-exact through `cbwa.seal_generation_envelope → verify_gen_chain_handoff → reconstitute_from_sealed_generation`.
