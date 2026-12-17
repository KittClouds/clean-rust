# 15B-rs Negative Results, Limits & Preserved Failures (`15B-rs-a001`)

- **Campaign:** `LG-C01 / Commission 15 Amendment 02`
- **Qualification:** **`HOLD`** (`proposed` research evidence only; zero production or `15B-omega` authorization)

Every failure, negative result, scope limitation, and unverified gap observed in Track B (`15B-rs`) is preserved below without omission:

1. **Preserved Collision-Prone Rust Draft (`lib.v01-collision-prone.rs.txt` / `15B-RS-PARITY-A001-COLLISION-PRONE-DRAFT-FAILED.json`):**
   - The first `arc_hybrid_rs` draft (`175` LOC) used direct power-of-two slot indexing without fingerprint tags (`i32` weights + `4096.0` scale).
   - It failed parity (`PASS_exact = false` on both `P50` and `P300`): on `P50`, `training_log_identical = true` (`3,546` steps), yet `same_arcs_and_labels = 49/50` (`max_abs_score_diff = 7.6327`); on `P300`, training diverged at step `5,208/21,579` (`same_arcs_and_labels = 11/50`, `max_abs_score_diff = 166.9585`).
   - Replaced with 64-bit fingerprint-tagged open-addressed tables (`u64` tag + `f64` averaged weights + `i32` `2^16` quantized mode, `190` non-blank LOC), which achieved `PASS_exact = true` on both `P50` (`3,546/3,546` steps, `50/50` arcs/robust sets) and `P300` (`21,579/21,579` steps, `50/50` arcs/robust sets, `max_abs_margin_diff = 1.82e-12`).

2. **Multi-Epoch Training vs. 1-Epoch Baseline & Robust-Arc False Certifications:**
   - Despite `10` epochs over `23,230` projective EWT+GUM training sentences (transition mistakes dropping `85,491 -> 23,887`), gold-tree `UAS/LAS` (`0.6649/0.6382` EWT dev, `0.6400/0.6112` GUM dev, `0.6573/0.6296` EWT test, `0.6373/0.6117` GUM test) was lower than the 1-epoch `15B-ext-eval-a001` baseline (`0.6944/0.6664` EWT dev, `0.6682/0.6395` GUM dev), indicating overfitting of the unregularized static-oracle averaged perceptron on `22`-bit tables (`1,070,966` transition + `758,153` relation nonzero averaged weights).
   - **Robust-arc set (`A_robust(u)`) is NOT error-free:** on gold trees, `robust_arc_precision_LAS` was `0.715` (`4,609` false-certified arcs) on EWT dev, `0.673` (`6,616` false) on GUM dev, `0.702` (`4,780` false) on EWT test, and `0.672` (`6,894` false) on GUM test.

3. **Raw-Text End-to-End Bottlenecks & Lexical-Majority UPOS:**
   - Budget constraints omitted a trained perceptron UPOS tagger; `run_b_main.py` used a deterministic lexical-majority + suffix fallback tagger (`0.8925` EWT dev / `0.9045` GUM dev aligned UPOS).
   - Deterministic regex tokenization matched gold UD tokenization on only `1,523/2,001` (`0.7611`, CP 95% `[0.7418, 0.7797]`) EWT dev and `1,359/1,575` (`0.8629`, CP 95% `[0.8449, 0.8795]`) GUM dev sentences.
   - Conservative whole-dev raw-text lower bounds dropped to `UAS = 0.4518 / LAS = 0.4077` (EWT dev) and `UAS = 0.4867 / LAS = 0.4401` (GUM dev).

4. **`SuffixFST` Over-Firing Negative Result (`15B-RS-MORPHOLOGY-A001.json`):**
   - `SuffixFST` (learned from `form != lemma` pairs only) achieved only `10,640/25,079` (`0.4243`, CP 95% `[0.4181, 0.4304]`) exact lemma on EWT test and `11,792/28,396` (`0.4153`, CP 95% `[0.4095, 0.4210]`) on GUM test, because rules fired on `17,684` EWT / `21,057` GUM tokens with only `0.1898` / `0.2168` rule precision, corrupting unchanged base forms.

5. **Natural Logic Coverage Collapse on FraCaS & Downward-Monotone MED:**
   - **FraCaS (`184` single-premise `{yes, unknown, no}` items; `162` multi-premise/undef excluded):** `14/184` coverage (`0.0761`, CP 95% `[0.0422, 0.1244]`), `9/14` accuracy given decision (`0.6429`), `5/9` entailment precision (`4` wrong entailment calls); lower overall accuracy on decided items than the bag-of-words subset control (`97/184 = 0.5272` all-items).
   - **MED (`1,200/5,382` seeded sample, seed `1511`):** `79/1,200` coverage (`0.0658`, CP 95% `[0.0525, 0.0814]`), `76/79` accuracy given decision (`0.9620`), `39/40` entailment precision (`0.9750`). However, **`742` downward-monotone items yielded only `2` decisions and `0/2` correct** (versus `72/72` on `396` upward-monotone items).

6. **WSC273 Set-Valued Sieve & Unclaimed / Unavailable Benchmarks:**
   - **WSC273:** number + tiny gender lexicon was decisive on only `10/273` (`0.0366`) items (`263/273` abstained to `{0, 1}`) and scored **`5/10` (`0.5000`)** on the decisive subset.
   - **SyntaxGym (`3,304` sentences) & Marvin–Linzen (`3,000/324,778` seeded sample):** `100%` complete beam parse (`3/n` upper failure bound `0.00091` and `0.00100`); these are structural parse-coverage/margin checks only, **not** official LM-surprisal accuracy.
   - **Luz's 10-seam gauntlet:** `UNAVAILABLE_LOCALLY_NOT_TRANSFERRED` (not simulated or substituted).
   - **Clone Scope:** `orraenix-agent-frozen-clone-v02` was treated strictly as a read-only reference archive; no Seam 3 parity with the clone's Rust crates is claimed.
