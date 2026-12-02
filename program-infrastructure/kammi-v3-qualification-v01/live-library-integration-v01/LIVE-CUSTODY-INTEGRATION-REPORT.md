# Kammi V3 Phase 1.5 — Live Library Custody Integration

**Date:** November 23, 2026  
**Disposition:** `KAMMI_V3_PHASE1_5_LIVE_CUSTODY_INTEGRATED / V3_SERVICE_ACTIVATION_NOT_PERFORMED`

## Result

The frozen Kammi V3 Phase 1.5 custody archive was imported into the live Kammi V1 Library and sealed. The operation used the existing authenticated local Library writer after checking the exact executable path, SHA-256, SYSTEM owner SID, listener PID, and ownership of the established loopback connection before sending the protected bearer credential.

- Archive SHA-256: `6f76807b1234772616a0a6203bdcedf20df15eacdc5a80862575808e6088bb20`
- Archive size: `1,495,112` bytes
- Library artifact ID: `sha256:6f76807b1234772616a0a6203bdcedf20df15eacdc5a80862575808e6088bb20`
- Import event: `sha256:792718aa09120dbdd215fd39741771615884cc87d59ab70b71bf3ddb77e52ba6`
- Archive seal root: `sha256:8c1fe16ab5f9ae899b9a93cca8ff8c182b99a3b859da6d228a056df062ec5ebc`
- Seal event: `sha256:1f25b0f4ef28b4775fe4fd53b872a7ca4d3eab4b21b54af4655cfc613436497f`
- Verified lineage closure: 1 entry; contains the exact archive artifact.
- Live writer: PID `6536`, SYSTEM SID `S-1-5-18`, executable SHA-256 `407129cb327e4776f1a0d7f66f0f9774b243f17796e6422c26a7c848188451fc`.
- Authenticated status and final seal-lineage verification both succeeded.

## Attempt history

Attempts v01 and v02 stopped at authenticated pre-import status because the PowerShell 5.1 code treated an empty GET body as null. Both receipts show no artifact ID and no seal root. The v03 successor initialized a concrete zero-length byte array for bodyless requests and completed import, seal creation, and lineage verification. Historical attempts and receipts are preserved unchanged.

## Scope and limits

This closes **archive custody integration**. It does not deploy, start, or replace the Kammi V3 service, alter the frozen V3 source or binaries, modify the live V1 Library runtime, or rerun the V3 qualification suite. The frozen archive remains a local preservation copy on D: as well; that copy is not an off-host backup.

The previously recorded qualification remains the basis for the Phase 1.5 disposition: matrix 28/28, failure injection 10/10, and MCP interoperability across 3 profiles / 8 access checks. This custody operation verified and registered the exact frozen archive; it did not independently repeat those tests.

## Evidence in this package

This record includes the three versioned integration requests, three operational scripts, and all three execution receipts. The manifest records SHA-256 and byte size for every included file. The successful receipt is `successful-import-and-seal-receipt-v01.json`.