# GEN-04 Track I Developmental Run V01

Status: `DEVELOPMENTAL_NOT_INDEPENDENTLY_PROTECTED_QUALIFICATION`

This is a completed synthetic-only engineering/development run. It is not a protected evaluation, release qualification, or evidence of generalization to natural or unfamiliar environments.

## Cohort and exposure

- 120 newly generated synthetic worlds; 20 per G1–G6 and 40 per N1–N3.
- Each crossed cell contains 6 or 7 worlds; the report applies equal target-cell mass, 1/18 per G×N cell.
- 960 queries, 960 one-query families, and 1,920 passages (eight queries per world).
- Six frozen contender configurations; naked and temporal-metadata brackets; all six resource regimes.
- Structural validation passed for identities, query seeds, cell counts, declared depths/budgets, witness byte spans, and foil references.
- The generator and witnesses were newly authored synthetic data. The constructor disclosed prior exposure to GEN-04 design/readiness material; that material was excluded from generated content. Family layout and N3 semantics are developmental choices, not frozen independent specifications. The witness labels are generator-authored, not independently adjudicated.
- No forecasts, protected inputs, sealed holdouts, or Track II packets/labels were opened. No tuning or training occurred.

## Execution and results

The separate developmental runner executed the unchanged descriptive core over Track I. The shared core used its synthetic Track II fixture internally; Track II outputs were excluded. No inferential or confirmatory classifications were emitted.

At `NominalPrimary` (960 queries per arm):

| Arm bracket | Candidate pool complete | Returned menu complete | Complete delivery | Loss attribution |
| --- | ---: | ---: | ---: | --- |
| Naked: OPT-DEV-ORD | 960/960 | 960/960 | 920/960 (95.83%) | 40 packing |
| Naked: OPT-DEV-POOLED | 960/960 | 960/960 | 920/960 (95.83%) | 40 packing |
| Naked: OPT-GEN | 960/960 | 960/960 | 920/960 (95.83%) | 40 packing |
| Metadata: OPT-DEV-ORD+META | 800/960 | 800/960 | 760/960 (79.17%) | 160 acquisition; 40 packing |
| Metadata: OPT-DEV-POOLED+META | 800/960 | 800/960 | 760/960 (79.17%) | 160 acquisition; 40 packing |
| Metadata: OPT-GEN+META | 800/960 | 800/960 | 760/960 (79.17%) | 160 acquisition; 40 packing |

The metadata-bracket acquisition losses all occur in G6 (160/160 G6 queries). The 40 nominal packing misses occur in G5. This is an observation about this constructed fixture, not an independently established mechanism finding.

Across all six resource regimes, each naked arm delivered 960/960 in Loose, 920/960 in NominalPrimary and ByteStress, 840/960 in Tight and TokenStress, and 760/960 in ItemStress. Each metadata arm delivered 800/960, 760/960, 760/960, 680/960, 680/960, and 600/960 respectively. Metadata arms had 160 acquisition misses in every regime; remaining losses were packing failures. No query was classified budget-infeasible in this constructed cohort.

The target-cell-weighted and legacy H1/H2 point contrasts were all 0.000, including both metadata contrasts. Per-cell contrast summaries were also zero. Thus this fixture did not distinguish the three arms within either bracket; it supplies no positive evidence for the interventions.

All 36 arm-by-regime resource gates passed in this run. At NominalPrimary, aggregate query p95 ranged from 20.0 to 41.5 µs by arm; the maximum per-world p95 ranged from 22.8 to 46.7 µs. Maximum index size ranged from 41,534 to 42,929 bytes. Reported full-operation allocations and direct-pack allocations were zero. These are local measurements for this runner/workload, not serving latency claims. The semantic-guard summary had zero applicable checks, so it does not establish guard performance.

## Interpretation and limits

The only supportable conclusion is that the frozen runner completed a controlled synthetic Track I workload and emitted descriptive measurements while preserving the resource gates in this fixture. The equal outcomes among arms and all-zero H1/H2 contrasts are uninformative about real-world contender advantage. The constructed G6 and G5 losses are useful plumbing/debug diagnostics, not confirmation of the broader GEN-04 hypotheses.

Track II was not evaluated. This Codex session cannot enforce or demonstrate packet-only tool isolation: the available agent sessions share filesystem, shell, Library, and inter-agent capabilities. No prospective annotation packets were exposed. The prior human-only Track II rule is superseded by the Owner-approved AI-exploratory amendment; lack of human reviewers is not the blocker. The remaining blocker is the actual absence of an enforceable isolation boundary in this execution surface.

The protected prospective runner was not invoked. Its exact-grant/release-lock requirement is a study release gate, not evidence that the live Kammi service is unavailable. No Gate 2 authorization was asserted or fabricated.

## Deterministic bindings

| Artifact | Bytes | SHA-256 |
| --- | ---: | --- |
| Track I cohort | 2,806,735 | `15d25b73032b7de3383d84cfb867f3bb0df1fe13352f01f78f3868a23877f2e1` |
| Construction receipt | 7,176 | `589280f72bfcedb1e853c08e0a411b421e1c37b902b3624582512a56015ffa05` |
| Cohort generator | 22,466 | `ef48df85b1c5c4673df21e6633600187a1b3fbbd1f293ec5bf32aa723200f3db` |
| Developmental runner source (`main.rs`) | 7,766 | `28337c7b597c050f6230b29e42838299878bb06413f6287a0b0461951ed6a865` |
| Runner `Cargo.toml` | 403 | `c6648e0211fd6a5e8743532e508d0a9bb0215fc5d60f380dc411c83074777068` |
| Runner `Cargo.lock` | 12,262 | `51da8711c941cd72bf9e01b257518564cf5e427b7cd9032160ff0c1b733617f9` |
| Developmental runner executable | 1,415,168 | `a28c944c9f07c04d5713e65efb35b83302de591bcb3bbf9dc04ddcb3d3b1a8b8` |
| Full machine-readable run report | 66,036,248 | `c8d8908e03d2e2dbaa21ce912874d388c1660fad12102876917a79511dc53eee` |

Run ID: `4c12bcbe876a439288c92346c13aa85a`.

The run and eight artifact metadata records were registered as proposed research evidence through the existing local Worker route and read back successfully. Registration retained metadata and hashes only; no artifact body was uploaded. The separate read-only Library Reader returned `record is outside the approved Reader scope` for this new Worker record, so independent Reader-surface readback is unavailable for this key.
