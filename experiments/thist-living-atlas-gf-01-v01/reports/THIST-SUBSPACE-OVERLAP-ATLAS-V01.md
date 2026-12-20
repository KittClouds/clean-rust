# THIST-SUBSPACE-OVERLAP-ATLAS-V01

Campaign `thist-living-atlas-gf-01-v01` · Authority: proposed · Qualification: HOLD · Review: single AI engineer, exploratory.

Sources: `results/T01-ANATOMY-V01.json`, `results/T01-SHIFT-METRICS-V01.json`. The measure throughout is the mean principal cosine between top-32 PCA subspaces (1 = identical, ≈0.04 = random at d=768).

## 1. Between habitats

| | FOX | LIB | NB |
|---|---:|---:|---:|
| FOX | 1 | 0.288 | 0.301 |
| LIB | | 1 | 0.513 |
| NB | | | 1 |

Library and Notebook (both research records) share about half their principal structure. The literary Hall shares less than a third with either.

## 2. Inside Foxglove (books A–H)

Each book's mean principal cosine to the global FOX top-32 is 0.68–0.85. Book-to-book cosines range from 0.535 (B|H) to 0.775 (F|G). The largest, most recent books (E, F, G) sit closest to the global frame, and the global PCA is dominated by them. The book-mean shift from the global mean is 0.09–0.22.

## 3. Queries vs documents

The mean principal cosine between top-32 TQ query directions and top-32 document directions is FOX 0.44, LIB 0.46, NB 0.69.

## 4. What overlap costs (shift control, approximate global PCA r96, held-out TQ Recall@10)

| Target | own fit | best foreign fit | loss |
|---|---:|---:|---:|
| FOX | 0.416 | 0.258 (NB) | −38% |
| LIB | 0.676 | 0.600 (NB) | −11% |
| NB | 0.784 | 0.591 (LIB) | −25% |

Overlap predicts transfer: the LIB↔NB pair (0.51) loses least, and FOX, at ≤0.30 to either, loses most.

## Disposition (Shared Atlas)

A single shared basis across these habitats is **rejected within measured scope** as an approximate representation. Certified search stays exact under shift, but it was already uneconomic in-habitat. A per-habitat atlas is the only form that survives, and it inherits the economics in the residual atlas.
