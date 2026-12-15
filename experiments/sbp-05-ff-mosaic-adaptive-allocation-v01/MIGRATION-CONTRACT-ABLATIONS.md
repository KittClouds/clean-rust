# Migration Contract & Safeguard Ablations (`SBP-05 Stage B`)

Evaluated across `9` lifecycle scenarios x `120` paired episodes each.

| Contract / Ablation | Bytes | Zero Hazards | Stale Rate | Corrupt Rate | Wrong-ID Rate | Prot Viol Rate | ABA Err Rate | Valid Avail | Rollback OK |
|---|---|---|---|---|---|---|---|---|---|
| `M3_write_through` | `616` | `True` | `0.0000` | `0.0000` | `0.0000` | `0.0000` | `0.0000` | `1.0000` | `1.0000` |
| `M4_version_writeback` | `400` | `False` | `0.0000` | `0.0444` | `0.0000` | `0.0000` | `0.0000` | `0.9531` | `1.0000` |
| `M4q_quality_writeback` | `448` | `True` | `0.0000` | `0.0000` | `0.0000` | `0.0000` | `0.0000` | `0.9765` | `1.0000` |
| `M6_full_contract` | `652` | `True` | `0.0000` | `0.0000` | `0.0000` | `0.0000` | `0.0000` | `1.0000` | `1.0000` |
| `Abl_1_no_id_disambig` | `620` | `False` | `0.0000` | `0.0000` | `0.0444` | `0.0000` | `0.0000` | `0.9531` | `1.0000` |
| `Abl_2_no_quality_gate` | `640` | `False` | `0.0000` | `0.0444` | `0.0000` | `0.0000` | `0.0000` | `0.9531` | `1.0000` |
| `Abl_3_no_rollback_fence` | `636` | `False` | `0.0222` | `0.0000` | `0.0000` | `0.0000` | `0.0000` | `1.0000` | `0.7778` |
| `Abl_4_no_inval_fence` | `636` | `False` | `0.0111` | `0.0000` | `0.0000` | `0.0000` | `0.0000` | `1.0000` | `1.0000` |
| `Abl_5_no_source_retire` | `632` | `False` | `0.0444` | `0.0000` | `0.0000` | `0.0000` | `0.0000` | `0.9531` | `1.0000` |
| `Abl_6_no_prot_check` | `628` | `False` | `0.0000` | `0.0000` | `0.0000` | `0.0222` | `0.0000` | `0.9765` | `1.0000` |
| `Abl_7_no_epoch_aba` | `636` | `False` | `0.0111` | `0.0000` | `0.0000` | `0.0000` | `0.0111` | `0.9765` | `1.0000` |
| `Joint_no_inval_no_retire` | `616` | `False` | `0.0556` | `0.0000` | `0.0000` | `0.0000` | `0.0000` | `0.9531` | `1.0000` |
| `Joint_no_qual_no_rollback` | `624` | `False` | `0.0222` | `0.0444` | `0.0000` | `0.0000` | `0.0000` | `0.9531` | `0.7778` |

## Quality-Checked Minimal Migration (`M4q`, `448 B`) vs. `M4` (`400 B`) vs. `M3` (`616 B`) vs. `M6` (`652 B`)
- `M4_version_writeback` (`400 B`) saves bytes vs. `M3`/`M6`, **but** suffers nonzero payload corruption (`S3_lossy_quant_corrupt`) without a write-back quality gate.
- Adding the `48 B` quality gate (`M4q_quality_writeback`, `448 B`) restores **`0.0` corruption and `0.0` authority hazards** cleanly while remaining smaller than `M3` (`616 B`) and `M6` (`652 B`), trading slight availability (`valid_avail < 1.0`) when lossy write-backs are safely rolled/abstained.
- Unlike `SBP-04`, **every single safeguard ablation** (`Abl_1` through `Abl_7`) and both joint ablations exhibit strictly nonzero empirical hazard rates inside the 9-scenario lifecycle suite.
