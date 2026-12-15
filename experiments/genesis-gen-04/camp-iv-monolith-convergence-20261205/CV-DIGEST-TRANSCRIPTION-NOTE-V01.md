# CV Digest Transcription Note V01

**Campaign:** MONOLITH-IV-G3C-CONVERGENCE
**Type:** Append-only provenance note. No historical document or receipt is edited.

## Finding

Two digests recorded in earlier campaign records contain one extra `a` relative to the recomputed SHA-256 of the file they name. Both are 65 characters and therefore not valid SHA-256 values:

| Record | Recorded (65 chars) | Recomputed file SHA-256 (64 chars) | Difference |
|---|---|---|---|
| Timing protocol digest in `receipts/CV-EXECUTION-BINDING-V01.json` | `a76fece719f909525e0164daaa15c6619768d7f147352007c11467eee2a7c20ce` | `a76fece719f909525e0164daa15c6619768d7f147352007c11467eee2a7c20ce` | doubled `a` after `…164d` |
| Resource-cap deviation digest in `CV-LIBRARY-MANIFEST-PRINCIPAL-V02.json` (unregistered) | `c3479c7f366ce647bacb64e4bb2daaa1f18b48b2f37c49daa1058d2021328e749` | `c3479c7f366ce647bacb64e4bb2daa1f18b48b2f37c49daa1058d2021328e749` | doubled `a` after `…bb2d` |

The second case was introduced by a transcription in the V02 principal manifest. The Library rejected that manifest's registration on the malformed digest (`config_sha256['resource_cap_deviation']` must be 64 hex characters). The corrected principal manifest `CV-LIBRARY-MANIFEST-PRINCIPAL-V03.json` computes every digest from file bytes.

## Consequence

- The timing protocol digest in the pre-run binding receipt remains malformed. Its cryptographic binding is not established, as stated in `CV-PROTOCOL-HASH-RECONCILIATION-V01.md`.
- The V02 principal manifest is preserved unregistered for provenance. It is superseded by V03 and must not be used as a registration source.

## Process note

Digests in future campaign manifests must be computed programmatically from the named file bytes, not typed by hand.
