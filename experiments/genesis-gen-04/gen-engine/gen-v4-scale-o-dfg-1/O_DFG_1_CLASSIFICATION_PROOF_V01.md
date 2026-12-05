# O-DFG-1 classification proof (V01)

**Code:** `dfg_gate::classify`, `dfg_prepare` (called in `search_into_impl` after the prepared group items are final and before the group loop), `dfg_b1`.

## 1. Definitions

For query `q` with active groups `g = 0..G-1`, let `E_g` be the expansion set `g_items[g].kinds[0..cnt]`. For each `e in E_g`, `pass(e)` is the historical predicate `winner_df(e) as f32 / n <= theta`.

- `NoneRare(g)`: `E_g` is empty, or no `e in E_g` passes.
- `AllRare(g)`: `E_g` is non-empty and every `e in E_g` passes.
- `Mixed(g)`: `E_g` is non-empty and some but not all `e` pass.

## 2. Claim W (applied): winners come from the group's own expansions

Given section 4 of the equivalence proof, any non-None `w[d,g]` belongs to `E_g`. Classes are a function of `E_g`, `n`, `theta` and the frequencies only. They are constant across the query and independent of per-document state.

## 3. Claim C: classification equivalence

For a document `d` and the retained winners `w[d,g]`:

- **NoneRare.** If `w[d,g]` is non-None, it is some `e in E_g`, and no such `e` passes, so `pass(w[d,g])` is false. A NoneRare group contributes no passing witness, so skipping its slot does not change `exists g: pass`.
- **AllRare.** If `w[d,g]` is non-None, it is some `e in E_g`, and every `e` passes, so `pass(w[d,g])` is true. Occupancy alone is therefore a witness; no frequency lookup is needed.
- **Mixed.** The retained winner's frequency is evaluated exactly.

Hence `exists g: w[d,g] != None and pass(w[d,g])` equals
`(exists AllRare g with w[d,g] != None) OR (exists Mixed g with w[d,g] != None and pass(w[d,g]))`.
Combined with Claim E, `dfg_b1` returns the historical decision. The order of group inspection is immaterial to the Boolean result; it affects only the work counted.

## 4. Degenerate classes

- Empty expansion set: `NoneRare` (Scientist 1 clarification 1).
- Single-expansion groups: always `AllRare` or `NoneRare`, never `Mixed`. The counters confirm this: no Mixed group appears in SCALE populations.
- All-Mixed queries: early acceptance on the first passing Mixed retained winner is a real early exit. Preparation cost is counted separately.

## 5. Claim L: lifecycle safety

- **Per-query preparation.** `dfg_prepare` runs at the start of each `search_into_impl` call that reaches the group loop, from that call's `g_items` and `n`, `theta`. `dfg_class[0..G]` is fully rewritten; indices `G..MAX_GROUPS` are set to `NoneRare`. `dfg_ok` is set on each call.
- **Use only after preparation.** `v3_build_pool`, and therefore `dfg_decision`, runs only after the group loop of the same call. A refused query returns before preparation and before eligibility, so no classification is read.
- **Workspace reuse and width change.** Because every read of `dfg_class` follows a rewrite in the same call, values from a previous width or query cannot be read. The classification holds no per-document state, so per-document reset is unaffected.
- **Query-generation rollover.** The epoch counter only gates per-document state (`doc_stamp`). Classification does not depend on it.
- **Empty query.** An empty query has `G = 0`; the classification loop does nothing and eligibility scans no touched documents.

## 6. What the classified gate does not change

Winner selection, accumulation, scores, tier assignment, the coverage and visibility tests, the eligibility order, and all delivery and certificate contracts are untouched. Only the min-df Boolean is computed differently, and the shadow gate verified it on every touched document.
