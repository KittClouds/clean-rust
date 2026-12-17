# THIST-QUERY-PARTICIPATION-ATLAS-V01 (T01-B: query anatomy)

Campaign `thist-living-atlas-gf-01-v01` · Authority: proposed · Qualification: HOLD · Review: single AI engineer, exploratory.

Source: `results/T01-ANATOMY-V01.json` (`query` block). This is descriptive and uses all admitted queries of each family.

Query families (from the evaluation lock):

- **TQ**: record titles embedded with the `EmbedQuery` role (the production query path).
- **TD**: the same titles embedded with the Document role.
- **DQ**: stored rows used as queries (self included).

Titles are a weak, AI-free proxy for user queries. They are not human queries, and no human relevance judgement exists.

## 1. How much of a query lives in the document principal subspace?

Mean fraction of ‖q‖² inside the top-r document PCA directions. The isotropic reference is r/768.

| Family | Pop. | r=32 | r=96 | r=192 | r=384 |
|---|---|---:|---:|---:|---:|
| isotropic | — | 0.042 | 0.125 | 0.250 | 0.500 |
| TQ | FOX | 0.156 | 0.352 | 0.556 | 0.794 |
| TD | FOX | 0.169 | 0.384 | 0.581 | 0.814 |
| DQ | FOX | 0.438 | 0.686 | 0.837 | 0.938 |
| TQ | LIB | 0.224 | 0.473 | 0.648 | 0.817 |
| TQ | NB | 0.303 | 0.545 | 0.710 | 0.862 |

**Real queries are far less aligned with the document subspace than documents are.** At r=96 a production-role FOX query keeps only 35% of its energy inside document PCA, against 69% for a document used as a query. DQ ("query = stored row"), the usual synthetic benchmark, overstates projection quality by roughly 2× here.

## 2. Query second-moment structure

| | FOX TQ | FOX TD | FOX DQ | LIB TQ | NB TQ |
|---|---:|---:|---:|---:|---:|
| ‖mean query‖ | 0.379 | 0.675 | 0.631 | 0.448 | 0.470 |
| Participation ratio of E[qqᵀ] | 37.2 | 4.5 | 6.0 | 19.1 | 17.7 |

The query role (`task: search result | query:` prefix) spreads queries much more than the document role. TQ has a smaller common component (0.38 vs 0.68) and a participation ratio about 8× higher. The two roles share one numerical space id, but they are **different distributions inside that space**.

## 3. Query-aware rank (joint spectrum)

For a linear score approximation of rank k, the smallest mean squared centered-score error over (query, row) pairs is the tail Σᵢ>ₖ σᵢ² of A^½C^½. Here A is the TQ query second moment and C the document covariance, both measured on the full population.

| | FOX | LIB | NB |
|---|---:|---:|---:|
| Total centered-score variance | 0.00230 | 0.00350 | 0.00430 |
| Rank for 99% of joint energy | 210 | 83 | 134 |
| Rank for 99% of document energy | 618 | 336 | 365 |
| Optimal RMS score error at k=96 | 0.0114 | 0.0032 | 0.0100 |
| Optimal RMS score error at k=192 | 0.0055 | ≈0 | 0.0032 |

Query awareness lowers the rank needed for a given *average* score fidelity by a factor of 2.7–4. That is the real geometric opportunity behind B6. But average fidelity is the wrong target for top-10 retrieval (see the decision-margin atlas): even the optimal rank-96 map has an RMS score error about 6× the median rank-10 margin on FOX.

Measured held-out RMS score errors at r=96 (`results/T01-RESIDUAL-ERROR-HELDOUT-V01.json`): FOX PCA 0.0173, B6 0.0175, B4 m08 0.0161, B8 m08 0.0167. **B6's in-sample dev-loss reduction (−45% at r=96, FOX) did not carry to held-out queries in RMS terms.** It did help held-out ranking somewhat (Recall@10 0.468 vs 0.416), as recorded in the baseline frontier.

## 4. Alignment of query and document principal directions

Mean principal cosine between the top-32 TQ directions and the top-32 document directions: FOX 0.44, LIB 0.46, NB 0.69. Query and document principal subspaces overlap only partially.

## Consequence

A Shared Atlas fitted only to documents uses its rank budget on directions that real queries rarely use. A query-aware map can do better on average, but within measured scope it does not close the gap to the decisions that matter.
