# ASSAYER-RELEASE-CORRESPONDENCE-V01 (append-only supplement)

Predecessor release manifest: `genesis-foundry-i-casting-20261205-v01/release/RELEASE-MANIFEST-V01.json`
SHA-256 `74226f21248dbeb7f51f9366b6c60300edf8e0b824c199d237ea79cf256846d2`, generated 2026-12-05T22:24:59Z.

The predecessor folder is not modified. This supplement records the difference between that manifest and the predecessor files as they stand now.

## 1. Comparison

| Entries | Match | Changed after manifest | Missing |
|---:|---:|---:|---:|
| 278 | 276 | 2 | 0 |

## 2. The two changed reports

Both were corrected after the release manifest was generated. The Library registration used the pre-correction bytes, and the current bytes differ.

| Report | Manifest and Library bytes | Manifest and Library SHA-256 | Current bytes | Current SHA-256 |
|---|---:|---|---:|---|
| `reports/CASTING-ADMISSION-AND-INTEGRITY-CONTRACT-V01.md` | 7,996 | `9c2967c3f6da4fb39a771474c2e88cbe5051aa70fd3af17c76eced280062a204` | 8,132 | `93688533f88110653b99c24e66cf476f23d203b931e3f3dd28a88e9440731bdd` |
| `reports/CASTING-MALFORMED-ARTIFACT-CONTROLS-V01.md` | 6,553 | `03ceea4ee6464c418c6ba96c2fcbe9db0d73e400b5412cd5dd88b0b919249b38` | 6,709 | `68d74d4a30a4646e3937df923eff6276c43a040b8482fce1ba4a2e71d708ed28` |

The corrections are:

- **Admission contract:** the directory record-count bullet was reworded to the `DecodeBudget::count` wording. It no longer claims that directory counts are checked against the source count, because the native code does not check them.
- **Malformed-controls report:** the digest sentence was made precise about which controls recompute digests.

## 3. Consequence

The Library record for these two artifacts describes the superseded text, not the current file. Both identities are preserved here. Neither is erased. The successor Library registration will register the current bytes as new artifacts and will not overwrite the earlier record.

## 4. Verification

`receipts/ASSAYER-LINEAGE-RECEIPT-V01.json` holds the machine-readable form of these values.
