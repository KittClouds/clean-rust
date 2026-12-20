# GE-03I Interface Contract v01

## Executable

Binary: `genesis-inspect` (version `0.1.0`).

```text
genesis-inspect inspect --request <request.json>
  [--receipt <new-receipt.json>]
  [--allow-source-bytes | --deny-source-bytes]
genesis-inspect --help
genesis-inspect --version
```

The `inspect` command is a combined vertical-slice operation against the pinned local synthetic R04 fixture. Other operation names are explicitly unsupported in v0. This keeps the interface bound to existing APIs rather than presenting unimplemented operations as available.

Requests must be stored under `requests/ge03i-a001`; receipts, when requested, must be new files under `receipts/ge03i-a001`. The executable emits exactly one JSON receipt on stdout. Human diagnostics go to stderr. A receipt file is create-new and synced before the command exits.

## Source bytes

Default behavior omits source text. Returning a source slice requires both `include_source_bytes: true` in the request and `--allow-source-bytes` on the command line. Permission is checked again at reverse resolution, after graph traversal. `--deny-source-bytes` simulates permission revocation for the synthetic controls. It cannot be combined with the allow flag. This local fixture permission mechanism is not a production authorization adapter.

## Result schema

Request and receipt schemas are in `schemas/`. Receipts distinguish deterministic result projection from execution observations. They include pinned source/index/structure/graph identity; hit scores as exact score bits and ranks; replay anchors and structural context; typed correspondence state; provider traversal counts/status/ordered visits; independent topology comparison; reverse-resolution permission and byte range; semantic state; stage statuses; unique input-file lengths (including the request); admitted/returned source bytes; deadline settings; and elapsed time. The unique-file byte count is not represented as cumulative physical I/O.

Incomplete traversal and unresolved/ambiguous correspondence are never reported as complete inspection. `valid_empty` is a successful empty native result. Compatibility results or structural correspondences, if added in a future operation, must not be presented as source entailment or authority.

## Exit codes

| Code | Meaning |
|---:|---|
| 0 | Completed or valid empty result |
| 2 | Invalid request, identity, or input |
| 3 | Unsupported operation |
| 4 | Access refused |
| 5 | Incomplete, budget-limited, or cooperative deadline |
| 6 | Internal or receipt failure |

## Examples

Metadata-only, transient CSR:

```powershell
& '.\scripts\Invoke-GenesisInspect.ps1' `
  -Executable 'G:\genesis-inspect-ge03i-a001\target\release\genesis-inspect.exe' `
  -Request '.\requests\ge03i-a001\inspect-doc6-transient-metadata.json'
```

Permission-checked source-slice return, using the ten-second supervisor:

```powershell
& '.\scripts\Invoke-GenesisInspect.ps1' `
  -Executable 'G:\genesis-inspect-ge03i-a001\target\release\genesis-inspect.exe' `
  -Request '.\requests\ge03i-a001\inspect-doc6-sidecar.json' `
  -AllowSourceBytes
```

The example is local synthetic fixture use only. Do not place raw operational source bodies into request or receipt files.
