# GL(3,2) TRANSPORTED AUDIT RANK ATLAS (`Stage R2 · 441,840 Exhaustive Subsets`)

- **Total Verified Subsets:** `441840` (`120 x 3,682`), **Total Candidate-Set Mismatches (Direct 168-Bit Mask vs Repaired Transport 168-Bit Mask):** **`0`**.

| Subset Size | Total Cases | Rank 1 (`N=24`) | Rank 2 (`N=4`) | Rank 3 (`N=1`) | Mismatches |
|---|---:|---:|---:|---:|---:|
| Single (`28/chain`) | 3360 | 3360 (`100.0%`) | 0 | 0 | `0` |
| Pair (`378/chain`) | 45360 | 5040 (`11.1%`) | 40320 (`88.9%`) | 0 | `0` |
| Triple (`3,276/chain`) | 393120 | 3360 (`0.85%`) | 174720 (`44.4%`) | 215040 (`54.7%`) | `0` |

- **Cross-Stage Pair Breakdown (`294/chain` = `35280`):** `5040` redundant (`14.29%` = `1/7`), `30240` independent; Within-stage (`84/chain` = `10080`): `100%` rank 2.
- **Three Distinct Audits Insight:** Even `3` distinct nonzero audits uniquely identify the collective anchor only `215040/393120` (`54.7%`) of the time because collinear triples (`28`) and planar rank-2 triples (`1,456` per chain = `7*(C(12,3)-3*C(4,3))`) remain partially underdetermined by finite-field geometry.
