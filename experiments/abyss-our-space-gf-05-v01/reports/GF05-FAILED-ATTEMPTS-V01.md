# GF-05 Failed Attempts and Corrections v01

This index preserves attempted lineages and prevents corrected runs from being mistaken for original successful runs.

- V01 run a001: invalid zero-to-zero decrease; refused before output. See results/gf05-native-fresh-v01-a001/FAILED-RUN-RECEIPT-V01.json and preserved population archive.
- V02 run a002: shared-manifest loader precondition defect; no output. See results/gf05-native-fresh-v01-a002/FAILED-RUN-RECEIPT-A002.json.
- V02 run a003: native parity run exists, but verifier attempts A001/A002 had Arc-size and tuple-order defects. The derived analysis attempt also failed a feature-binding assertion. Corrections and native run are preserved in a003.
- Workspace test A004: compiler stalled without tests beginning; retry with incremental compilation disabled passed. See GF05-WORKSPACE-TEST-FAILURE-A004.json and terminal test receipt A006.
- V02 storage design: claimed clustered edits were not localized. V03 is a new seed freeze with paired hotset and dispersed changes.
- V03 run a004: invalid binding between V03 execution and V02 storage manifest caused independent storage hash failure. See a004/INDEPENDENT-VERIFIER-FAILURE-A001.json and the exact source/population manifests stored beside it.
- V03 run a005: corrected binding, exact population revision recorded, native run and independent parity pass.
- Cargo binary selection: initial command found multiple binaries; explicit abyss-gf05-lab selection resolved it.

The V01 and V02 data remain in place; a005 is the terminal evidence identity. Failure classes here are engineering, fixture, verifier or analysis lineage unless explicitly identified as an adverse measured outcome.
