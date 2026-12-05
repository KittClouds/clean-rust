# IA04 Candidate Panel Metadata Correction V01

**Disposition:** Versioned descriptive-metadata correction; no scoring or scientific result changed.

The V01 candidate atlas and V02 comparison described a 640-document DEV panel with 360 gold mentions. Their per-seed candidate records consistently report 3,620 gold mentions for each of seeds 101, 202, and 303. The 360 value was stale descriptive metadata, consistent with the separate 360-mention IA02 anatomy panel; it was not the IA04 candidate-evaluation denominator.

Atlas V02 and comparison V03 now state **3,620 gold mentions per 640-document seed evaluation**. The same gold set is reused across the three seeds; it is not 10,860 distinct mentions. Candidate scores, model predictions, labels, metrics, and decision locks are unchanged from comparison V02.

## Preserved identities

- Atlas V01 SHA-256: `eb2aef3bc857d98a1ba7204e64182a2ef60fefa76b10bb9a20e4805dcff00756`.
- Atlas V02 SHA-256: `ba9086e2be2d20e450403f56f906d5eb8dcd33fd23a2c56a2365b2cc09c0ad88`.
- Comparison V02 SHA-256: `e028f1a10e56c1c5f38f9653419832221d2d2626279dcfc7bc9b9db50a565a5e`.
- Comparison V03 SHA-256: `6e23ced5a3c264ff67f413f71f22be58be9ad72eef2825b48bed22ea8ce2035c`.

This correction checked the count consistency in the locked comparison records. It did not independently re-verify all files in the 363-entry manifest or replay checkpoints.
