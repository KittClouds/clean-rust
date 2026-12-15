# EXACT UNIFIED REPAIR DIFF (CA01R-REPAIR-DIFF.patch SHA-256: 9f45aa58c0575f84b61a3f4b05dc1283bf83e6ed9b0dd1f46d70518aaeb87aab)

```diff
--- v01/src/stage_p4_dim3.py
+++ v02/src/stage_p4_dim3.py
@@ -11,7 +11,7 @@
 import time
 from typing import Any, Dict, List, Tuple
 
-from ca01_common import (
+from ca01r_common import (
     EXP_ROOT,
     EVAL_EPISODES_PER_FAM,
     EVAL_FAMILIES,
@@ -33,7 +33,7 @@
     write_jsonl,
     write_jsonl_gz,
 )
-from stage_p0_instrument import schedule_basis
+from ca01r_common import schedule_basis
 
 
 def _run_d3_episode_chain(Ms: List[int], basis: List[int], bad0: int, rng_aud: Any) -> Dict[str, Any]:
@@ -101,8 +101,10 @@
     I3 = identity_mat(3)
     Ls = [I3]; Rs = [I3]
     for i in range(1, K):
-        Ls.append(ref_b_matmul(Ps[i], ref_b_inv(Rs[-1], 3), 3))
-        Rs.append(ref_b_inv(Ls[-1], 3))
+        Li = ref_b_matmul(Ps[i], ref_b_inv(Rs[i - 1], 3), 3)
+        Ri = ref_b_inv(Ls[i - 1], 3)
+        Ls.append(Li)
+        Rs.append(Ri)
 
     # Pick stage 1 and stage 2 audits; choose an input at stage 2 with same vs distinct transported direction
     x0 = basis[0]
```
