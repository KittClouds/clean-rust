# PANTHEON · `GLOSSOGENESIS-a001`

**Recursive Language Expansion in Organogenesis ($\mathcal{L}_0 \to \mathcal{L}_1 \to \mathcal{L}_2$)**

- **Campaign:** `pantheon-glossogenesis-a001` · **Attempt:** `a001`
- **Authority / Qualification / Review:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Binary:** `C:\orraea-odin-target\pantheon\runs\glossogenesis-a001\glossogenesis_a001.exe` (`599,552` B, SHA-256 `640c2c754b994fae1454cfa4fa2262eb6da6df34b75c09a718d640ac7fdf28ea`)
- **Final Chain Root:** `fe4d8d28642a3599` (`run1 == run2` across all non-timing fields; `glossogenesis_fixtures.json` byte-exact)
- **Custody:** `94 / 94` frozen `.odin` files across 15 roots (`0` modified, `0` missing, `0` added)
- **Hygiene:** `float_hits = 0`, `do_hits = 0`, `2/2` Odin unit tests PASS (`371.8 ms`, `0` leaks), Python AST-unroll oracle PASS (`5/5` bit-exact)

## Research Question

Can NEMESIS recursively expand the *computational language itself* across generations—promoting winning acquired faculties from $\mathcal{L}_0$ (Alchemist raw arithmetic) to $\mathcal{L}_1$ (Chemist) to $\mathcal{L}_2$ (Biochemist)—and produce **genuine compositional horizon expansion** rather than macro-hiding (aliasing $\mathcal{L}_0$ depth-3 laws behind new names)?

## Headline Answer (Short & Honest)

**YES on language expansion & compositional bias; NO on beating exhaustive $\mathcal{L}_0$ depth 3 on blind transfer.**

1. **Horizon expansion verified:** Exact $\mathcal{L}_0$ depth-3 census contains `238,627` unique semantics. $\mathcal{L}_1$ (`2` faculties, `32,242` compositional cands) reaches `6,471` unique semantics strictly `OUTSIDE_L0_DEPTH3` (`80.9%`). $\mathcal{L}_2$ (`3` faculties incl. Gen-2 `F2 = F0(s,a,b)+2`, `32,569` cands) reaches `7,824` unique semantics strictly `OUTSIDE_L0_DEPTH3` (`83.8%`).
2. **Compositional slice (`L2_Comp`) beat controls:** Beat `L0_Deep_Flat` (`48k` 4–8-step raw ops) on **3/4** blind transfer arenas (`T1`, `T3`, `T4`, >3 SE) and beat `L_Rand_Macro` on **2/4** (`T1`, `T3`, >3 SE). All 3 acquired faculties were causally load-bearing under Leave-One-Faculty-Out lesions across `T1..T4` (`F0: +31,143`, `F1: +32,061`, `F2: +17,155`).
3. **True monotonic superset (`L2_Full = L_0 ∪ L2_Comp`) did NOT beat $\mathcal{L}_0$:** Exhaustive $\mathcal{L}_0$ depth 3 won `5/5` (`0/4` `COMP_ONLY` promotions on `T1..T4`) via compact `i8` bitwise phase-encoding shortcuts (`(b^2)^(b-(b^2))`, `16+(s-(b^64))`, `max(a,32^(b-2))`).
4. **Anti-macro-hiding oracle worked:** Automatically caught `(F1(s,a)^32)` on `T2` canceling `32^` back to `2+min(s,a)` (`IN_L0_DEPTH3`).

## Layout

- `src/` — `gg_types.odin`, `gg_language.odin`, `gg_arenas.odin`, `main.odin`
- `tests/gg_test.odin` — codec, recursive unroll, duplicate refusal, live `cbwa-v2` seal, 14-donor arena tests
- `oracles/verify_glossogenesis.py` — static hygiene, 94-file custody, 5/5 raw AST replay, 3-SE verdict, noise safety, determinism
- `RESULTS.md` — full tables, lineage, lesions, donor call ledger
- `NEGATIVE-RESULTS.md` — honest boundaries, `L2_Full` vs `L0`, algebraic cancellations, CSE/DAG bloat
- `INSPECTION-AND-CLEANUP.md` — mandatory preflight/post-implementation/adversarial review receipt
- `CUSTODY-BASELINE.json`, `CUSTODY-RECEIPT.json`, `SOURCE-MANIFEST.json`, `ARTIFACT-MANIFEST.json`, `ORACLE-VERIFY.json`
