# REFINERY III · Mapped activation comparison

## Method

Three fresh-process runs per arm reopened the same 282,103,911-byte GNRF v1 artifact on a warm filesystem cache. The mapped diagnostic streamed a whole-file SHA-256 before open, used the existing read-only mapped open, then performed a second whole-file hash check. The byte-buffer comparator read the entire artifact into a temporary vector and opened from that buffer. Both arms produced identical result fingerprints and reported zero source-builder calls.

## Results

| Serving arm | Mapped pre-hash + open | Byte read + open | Time ratio | Mapped private after open | Byte-buffer private peak |
|---|---:|---:|---:|---:|---:|
| Raw C0 | 2.063 s | 1.988 s | 1.038× | 241.2 MiB | 511.0 MiB |
| A1-P | 2.348 s | 2.137 s | 1.099× | 247.1 MiB | 517.2 MiB |

The diagnostic post-open whole-file recheck added a median 249.5 ms for C0 and 250.0 ms for A1-P; this check is excluded from the table's mapped operational-time estimate. The mapped path avoided about 270 MiB of transient private peak, at a measured warm-cache time cost of about 3.8% for C0 and 9.9% for A1-P.

## Limits and disposition

This is a local comparison, not a cold-storage test. The additional before/after hashes are diagnostic safeguards and do not make the existing API's digest-to-open file-handle binding atomic. The map is used for validation/parsing and then the engine owns decoded state. No serving state is kept zero-copy mapped. This is an activation-memory technique with a time tradeoff, not a new production API or an end-to-end lifecycle qualification.

Evidence: measurements/mapped-open-comparison-v02.json. The earlier v01 summary is preserved but superseded for concise reporting by v02.
