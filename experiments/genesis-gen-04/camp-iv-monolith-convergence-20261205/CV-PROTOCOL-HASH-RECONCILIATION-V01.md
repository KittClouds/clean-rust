# CV-04A Protocol Hash Reconciliation V01

**Campaign:** MONOLITH-IV-G3C-CONVERGENCE  
**Type:** Append-only provenance correction; historical binding preserved  
**Scope:** Clean timing protocol digest only

## Finding

The pre-timing receipt `receipts/CV-EXECUTION-BINDING-V01.json` (receipt SHA-256 `6d9f87f398ba3bfe27cafca1ad7964814f335451f01574aed3c7670f147c5903`) records the timing protocol digest as:

`a76fece719f909525e0164daaa15c6619768d7f147352007c11467eee2a7c20ce`

That value is **65 hexadecimal characters**, so it is not a valid SHA-256 digest. The exact file `CV-04A-CLEAN-TIMING-PROTOCOL-V01.md` currently hashes to:

`a76fece719f909525e0164daa15c6619768d7f147352007c11467eee2a7c20ce`

The corrected value was recomputed from the file bytes after the discrepancy was found. The historical binding receipt is not edited or replaced.

## Consequence

The binding receipt's source-tree, manifest, lockfile, executable identities, and pre-timing creation time remain recorded as before. Its protocol hash field does **not** cryptographically bind the protocol bytes. File custody and the stored timing protocol content support reconstructing the intended schedule, but this reconciliation is post-run and is not a substitute for a valid pre-run digest binding.

Accordingly, retain the 48 clean timing cells as descriptive observed results with their source/build and result-parity evidence. Do not claim that the timing protocol was correctly SHA-256-bound by `CV-EXECUTION-BINDING-V01.json`. No cell is repeated: the aggregate output ceiling had already been exceeded, and repeat timing would not repair the historical provenance defect.

## Append-only handling

- Preserve the original binding receipt and all 48 valid timing cells unchanged.
- Use the corrected protocol digest above in subsequent manifests and indexes, alongside this reconciliation reference.
- A later continuation must create a new binding receipt before any fresh measurement.

