# GE-03I interface contract v1

## Executable

Binary: `genesis-inspect` version `0.1.0`. The verified release build is recorded in `receipts/ge03i-a002/GE03I-BUILD-MANIFEST-V01.json`.

## Help and example

```powershell
.\target\release\genesis-inspect.exe --help
.\target\release\genesis-inspect.exe inspect --request requests\ge03i-a002\inspect-doc6-transient.json --allow-source-bytes
```

The standalone D: release binary path used in this attempt is `D:\phoenix-target-overgraph\genesis-inspect-ge03i-a002\target\release\genesis-inspect.exe`. Requests must be under the workspace request root. For routine metadata-only output, omit `--allow-source-bytes`; for explicit refusal, pass `--deny-source-bytes`. The request file also must set `include_source_bytes` to true before source text can be returned.

## Schemas

- Request: `schemas/GENESIS-INSPECT-REQUEST-v01.schema.json`
- Receipt: `schemas/GENESIS-INSPECT-RECEIPT-v01.schema.json`

The deterministic projection is separated from execution-specific measurements. Failures use the same receipt schema with stage and reason. Receipt creation refuses overwrite (`create_new`). Raw source slices exist only in explicitly permitted local execution receipts; sanitized receipts are used for reporting and Library registration.

## Deliberate v0 scope

Only `inspect` is implemented. It composes retrieval, coordinate replay, typed mapping, provider traversal, topology oracle, and optional source resolution. `search`, `trace`, `resolve`, `verify`, and continuity are not standalone CLI subcommands. The current binary is fixture-pinned and is not a general source-library client.
