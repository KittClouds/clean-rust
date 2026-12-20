[note=research_directions | program=THIST | after=thist-living-atlas-gf-01-v01 (GF01, closed, HOLD) | authority=proposed | author=claude_code (engineer) | companion_to=thist-research-docket-rescue-first-v01]

THIST · Three research directions after GF01 (engineer's companion note)

Standing rule (owner, 2026-12-13): Thist is no longer commissioned to beat First Breath. First Breath is the supported numerical retrieval substrate and a control, not a target. The directions below study what a geometry represents and can express. This note records directions only. Nothing here authorises execution: each needs its own owner GO and evaluation lock.

Evidence base: GF01 branch thist-lab-snapshot-2026-12-13 (commits bcff69f8, 86fd07a4), Library a001-a005. Read closeout/THIST-GF01-ERRATA-V01.md before quoting any GF01 figure.

1. TR01 · The Rescue (ACTIVE PRIORITY)
Question: does a product geometry S^(d-1) x H^m, whose hyperbolic factor carries structure that is independent of semantic direction, express relationships that cosine and scalar depth cannot?
Defect being repaired: the original hybrid used x_sem = u and x_hyp = r(h)u, so both factors shared one direction. A scalar-depth control (cosine + depth) beat it.
GF01 facts that bear on it:
- Structure is real and is not in the principal semantic subspace. Hall book subspaces overlap only 0.54-0.77 (top-32), habitats 0.29-0.51, and local intrinsic dimension is 15-22 against a global effective rank of 130-210.
- Hierarchy is available without any model: Hall book > chapter > passage (byte intervals), Notebook and Library record links and revisions.
First steps, all cheap:
(a) Build structural coordinates from the hierarchy alone, for example a Sarkar-style or Poincare tree embedding of the book/chapter/passage tree. Measure tree-distance distortion against curvature and dimension m.
(b) Hold the controls fixed: cosine, cosine + scalar depth, the old hybrid (reconstructed), and exact graph operations on the same tree.
(c) Score separately on query intents that need different factors: semantic (title known-item), hierarchical (ancestor, sibling, same-chapter), and mixed.
(d) Factor interaction: fixed weights first, then a per-intent weight. Report where each factor carries the decision.
Risks:
- The historical H0-Scale figures (sphere 0.583, original hybrid 0.611, cosine + depth 0.625 Recall@10) come from Thist's reading of the Failure Frolic and Swan Nursery records; the engineer has not re-verified them.
- Hierarchical queries derived from the tree risk circularity if the same tree builds the coordinates. The lock must separate structure used for fitting from structure used for judging.

2. The Decision-Resolution Barrier (BANKED)
Question: what resolution must any geometry keep to preserve top-k decisions, and where does the boundary information live?
GF01 facts:
- FOX rank-10 margin median 0.00195; 31.6% of queries below 1e-3.
- Score error is larger than that margin: global PCA 5.5x (median) and 8.8x (RMS) at rank 96, 3.3x and 5.4x at rank 192.
- The x10 - x11 boundary contrast lies mostly outside the principal subspace (62% of its energy at r32, 21% at r192).
- These are aggregate ratios, not per-query failure probabilities.
First steps:
- Per-query failure probability as a function of margin and rank.
- Structure of the boundary-contrast vectors (shared low-rank or not).
- Whether any bound tighter than Cauchy-Schwarz on q_perp' r is provable, so that a certificate is not about 30x the true error.

3. Matryoshka Anatomy (BANKED)
Question: jina-v5-nano may be Matryoshka-trained (to be confirmed from the model card). Do prefix truncations keep decisions better than PCA at equal rank, and how does query/document participation change along the prefix?
First steps (zero new embeddings, existing GF01 vectors):
- Prefix k in {32, 64, 128, 256, 384}, renormalised, compared with global PCA rank k.
- Measure Recall@10, the margin-loss fraction, query capture and the TQ/TD role gap.
Risk: if the model is not Matryoshka-trained, prefixes are an arbitrary basis and this direction collapses to a control.

Custody note: GF01 working data (631 MB, D:/thist-living-atlas-gf-01-v01-data) is retained. Source stores are live and mutable. TR01 and Matryoshka work can reuse the frozen extracts, whose digests are in manifests/THIST-GF01-DATA-MANIFEST-V01.json.
