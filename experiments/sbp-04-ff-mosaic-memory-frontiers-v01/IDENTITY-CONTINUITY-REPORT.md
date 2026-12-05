# Identity Continuity Report (`C4` & `Stage B`)

Across drift (`08_identity_drift`), reassignment (`09_identity_reassignment`), and ambiguous aliasing (`10_ambiguous_alias`):
- Under bounded drift (`sigma=0.09`), cosine epoch continuity preserves valid migration (`1.0000`).
- Under epoch reassignment (`09`), version+epoch check catches `1.0000` invalid migrations (`Abl_1` leaks `1.0000`).
- Under alias collision (`10`, `rho=0.96`), margin gating prevents wrong-target binds (`1.0000` catch vs `Abl_1` `1.0000` wrong bind).
