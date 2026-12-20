# Developmental sufficiency atlas · exact reference instrument

**Status:** CPU fixture completed; not a neural-network result.  
**Script:** `tools/verify_developmental_sufficiency.py`  
**Receipt:** `artifacts/math-reference/developmental-sufficiency.json`

For an append-only RLS learner with (H\succ0), (w=H^{-1}b), permitted teaching inputs (x=Ua), and permitted probes (v=Uc) for fixed orthonormal (U), the candidate retained representation is

\[
e=U^T w,\qquad K=U^T H^{-1}U.
\]

The closed updates are

\[
e'=e+\frac{Ka(y-a^Te)}{1+a^TKa},\qquad
K'=K-\frac{Kaa^TK}{1+a^TKa}.
\]

The fixture compares 32 identical subspace teaching events between full-matrix RLS and this projected recurrence in float64. It checks current execution, developmental geometry, and allowed probe predictions after every event. It also constructs twins with the same current execution but different (K), applies the same teaching event, and checks that their future predictions separate. An event outside the declared subspace is recorded as a scope boundary rather than counted as a failure of the theorem.

The second fixture checks the CMM pre-RMSNorm scalar identity

\[
m_{t+1}=m_t+\frac{q_{t+1}-m_t}{\lambda b_t+1}.
\]

This verifies arithmetic for the isolated recurrence, not a full-network effect. Neural parity, finite-precision comparisons to upstream, and any claim about learned behavior remain pending.
