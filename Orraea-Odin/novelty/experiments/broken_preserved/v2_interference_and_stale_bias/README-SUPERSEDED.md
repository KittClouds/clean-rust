# SUPERSEDED / PRESERVED — v2_interference_and_stale_bias
- Status: ALL 7/7 GATES PASSED, but exposed genuine DEV interference defect (preserved before v3 refinement; v2 holdout seeds 20000..20127 retired and NOT reused for v3).
- Observed DEV Defect:
  1. On DEV (32 seeds), blate_aether_holo (6795 exits) outperformed 
ovelty_full (6771 exits) by +24 exits because Aether and HOLO injected stale pre-switch bias during disputed regime switches (sigma_dispute_score >= 2), fighting Glasswing+CREDIT post-switch adaptation.
  2. In Wake Stage 5 (+Synapse/ACT/Attention/Chronocyte), exits=58 vs eplay=60 (causal_delta=-2) because Chronocyte accumulated context_state without dispute decay.
- v3 Repair (DEV-motivated; evaluated on fresh untouched holdout seeds 30000..30127):
  - Gate Aether, HOLO, and Chronocyte Phase-A bias by calm state (!sigma_unc && sigma_dispute_score < 2) and decay context_state/holo_factors by >> 1 upon disputed switch (sigma_dispute_score >= 2), preventing stale memory from overriding fast post-switch relearning.
