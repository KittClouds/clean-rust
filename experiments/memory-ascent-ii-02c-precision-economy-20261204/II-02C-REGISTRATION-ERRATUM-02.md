# II-02C Registration Metadata · Erratum 02

**Applies to:** `ii-02c-dev-v04-parent-pin-erratum-01` Library registration  
**Correction type:** registration-manifest source-hash field only

The first parent-pin label erratum's registration manifest supplied an incorrect value for `source_sha256.original_parent_pin_receipt`. The actual SHA-256 of `II-02C-PARENT-PIN-RECEIPT.json` is recorded in this correction's registration metadata and verified from the local file.

The erratum artifact itself was registered with the correct content hash. Its clarification remains valid: the 133 II-02A entries are `experiment_artifacts`; all 149 source and experiment-artifact entries matched the pinned manifest. No scientific result or parent file changed. The first registration and its readback remain preserved.
