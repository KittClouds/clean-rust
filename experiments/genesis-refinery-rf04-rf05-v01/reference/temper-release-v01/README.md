# GENESIS Refinery RF03/RF04 release candidate

This is a standalone, local engineering candidate for the W1-H / IDX-P1 native GENESIS acquisition engine. It contains the isolated two-crate Rust source package, the exact release executables, and a machine-readable release manifest.

## Contents

- `source/` — `genesis-types` and `genesis-core`, with locked dependencies, tests and examples.
- `bin/genesis-refinery-golden.exe` — frozen W1-H / IDX-P1 compiled-reopen golden runner.
- `bin/native_host_rf03.exe` — synthetic host binding, permission and source-slice example.
- `bin/native_lifecycle_rf03.exe` — diagnostic S01 lifecycle and independent reader example.
- `RELEASE-MANIFEST-V01.json` — exact source and executable SHA-256 identities.

The golden runner accepts `verify <retained-output-directory>` and creates its artifacts with create-new semantics. Choose a new empty output directory for each run.

The native host and lifecycle programs are synthetic development examples, not services or installers. The lifecycle example's command is:

```text
native_lifecycle_rf03.exe measure <corpus.json> <queries.json> <new-output.gnr>
```

For callers reopening an existing representation, use `NativeIndex::open_compiled_bytes` with the expected generation, configuration, generation-manifest digest, whole-artifact SHA-256, and an explicit artifact byte ceiling. Check file length before allocating the byte buffer. The core's byte limit is a second check. Permission and source-currentness decisions remain with the host.

The retained sample representation is in the attempt's `measurements/artifacts` directory; raw representation payloads are intentionally excluded from Library registration.

This candidate is not installed in production, is not integrated with Memory Ascent, and does not claim performance superiority or semantic qualification.
