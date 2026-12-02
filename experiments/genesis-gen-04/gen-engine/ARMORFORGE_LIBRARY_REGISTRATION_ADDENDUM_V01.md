# ARMORFORGE Library registration addendum V01

The engineering report's registration paragraph was accurate at its earlier cut: the connected Library tools exposed in chat were read-only. A separate, already configured local Kammi V3 V02 Worker route was then verified and used; no Custody operation or new credential was involved.

- Run: `research:armorforge-gen-engine-flight-00-v01-20261129-f3f8e100`
- Registration: one proposed research run, 32 metadata-only artifact records, 32 `Produced` edges, and successful readback of the run plus all 32 artifacts.
- Route identity: server returned `principalRole=worker`. The V02 initialize/readback did not expose a per-agent actor ID or a server-stamped writer field. The acting agent is recorded here as **Codex (Phae coordinating assistant)** on the basis of this session, not represented as server-authenticated identity.
- Hashing: local SHA-256 and byte counts were checked against the artifact index before writes. The server-side hash tool denied the crate path because it lies outside configured artifact roots. No source, code, result, or model-output bytes were uploaded; records retain metadata and source locations only.
- Authority: all records remain `proposed`. The Library registration does not confer scientific qualification or production approval.

The machine-readable receipt is [ARMORFORGE_LIBRARY_REGISTRATION_RECEIPT_V01.json](results/ARMORFORGE_LIBRARY_REGISTRATION_RECEIPT_V01.json). The first artifact index is intentionally preserved as a pre-registration snapshot; the append-only V02 index records the completed state.
