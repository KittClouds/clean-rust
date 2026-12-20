# Stage D3 · Bounded Relationship Proposal & Learned Compatibility Study (`CMP0..CMP6`)

- **Contract:** `P_learned <= 24` shortlist per admitted candidate; explicit `NULL` competition option; strict `M_identity` missing-cluster mask.
- **Wall time:** `16.03s`

## Shortlist Recall vs Deterministic `DD4` and `DD3`

```json
{
  "DA_ACQ_475": {
    "targets_with_identity_cluster": 7594,
    "targets_with_available_same_cluster_witness_in_p6": 4208,
    "dd4_proposal_recall": 0.9092205323193916,
    "dd3_proposal_recall": 0.9173003802281369,
    "plearned_bounded_proposal_recall": 0.9864543726235742,
    "dd4_recalled_targets": 3826,
    "dd3_recalled_targets": 3860,
    "plearned_recalled_targets": 4151
  },
  "DA_CAL_163": {
    "targets_with_identity_cluster": 2993,
    "targets_with_available_same_cluster_witness_in_p6": 1700,
    "dd4_proposal_recall": 0.9223529411764706,
    "dd3_proposal_recall": 0.93,
    "plearned_bounded_proposal_recall": 0.9776470588235294,
    "dd4_recalled_targets": 1568,
    "dd3_recalled_targets": 1581,
    "plearned_recalled_targets": 1662
  },
  "cal_examples_scored": 19776,
  "cal_groups_scored": 2888
}
```

## Compatibility & Downstream `DA-CAL` Arms

```json
[
  {
    "arm": "CMP0_DD4_DET",
    "top1_same_cluster_acc_when_present": 0.9930555555555556,
    "false_bridge_rate_on_null_targets": 0.015067650676506766,
    "cal_joint_f1_pct": 29.329488103821195,
    "cal_damage_d": 23
  },
  {
    "arm": "CMP1_DD3_DET",
    "cal_joint_f1_pct": 29.370226257385795,
    "cal_damage_d": 28,
    "cal_delta_vs_dd4_pp": 0.0407381535646012
  },
  {
    "arm": "CMP2_PAIRWISE_LOGISTIC_OOF",
    "oof_nll": 0.12162982682478611,
    "oof_brier": 0.032733607644795444,
    "oof_ece": 0.01836928250773119,
    "hard_neg_same_surface_fp_rate": 0.44458204334365325,
    "hard_neg_shared_type_fp_rate": 0.005201929442920647
  },
  {
    "arm": "CMP3_GROUPED_NULL_RANKER_OOF",
    "top1_same_cluster_acc_with_null": 0.9062876415321609,
    "null_option_correct_abstention_rate": 0.97539975399754,
    "cal_joint_f1_pct": 29.09457900807382,
    "cal_damage_d": 30,
    "cal_delta_vs_dd4_pp": -0.2349090957473765
  }
]
```
