# Memory Ascent II-02A · Vector Anatomy

Bounded, model-free investigation of the current local TurboQuant-style kernel and its fit with the BC1 SQLite/Coordinate Foundry substrate.

## Result

`II-02A-SCIENTIFIC-CLOSEOUT.md` records the disposition: `II_02A_VECTOR_ANATOMY_COMPLETE__READY_FOR_PERSISTENT_GEOMETRY`.

The current measured candidate is `II-02A-DEV-V03`. Its immutable executable, metadata, synthetic `.phxe1`/`.phxq1` inputs, numerical receipt, fresh-process replay and verification logs are under `runs/ii-02a-dev-v03/`. V01 and V02 attempts remain preserved with their errata; do not use them as the final latency figures.

## Reproduce

From this directory, using the recorded local Rust toolchain:

```powershell
cargo fmt --check
cargo test --release --offline
cargo clippy --release --all-targets --offline -- -D warnings
cargo build --release --offline
```

The workspace `target` is a junction to `G:\memory-ascent-ii-02a-target`; a separately copied and hashed executable is used for the measured build and fresh-process replay. To run another copy of the deterministic probe, supply a new empty output directory:

```powershell
<archived-vector-anatomy.exe> build <new-output-directory>
<archived-vector-anatomy.exe> replay <new-output-directory>
```

Do not point it at an existing receipt directory; the instrument refuses to overwrite a numerical receipt.

## Evidence map

- `II-02A-VECTOR-ANATOMY.md` — implementation and format anatomy.
- `II-02A-NUMERICAL-FIDELITY.json` — exact V03 numerical observations.
- `II-02A-MEMORY-PASSPORT.json` — lifecycle, size and process-memory summary.
- `II-02A-INTEGRATION-FINDINGS.md` — SQLite and Coordinate Foundry mapping.
- `II-02A-VERIFICATION-RECEIPT.json` — scoped checks and disposition.
- `II-02A-SCIENTIFIC-CLOSEOUT.md` — limits and next research decision.
- `II-02A-EVIDENCE-MANIFEST.json` — source and artifact hashes.

No SQLite vector generation, model inference, GENESIS integration, production retrieval, or II-02B work was performed.
