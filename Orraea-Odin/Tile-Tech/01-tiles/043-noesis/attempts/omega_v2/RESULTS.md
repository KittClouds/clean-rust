# NOESIS-Ω-v2 · Developmental Computation Frontier (Ω01–Ω08) — Results

- **Gates:** `27/27 PASS` (`authority=proposed`, `qualification=HOLD`, `ai_only_self_audit`)
- **N01/N02:** `2,016` Kerdock pairs (`intra=0`, `cross<=32`, `viol=0`); `12,800` intervals (`0` viols); `ce` Repair=`2` (`OPT=2`, `323>318`, `85>84`); fresh `rand500` Repair **`0/500`** subopt (`1.22 ms` vs `27.67 ms` exact oracle — **`22.8x`** faster!).
- **N03:** All 7 CED impls **`0/2,800`** violations; `Diamond16=65,536`; `cyclic=0`; `sat_boundary=0`; `neg_edge_minplus=0`; GF(2) affine cancel resolves `15/15` correlated pairs.
- **N04/N05/N06:** Linear `12->5` (`0/12,288` exhaustive, `0/2,000` 8-step); Nonlinear `12->4` (`Moore==Worklist`, `0/1,000` 6-step); `NOESIS-D` `dim 1->5` in `4` splits (`200/200` vs Fixed `100/200` & Sham `100/200`).
- **N07/N08:** ProsQA `128` DAGs: Greedy `42/128`, Beam-2 `71/128`, BFS/Bitset/NOESIS-E all `128/128` (`571` ticks, `28` forks, `0` err); Diagnostics `60/60` dispatch + evidence-producing `info`/`rep(v=2)`/`comp`/`multi`/`commit`.
- **Ω01–Ω08:** `om01` dims `[1,2,3,4]` vs univ `5`; `om02` recov=`true`, erased=`UNRESOLVED`, post-obs collapse=`true`; `om04` bwd-sens `800` vs full `1,600` (`-50%`, `0` viols); `om07` `6/6`; `om08` 12-phase totals: **`local_dev=8,127`** vs `repeat_q=8,540`, `offline_q=13,180`, `cached_q=13,207`, `full=31,200`, `monolithic=31,227`.
