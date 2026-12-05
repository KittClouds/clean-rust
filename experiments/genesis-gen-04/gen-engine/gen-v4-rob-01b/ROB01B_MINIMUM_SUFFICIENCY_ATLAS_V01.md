# ROB-01B Minimum Sufficiency Atlas v01 (audit, V3 at high budget)

Source: `raw/rob01b/ablation_audit.json`. Scope: the 64 audit decisions that V3 at high budget commits correctly.
For each decision, every subset of the seven observation features was run through the verifier. The minimal sets below are the
inclusion-minimal subsets that reproduce the correct judgment with no unsupported commitment.

Features: grammar, scope, relation, polarity, modality, time, provenance.

## Claims allowed

- Inclusion-minimal sets, as found by exhaustive subset search on this tested population.
- Single-deletion necessity (local only; it does not establish universal minimality).

## Single-deletion necessity (count of decisions that fail when the feature is removed)

| Feature | Decisions that fail | Note |
|---|---:|---|
| provenance | 64 | Definitional: without provenance no commitment is returned. Reported, not interpreted as evidence |
| relation | 39 | Explicit alias, rename, denial, mirror, and temporal relations |
| grammar | 23 | Notation, case, leading-zero, revision, disjointness |
| polarity | 18 | Denial decisions (F8, F10 neg, F11 neg side) |
| scope | 8 | Scope-apparent conflicts and scoped mirror |
| time | 8 | Temporal validity in F10 and F11 |
| modality | 0 | Modal sentences are excluded from relation evidence; removing the filter causes no change in these decisions |

## Minimal-set frequency (audit)

| Minimal set | Decisions |
|---|---:|
| grammar + provenance | 27 |
| provenance + relation | 23 |
| polarity + provenance + relation | 14 |
| polarity + provenance + relation + scope + time | 4 |

## By stratum (first minimal set)

| Stratum | Minimal set |
|---|---|
| F1, F2, F3, F4 | grammar + provenance |
| F5 | provenance + relation (6); polarity + provenance + relation (3) |
| F12 | provenance + relation |
| F10 | provenance + relation (3); polarity + provenance + relation (3) |
| F8 | polarity + provenance + relation |
| F11 | provenance + relation (4); polarity + provenance + relation (2); polarity + provenance + relation + scope + time (4) |

## Reading

- Grammar cases need only grammar and provenance. Relation cases need the relation extractor. Denials additionally need polarity.
- Temporal and scope features are needed only for apparent conflicts (F11) and the temporal strata (F10). They are not needed for any
  other stratum on this instrument.
- Modality never appears in a minimal set on this audit. Removing the modal filter changed no correct committed decision. This does not
  show that modal exclusion is unimportant: the filter's effect is tested directly by defects 8 and 9, and this instrument's committed
  decisions contain few modal sentences alongside their correct evidence.
- The population is small (64 decisions). The minimal-set frequencies describe this instrument only.
