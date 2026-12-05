# Slipstream representation compatibility V01

## Inherited representation

The candidate remains W1-H / IDX-P1 with raw exact impacts and GNRF v1. It is a query-execution geometry option, not a new persistent representation. No source-index build format, compiled snapshot format, source coordinate, generation binding, scoring formula, candidate ordering, or default dense behavior is changed. The parent Cargo.lock is byte-identical and no crate was added for Slipstream.

## Selection and configuration

The normal dense workspace remains the default. Windowed workspaces are explicitly constructed for widths 256, 2,048, or 16,384 and are opt-in through the `slipstream` feature and existing native API. Pool-over-window, pool-over-configured-cap, V3 inventory, and competitive scheduler cases return explicit refusal errors. Diagnostic complete touched inventory is opt-in and population-sized.

The final compiled-reopen golden binary accepts a `--window-docs` option. All three supported golden widths passed 7,120 checks with zero mismatches. The binary is the tested release build and is retained at `release/genesis-refinery-golden-slipstream-v01.exe`, SHA-256 `55b2083681dfc1078fd0d95414d9f8e73d0f34884dd4d334b32a4ee851568d47`, 1,198,592 bytes.

## A1-P compatibility

The A1-P window path was exercised with the explicit posting-consumption counter controls: five integration tests passed. This establishes compatibility on those controls; the compiled-reopen goldens were run on the raw-exact Slipstream candidate, not on A1-P. A1-P plus Slipstream therefore remains a bounded developmental interaction, not a separately golden-qualified serving release.

## Parent and frozen code

Forty of forty protected parent source files match their pinned inventory. All thirteen frozen standalone kernel modules remain byte-identical. Four copied engineering source files are modified in the successor; the two new Slipstream harness/test files are additive. Six other additions are carried parent workspace JSON inputs, not new Slipstream logic. Cargo.lock is unchanged. See `receipts/SLIPSTREAM-FINAL-REFERENCE-INTEGRITY-V01.json` for exact identities.
