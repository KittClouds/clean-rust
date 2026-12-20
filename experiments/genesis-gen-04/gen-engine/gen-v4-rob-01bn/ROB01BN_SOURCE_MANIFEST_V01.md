# ROB-01B-N Source Manifest v01

Review: `ai_only`. Exploratory. Retrieved 2026-12-03.

## Realized families

| Family | Source | Retrieved state | Decisions |
|---|---|---|---|
| A | Kubernetes enhancements KEP corpus, commit `7f857a9c6d3eb0b168712b58306700fc469158b2` | shallow clone; 689 `keps/**/README.md` files, identical to the commit tree | 27 |
| B | Apache JIRA SPARK-20527 (REST record: summary, status, resolution, issue links, description, comments) | single REST response | 1 |

Realized: 2 families, 28 decisions. Target in the owner's plan: 18 families and 72 to 108 decisions. This is a shortfall, not a shortened design.

## Family A census (frozen rule)

- README files: 689. Files containing a frozen-grammar identifier: 477. Identifier matches: 1,442, of which 1,296 are `KEP-` prefixed.
- Lines with two or more identifier matches: 63. With two or more distinct identifier strings: 52 (candidate set, `sources/kep_candidate_lines.json`).
- Lines with two or more distinct KEP numbers: 21 (included).
- Excluded: 31 lines. 23 have one KEP number only, mostly anchor or case duplicates (for example `KEP-4153` and `kep-4153`). 8 have only non-KEP identifier classes (`from-135`, `AES-256`, `Issue-195`, `abc-123`, `pr-2847`, and similar).
- Line 7 duplicates line 6 (same sentence in `5882-deployment-pod-replacement-policy`). It is counted once, as decision D02.

The inclusion and exclusion rule was applied after the candidate list was viewed. It does not refer to any verifier phrase. The identifier-shape precondition is disclosed: a natural source enters the panel only if the frozen grammar can tokenize its identifiers.

## Family B

One comment sentence contains SPARK-12467. The issue has an issue link of type "Duplicate" to SPARK-12467, and resolution "Duplicate". The link and resolution are structured metadata, so they are outside the packet. The sentence itself is hedged ("I think it duplicates ..."). Packet text: "For this issue, I think it duplicates SPARK-12467 in this case."

## Census of families not realized (grammar-class identifiers only)

| Document | Grammar-class identifiers found |
|---|---|
| Kubernetes KEP-2254 (cgroup v2) README | 0 |
| Kubernetes KEP-0752 (endpointslices) README | 1, self-reference `KEP-0752` |
| semver.org specification | 0 |
| PEP 503 (normalized names) | 0 in running text; matches only inside URLs |
| Debian DEP-5 (copyright format) | 0 |
| Debian DEP-14 | self-reference only |
| Unicode UAX #29 | 2 tokens (`ED-17`, `ED-27`), no correspondence statement |

Standards identifiers such as `ISO/IEC 16262` and `ISO/IEC 22275` appear in the public record. The frozen grammar cannot tokenize them, because the grammar class allows only `-` or `.` as separator. A search result stated that ISO/IEC 22275 "cancels and replaces" ISO/IEC 16262:2011. That statement is cited from a search summary and is not in the panel, because it cannot be tokenized.

## Retention

Verbatim source lines are kept locally in `inputs/rob01bn_transfer_packets.json` and `sources/`. They are not registered in the Library. Only metadata and deliverable summaries are registered.
