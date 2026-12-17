# GF-05 Publication and Recovery Receipts v01

The native lifecycle arm published three immutable generations and verified three generation-binding manifests. One stale expected-head publication was refused. A pinned historical reader preserved old bytes; restore republished verified content as generation-0003-restore. Retained payload accounting was 393,216 bytes; reclaimed bytes were zero.

Implemented scope: same-volume process-level immutable payload, verified manifest and commit marker. Tests inject process exits and check publication/recovery behavior.

Not tested: OS crash, power loss, hardware write-cache durability, multi-process concurrent builders, branch roots/merge, retirement/reclamation with active reader census, interrupted external payload persistence. This receipt does not establish filesystem durability beyond the tested process-level contract.

Canonical data: ../results/gf05-native-fresh-v01-a005/GF05-EXECUTION-RECEIPT-V01.json and ../results/gf05-native-fresh-v01-a005/continuity-store/.
