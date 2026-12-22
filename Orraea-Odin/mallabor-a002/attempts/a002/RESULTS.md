# `MALLABOR-a002` — Results Report (`The Piton Thief and the Boy Who Cried Open`)

- **Campaign / Run:** `ginger-kitsune-odin-lab-v01` / `mallabor-a002`
- **Charter Pin:** `owner-go-mallabor-a002-piton-thief-v01` (`r-orraenix-e2a8dd01a700b01720122deea3c0feb114f4895e91f3e20ec596d9413e2003c4`, SHA-256 `497943b606a806bee7d5d925fe90c5f0c096072ee6f820b7291ab066ba5d86bb`)
- **Package / Binary:** `Orraea-Odin/mallabor-a002/` · `G:/mallabor-a002-target/mallabor_a002_cli.exe` (`567,808` B, SHA-256 `608291076d7349023f9a6331d5cd2f0b7a80a9000437433b46af82b0856c8271`)
- **Authority / Qualification / Passing Gate / Review:** `proposed` / **`HOLD`** / **`NONE`** / `ai_only_self_audit`
- **Holdout Lock:** [ML2-HOLDOUT-LOCK.json](ML2-HOLDOUT-LOCK.json) (`252a4fbf51c572fd723754019622bc3b1d97980ab1507b74723b204495b3a035`) · **Source Attribution:** [SOURCE-ATTRIBUTION.md](SOURCE-ATTRIBUTION.md)

## 1. Hygiene, Footprint, Determinism & `Cold-H`

- **Tests & Purity:** `odin test` `3/3` in `14.6694ms` (`-o:speed -microarch:native -vet -vet-packages:mallabor_a002`, bounds checks ON), `warm_allocs_256 = 0`, `leaks = 0`, `bad_frees = 0`, `wall_invariance_ok = true`, `float_hits = 0`, `bright_eye_hits = 0` (`files=8`).
- **Mother Immutability:** `e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8` unchanged before/after every run.
- **Whole Live Footprint (`ML2-G7`):** `core_state = 1,280 B`, `capsule = 64 B`, `mother = 64 B`, `event_32 = 32 B`, `exosoma_store = 8 B`, `atlas_scratch = 296 B`, `world = 18,928 B`, **`total_live_7_pilgrims = 28,192 B`**.
- **Two-Pass Determinism (`RUN-01 == RUN-02`, all `7/7` outputs byte-identical):** `GATE-RECEIPT.json` (`8368859c…`), `ETHOGRAM.json` (`088051fe…`), `ETHOGRAM.md` (`e1e241f2…`), `EXPLORATION-LOG.json` (`f8fa8371…`), `LEDGER.json` (`7b8afa9e…`), `HILLCLIMB-LOG.json` (`16eb53e1…`), `HILLCLIMB-JOURNAL.jsonl` (`22c714c9…`).
- **Timing Sidecar (`MALLABOR-A002-TIMING-SIDECAR.json`):** `exo=39 µs`, `clk=19 µs`, `atl=35 µs`, `chd=568 µs`, `exp=597 µs`.
- **Child-Process `Cold-H` (`0x00020500`, [MALLABOR-A002-COLD-H.json](MALLABOR-A002-COLD-H.json)):** `records=2`, `inc 1->2`, `reopen_bytes=0`, `sha_checks=0`, `handles=0`, `mother_ok=true`, exact capsule `c09e55a550b36ca6a2792b0af1eda0909c23fed1f4ced63fa47dc3fd55be58a5`, exact **`CENSORED`** replay `88cd49eebbd445dc` (`ticks=220, cost=621, censored=true`), `corrupt_frame_rejected=true`, `leaks=0`, `bad_frees=0`.

## 2. Four Commissioned Investigations

- **`ML2-G2 · EXOSOMA`:** Solo `8t` (`2r/2w`); `off2_shared` **`[12, 4]`, `2` cross-reads** (mirror identical); `off4_shared` **`[8, 8]`, `1` cross-read**, `arb_cost=1`; `off4_tagged` **`[8, 8]`, `0` cross-reads**. Adversary (`t mod 4 == 2`, 1-based, `60t`): **`15` overwrites**. One-write break-even: external cheaper `d<=9` (`97<100`), internal `d>=10` (`107>100`). Causal fork at `t=4`: `erase`/`swap` first change at `t=4` (`8->12`), `preserve` sham `-1` (`8->8`). Natural Seeker: `[12, 4]` with marks vs `[16, 4]` withheld.
- **`ML2-G3 · Sleeping Clocks`:** `CW` at `t=3` bumps, `WC` crosses, `Dead == Delay_40` across `0..12`, interrupted passive streak stays closed vs 3 consecutive `W` opens. **`Wolf` gate (`20t`):** `Permanent_Distrust` = `1` bump, `cost=22`, no cross; `Exp_Backoff_2k` = `2` bumps, crossed **`t=11`, `cost=16`**. Natural Seeker (no `WPW` spoiler) crossed `Sleeping (5t)`, `Breathing (5t)`, `Shy (4t)`, `Listening (6t)`, and censored on `Dead (30, 0 bumps)` and `Lying (38, 4 bumps)`.
- **`ML2-G4 · Living Atlas`:** Exact 8-state refinement → **`6` world classes** (`{0,6},{1},{2},{3,7},{4},{5}`). Quarantined `init:s_start` red diagnostic: `1/40` err (`PRIVILEGED_DIAGNOSTIC_ONLY`). Blind fair independent entries (`64` pairs = `128` choices): **`74/128` errors (`0` abstentions, leakage audit clean)**. Solvable cue twin (`48` eps): `obs_only=22`, `eager_merge=30 (1 false merge, 29 reversals)`, `bounded_suffix=2` (`d=2: 20`, `d=4: 21`, `d=8: 27`), `guarded_split_merge=4 (0 false merges, 1 split, 1 verified {0,6} merge)`, `cue_removed=22`, `cue_corrupt=32`.
- **`ML2-G5 · Educated Childhood`:** Exact `a001` Garden `208008` replay reproduced verbatim (`D_KnowledgeOnly 45t`, 5 `CENSORED`). Exact integer rank-sum crossover: Greedy `c=12` ties **`K=8`**, first loses **`K=9`**; cheap quarantine `c=4` ties **`K=22`**, first loses **`K=23`** (`K/2` heuristic `7/8` and `21/22` preserved separately). Fresh Garden replication (`4` untouched seeds `705501..705504`): **`D_KnowledgeOnly = 4/4` exits** vs `ESH=0/4`, `HSE=0/4`, `Virgin=0/4`.

## 3. Open Crossovers & Explorations (`ML2-G6`)

- `X1` Piton Thief at Sleeping Gate: `6t` without thief vs `30t` (`3` steals) with thief.
- `X2` Deceptive Silence & Persistent Lie: `deceptive_sil_crossed=false (opp_loss=14)`, `persistent_lie_bumps=3`.
- **`X3` `P6` Path-History vs Pure Alias (`L=8, 16` seeds):** Alias **`0/16` exits (`120.0t`)** vs local action-step history (zero global coords) **`12/16` exits (`84.4t`)**.
- `X4` `P2b` Persistent Hub Cut + Sham: honest null (`diverged=false`, both exited `7t`).
- `X5` Seven Pilgrims Untagged vs Tagged+Thief: `4/7` exits (`48` silk) vs `4/7` exits (`39` silk, `31` stolen pitons).
- `X6` Recency Control (`ESH+Disk` vs `HSE+Disk`): converged onto identical trajectory (`200t, cost=536, etho=c423142ce8dd826c`; Delayed Cave `20t/cost 27` vs `Virgin 14t/cost 16`).
- `X7` Tag-Spoofing Thief: `naive_tag_fooled=true`, `witness_nonce_caught=true`.
