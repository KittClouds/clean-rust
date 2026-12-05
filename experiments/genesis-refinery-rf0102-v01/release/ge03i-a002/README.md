# GENESIS Inspector v0.1.0 · GE-03I A002

This is a machine-local engineering release for the paired synthetic GE-03C R04 fixture. It is not a general Library client or production integration.

## Run

From PowerShell:

```powershell
& '.\release\ge03i-a002\Run-GenesisInspect.ps1'
```

The default request uses the local synthetic document and denies source-byte return. To choose another pinned request, pass its path under `requests\ge03i-a002`. To save a receipt, pass a new file path under `receipts\ge03i-a002`; existing receipts are never overwritten.

```powershell
& '.\release\ge03i-a002\Run-GenesisInspect.ps1' `
  -RequestPath '.\requests\ge03i-a002\inspect-doc6-sidecar.json' `
  -ReceiptPath '.\receipts\ge03i-a002\local-run.json'
```

Source text is denied by default. `-AllowSyntheticFixtureSource` is only for an explicitly permitted local synthetic-fixture run. It does not grant access to operational sources.

## What it does

The single `inspect` operation composes native GENESIS retrieval, exact source-coordinate replay, typed source-to-graph correspondence, bounded traversal, the independent topology check and optional reverse source resolution. JSON receipts separate deterministic results from timing and execution measurements.

Both transient CSR and the parent-bound mmap sidecar are supported for the pinned fixture. Authority is unavailable; NER and NLI were not run. Structural connectivity is not a semantic claim.

## Machine-local binding

The release binary and runner are pinned to the A002 workspace and synthetic fixture. Keep the original workspace at its current path. The packaged binary is a byte-identical copy; the runner uses the canonical build under `D:\phoenix-target-overgraph` so the recorded build identity and Windows Job Object supervision remain enforced.

Request schema: `schemas\GENESIS-INSPECT-REQUEST-v01.schema.json`  
Receipt schema: `schemas\GENESIS-INSPECT-RECEIPT-v01.schema.json`  
Detailed interface: `..\..\GE03I-INTERFACE-CONTRACT-V01.md`