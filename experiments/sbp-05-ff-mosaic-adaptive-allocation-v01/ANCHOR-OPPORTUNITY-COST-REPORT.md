# Anchor Opportunity Cost Report (`SBP-05 Stage D`)

- Every byte spent on anchor factors (`U_r`, `V_r`), quantization scales, and SVD scratch (`Q^(1/2)`, `512 B`) directly displaces auxiliary sparse content slots under a fixed total cap `B`.
- At `B = 2,048 B`, `AN3_task_weighted_svd_r4` displaces `6` slots (`aux_content_acc = 0.3750`), `AN4_direct_prot_snapshots` displaces `2` slots (`0.6250`), and `AN0_no_anchor` keeps all base slots (`0.7500`).
