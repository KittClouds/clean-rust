# Original Hypothesis Disposition (`CA2-H1..CA2-H8`, Restored Meanings)

## CA2-H1 · Execution competence does not guarantee teaching competence
- **Disposition:** `supported`
- **Adjacent Evidence:** 816/2880 noisy adjacent links had competent donor H[i-1] (relF<=0.10) yet incompetent recipient M[i] (826/1548 also failed under oracle M[i-1]).
- **Cumulative / Inherited Context:** v01 exploratory showed 1,610/2,880 composite proxy failures; CA-2R separates genuine adjacent factor donor error from cumulative conditioning.

## CA2-H2 · Acquired geometry affects downstream amplification
- **Disposition:** `supported`
- **Adjacent Evidence:** Adjacent k=30, s=0.001: R2 loss=0.12524 vs oracle R8=0.00014; at k=100, s=0.001: R2=0.50827 vs R8=0.00141 (inherited error avoids saturation plateau seen in cumulative!).
- **Cumulative / Inherited Context:** Cumulative oracle at k=100, s=0.001 suffers cond(C2)=30244.0 vs adjacent cond(M2)=100.0.

## CA2-H3 · Shared inherited bias can persist under repeated composite experience
- **Disposition:** `supported`
- **Adjacent Evidence:** Stage R3 rank-1 bias 0.01 u v^T X yields valid cert 0.0% under nominal sigma; factorial inherited-only k=100 s=0.001 mean L=0.98084.
- **Cumulative / Inherited Context:** Inherited-only cumulative final L=0.76617; Stage A4 analytical witness remains invariant to noiseless sample count n.

## CA2-H4 · Public uncertainty estimates can predict unreliable acquisition
- **Disposition:** `supported_with_conservatism_caveat`
- **Adjacent Evidence:** Under ADJACENT_FACTOR, 0 conditional certificate violations across all 600 nominal chains! At k=30 s=0.001 finite issuance=0.0% (<=0.10 issuance=0.0%, U1 joint cov=87.5%).
- **Cumulative / Inherited Context:** Cumulative direct bound eta + ||Chat - Q||_2 achieved 100.0% validity at k=30, s=0.001.

## CA2-H5 · Independent geometric audits can improve acquisition
- **Disposition:** `supported`
- **Adjacent Evidence:** Operational F2 (2 weak audits) raises k=30, s=0.001 NovelComp from F0 43.9% to 98.9% (vs F3 random 84.7%); inherits v01 D3 vs D2 exploratory confirmation.
- **Cumulative / Inherited Context:** Direct audits break shared composite conditioning bottlenecks directly on stage M_i.

## CA2-H6 · Partial identified functionality can remain useful
- **Disposition:** `supported`
- **Adjacent Evidence:** Singular rank-3 M0 materialized via TSVD PartialCommit (120 eps) executes in-subspace queries cleanly while rejecting nullspace directions (`UNSUPPORTED_SUBSPACE_DIRECTION`) and blocking unidentifiable downstream propagation.
- **Cumulative / Inherited Context:** Analytical A6 witness shows agreement strictly on image(A).

## CA2-H7 · Reciprocal acquisition can preserve prior functionality
- **Disposition:** `supported`
- **Adjacent Evidence:** 100% prior retention (max diff <= 1e-12) across all primary R1 worker commits, R4 operational policies F0..F5, 720 cloned fork groups (720/720), and post-commit read-only donor-off forks (720/720).
- **Cumulative / Inherited Context:** CUMULATIVE_PRODUCT worker execution also preserved all committed factors.

## CA2-H8 · Uncertainty-aware collective acquisition earns its complete cost
- **Disposition:** `inconclusive`
- **Adjacent Evidence:** Governed F5 maintains strict safety (defers=3.00 at k=100, s=0.01) but sacrifices acquisition coverage relative to ordinary F2/F4 under k=30, s=0.001 (F5 NovelComp 33.3% vs F4 81.4% & F2 98.9%). Lower F5 audits at high noise stem from early deferral termination, not superior efficiency.
- **Cumulative / Inherited Context:** Ordinary condition-threshold F4 earns most audit savings cleanly when weak certification slack blocks F5.
