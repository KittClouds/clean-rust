# REFINERY III · Persistent byte anatomy

## Scope

This is a byte-level inventory of the retained 100,000-document W1-H / IDX-P1 GNRF v1 artifact used in the matched RF04/RF05 measurements. It describes the incumbent format; no new persistent format was introduced.

## Artifact

| Section | Bytes | Share |
|---|---:|---:|
| Little-endian frame and digest header | 156 | <0.01% |
| Source/configuration metadata JSON | 26,203,193 | 9.29% |
| Query-state JSON | 255,900,562 | 90.71% |
| Total | 282,103,911 | 100% |

Artifact SHA-256: d18490bde97f46999333f5fc9c65cff7c746f9f7dccd327dd28a096a27b68d0c. Population digest: 76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef. Generation-manifest digest: 06ff7bf840f1d20f6f4a9cb35c874fc855aeb8edd0110f34c1fba5a1ac257f08.

GNRF v1 uses a 156-byte header, then metadata and query-state JSON sections. Each section carries SHA-256 and BLAKE3 digests. The file holds source identities and index state, not document bodies. Open maps the file for checks and parsing, then reconstructs owned runtime structures. It avoids rerunning the source builder, but it is not a zero-copy serving format.

The query-state JSON is the dominant persistent cost. This campaign did not replace it with a binary or mapped section format. Therefore the treatment gains below affect serving allocation and transient activation peaks, not the 282,103,911-byte file size.

## Limits

This is one SCALE100K synthetic fixture. The inventory is exact for the artifact framing and section lengths. It is not a broad format-size forecast, nor a measure of disk cache residency or total host storage pressure.

## Evidence

Primary source: measurements/scale100k-c0-r02.json. Paired A1-P summary: measurements/scale100k-native-a1p-paired-summary-v02.json. GNRF v1 inherited specification: reference/temper-index/RF0102-PERSISTENT-FORMAT-V01.md.
