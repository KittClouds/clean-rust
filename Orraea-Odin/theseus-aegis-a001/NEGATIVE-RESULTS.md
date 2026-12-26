# THESEUS-AEGIS-A001 — Negative Results, Failed Iterations & Honest Limits

Preserving all failed iterations, rejected mechanisms, and remaining ceiling boundaries honestly.

---

## 1. Failed / Superseded Iterations (`V1 → V3`)

### 1.1 `AEGIS-V1` (94 instructions) — `0/6` on 1H Cancer @ 3%, `0/4` on Traitor @ 4–5%
- **What worked:** First demonstration of Immutable-by-Vote DNA + Multi-hand immune patrol: beat `HEALER` (`0/6`) on `2H Greedy @ 2%` (`6/6`), `2H Greedy @ 3%` (`3/6`), `3H Greedy @ 1–2%` (`6/6`), and `3H Greedy @ 3%` (`2/6`).
- **Why it failed on 1H Cancer & Traitor:**
  1. `wchk` sampled uniformly over `0..35`, landing in `24..35` (`ASKS`/`TABLE`, which are identical in `cancer.rule`) on `33–37.5%` of wakes, blinding `AEGIS-V1` to cancer on a third of all wakes.
  2. Lacked **Lying-Wire Canary Abort**, so healthy cells converted healthy neighbors into working cancer over lying wires.
  3. Checked DNA only (`0..35`), leaving `Traitor` (intact DNA, lying values) completely unchecked (`0/4` @ 4–5%).

### 1.2 `AEGIS-V2` (96 instructions) — Failed 1H Cancer @ 5%, `14×14` Cancer Meteor, `1..35` Slips, and `swap`
- **What worked:** Added Lying-Wire Canary Abort + word-36 Traitor check. Beat `HEALER` on `1H Cancer @ 4%` (`6/6` vs `0/6`), `2H–4H Greedy @ 6%`, `Liar +Meteors` (`9.0%` vs `6.5%`), and `Traitor +Meteors` (`6.5%` vs `5.5%`).
- **Where it failed:**
  1. Died at `1H Cancer @ 5%` (`0/6`) and `14×14` Cancer meteor (`0/4`, `turned = 3,617/10,368`), because `hunt:` stayed confined to `ASKS` (`[-4..+4]`) and `word:` lacked `DNA-AQ`.
  2. Checked only `word 0` and `word 36` — blind to 1-bit `Slip`s in words `1..35` and blind to `other_words` register swaps in `swap` (`45/50/55%` remained frozen at initial proportions `1844/2054/2224`).

### 1.3 `AEGIS-V3` (96 instructions) — `big Noise` Stall & `390 / 2,304` Failed Slips
- **What worked:** Added single-pass `DNA-AQ` + Long-Range `[-8..+7]×[-8..+7]` patrol + `((dice>>8)&63)-28` uniform `0..35` sampling. Passed `40/40` fresh Cancer seeds through `5%`, `14×14` Cancer meteor, `16×16` Traitor meteor, and `20×20` Dark/Liar/Hasty/Late meteors.
- **Why it failed on `big Noise` and `390` Slips:**
  - `AEGIS-V3` checked any specific DNA word `w ∈ 1..35` on only `1/64` (`1.56%`) of wakes.
  - A 1-bit `Slip` in `word 1..23` or `word 29` (e.g., `word 5`: `49/64` failed, `word 4`: `42/64` failed, `word 20`: `40/64` failed) left `cell[0] == dna0` intact! That corrupted the cell's own `word 36` while leaving its `hunt:` loop functional, turning it into a **stealth `word-0`-intact self-made cancer** that attacked healthy neighbors on `100%` of wakes while healthy cells only checked that word on `1.56%` of wakes.
  - Under `Noise`, random junk instructions similarly created stealth `word-0`-intact partially corrupted cells (`broken = 6,623` vs `Dark`'s `3,917`), stalling one sheet on `big Noise` (`fin = 0`, despite computing all 46 exact digits of `2^150`) and dropping `Noise +Cells` from `25.0%` to `15.0%`.
  - **Resolution in `AEGIS-V4`:** Replacing `1/64` random sampling with the 7-instruction **full-36-word DNA verifier (`35..0` on every wake)** + **Exact-Witness Canary Abort** fixed **both** completely (`big Noise`: `fin = 650, right = true, reads = [0, 1000, 1000]`; `Noise +Cells`: `15.0% → 25.0%`, `Noise +Meteors`: `8.0% → 11.0%`; `slips`: `1,914/2,304 → 2,304/2,304`).

---

## 2. Rejected Mechanisms from Ablation Sweeps

1. **`Live-Cell Triage` (`M3_AQ_LR_TRIAGE`):** Demoting non-same-clock sick neighbors (`(who[36]>>6) != (self[36]>>6)`) to Priority 2 to avoid wasting hands on dead cells actually **hurt** `1H Cancer @ 5%` (`4/4 → 0/4`) and `3H Greedy @ 8%` (`4/4 → 1/4`), because live cancer cells do not advance their clock after infection and quickly lag behind healthy cells by 4 ticks, getting demoted alongside dead cells. Rejected.
2. **`slot:` Before `hunt:` (`M3_AQ_SLOT`):** Advancing `self[36..39]` before `hunt:` caused `1H Traitor @ 7%` to collapse from `4/4 → 0/4`, because freshly stepped `self[36]` no longer matched the clock of same-round Traitors. Rejected.
3. **Canary on `wchk` instead of Exact Mismatched Witness (`M4_AQ_LR_ALL36`):** When `wchk` landed in `24..35` (`ASKS`/`TABLE`, identical in `cancer.rule`) and `Traitor` check fired on a Cancer lying wire, echoing `wchk` returned `enemy_dna[wchk] == best`, defeating the Canary and letting healthy cells convert neighbors into working cancer (`1H Cancer @ 5%`: `4/4 → 0/4`). Fixed by always using the exact mismatched witness word (`0..35` or `36`).

---

## 3. Honest Remaining Limits of `AEGIS-V4`

1. **`Traitor +Cells` only (`24.0%` vs `HEALER 29.5%`):** When wires are 100% honest and there are no dead cells or meteors, `AEGIS-V4` checks only slot `36` (`1/4` own value slots) for Traitors while `healer.rule` checked all 4 slots `36..39` inside `again:`. As soon as wires lie (`+Wires`), `AEGIS-V4` beats `HEALER` by `+5.0 pp` (`12.5%` vs `7.5%`) and holds `+4.5 pp` (`10.0%` vs `5.5%`) under full `+Meteors`.
2. **Giant Meteors beyond `14×14` Cancer and `16×16` Traitor:**
   - `16×16` (`44%`) Cancer meteor: `AEGIS-V4` failed overall (`right = false, fw = 90`), though it held `12/18` sheets alive (`turned = 3,626 / 10,368` vs `HEALER 10,368 / 10,368`).
   - `18×18` (`56%`) Traitor meteor: failed (`wrong = 10,368 / 10,368`).
3. **Live Law Swap (`45% / 55%`) Stochastic Fixation Trade-off:**
   - Because `AEGIS-V4` intentionally drops DNA majority voting (`Immutable-by-Vote DNA`) to stop cancer self-conversion, two equally valid wordings (`aegis` vs `other_words`, `0%` damage) undergo **per-sheet symmetric voter fixation** rather than a sharp `50%` step:
     - `10%, 30%, 40%`: `0/7` sheets new (`0/4,032`)
     - `45%`: `1/7` sheets new (`576/4,032`)
     - `50%`: `6/7` sheets new (`3,456/4,032`)
     - `55%`: `6/7` sheets new (`3,456/4,032`)
     - `60%, 70%, 90%`: `7/7` sheets new (`4,032/4,032`)
   - Every single sheet still fixes cleanly to `100%` one wording (zero mixed sheets) and computes the exact answer `"08"` (`1000/1000` reads) across all 9 swap fractions.
4. **Adaptive / Custom Enemy Scope:** Like `theseus-a003`, all cancer tests used `theseus-a003`'s exact unmodified `cancer.rule` and `greedy.rule` (which hunt inside `ASKS`, `[-4..+4]`). A hypothetical custom enemy that also uses long-range `[-8..+7]×[-8..+7]` patrol was not tested here and would remove the geometric reach asymmetry.
