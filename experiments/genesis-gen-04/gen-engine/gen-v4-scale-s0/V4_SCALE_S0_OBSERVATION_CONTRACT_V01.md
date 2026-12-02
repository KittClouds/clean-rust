# GEN-V4-SCALE-S0: observation contract (proposed, unresolved in part)

**Status:** proposed. Parts of it are unresolved (see §4). No implementation is authorized.

## 1. Normal retrieval

Required, unchanged from the historical behaviour:

- the admitted inventory, its ordering and the structural decisions (bit-exact score and candidate identity),
- menu and delivery membership and order,
- public interface semantics, including the historical refusal of `QueryTooLarge` for Q43 on R23.

Winner state consumed here: `winners_score` (packing and menu evidence), `winners_qual` and `winners_kind` (V3 delivery, entropy, structural eligibility). Under O1, kind and qual are decoded through the query group table for non-additive groups, and any query containing an additive expansion uses the full representation (fail-closed).

## 2. Certified scalar search (V4-01B)

Required:

- exact ranking within the declared scope (the frozen post-acquisition inventory, `K_A = 150`, not the corpus),
- the bound and tie semantics: score descending by `total_cmp`, then document index ascending; the k-th exact score is the boundary.

Winner state consumed: `winners_score` only, through structural scoring. A bounded selector changes which ranks exist beyond `K_A`, so it must declare that its output is the top-K prefix only.

## 3. Comprehensive observation (diagnostics)

Required when requested:

- full touched and eligible inventory,
- requested winner rows (kind, qual, score per group),
- complete stage attribution.

Decisions (S0):

| Item | Decision in S0 |
|---|---|
| Requested winner rows | Reconstructable under O1 for non-additive groups; retained in the current layout. |
| Winner score for diagnostic rows | Retained under O1 (5 B slot); reconstructable under O2 by lookup. |
| Touched inventory | Retained in the current layout; a reverse map is needed under W2. |
| `v3_inventory` and `pre_cap_candidates` | Retained. A bounded selector does not reproduce ranks beyond `K_A`. A separate execution contract is needed. |
| Stage attribution | Diagnostic runs only. Not part of the clean timing path. |

## 4. Unresolved

1. Observation capacity exhaustion: the requirement that observation failure cannot alter retrieval is stated but not tested. Test in S1.
2. Additive and mixed groups under O1 reconstruction: not exercised by any regime in S0 (additive count 0).
3. Exceptional values (NaN, infinite, subnormal) in `impact` and `q`: not proved.
4. Whether requested winner rows must be served by reconstruction or by retained storage when the group table is not available (for example, after the query is released): not decided.
5. The ranks beyond `K_A` required by `v3_inventory` consumers: the consumer list is not exhaustive in S0.
