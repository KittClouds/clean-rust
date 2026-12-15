# Greenfield Observer Interface · GF0-A

**Status:** frozen for GF0-A synthetic composition only  
**Campaign:** ff-ub-greenfield-00-v01

## Rust interface

The implementation exposes:

- CandidateId(u32): identity of one premise occurrence in the current request/menu.
- CandidateMenu<'a>: validated borrowed slice of unique candidate identities. Construction performs no heap allocation.
- ObserverAction: Select(CandidateId), Stop, or Unavailable.
- TerminalEvidence: Unobserved, GoalReached, NoApplicableContinuation, or Unavailable.
- LegacyAction: Continue(CandidateId) or Stop.
- TypedAction: Continue(CandidateId), Complete, Blocked(reason), or Unknown(reason).
- InputError: duplicate menu identity or selected identity outside the menu.

Composition functions accept a CandidateMenu and typed observer actions. The typed function also accepts TerminalEvidence. No interface accepts a score, label, correctness bit, family name, model representation, or oracle field.

## Identity and validation

Candidate IDs must identify premise occurrences, not merely equal premise text. The same exact candidate ID must be used by Q and N for agreement. Menu identity is validated once at construction; observer outputs are checked against the menu on each call. Empty menus are valid, but no SELECT action can refer to one.

STOP is represented as an enum variant, not a numeric or string sentinel. This prevents accidental collision with candidate IDs and preserves order-independent action identity.

## Runtime and allocation

The API uses borrowed slices and fixed-size enums. Menu validation is allocation-free. Observer composition performs only bounded enum matching and a menu membership scan; it performs no model calls, I/O, locks, heap allocation, or dynamic dispatch. The GF0-A synthetic test harness may allocate test vectors; those allocations are outside the composition hot path.

## Compatibility boundary

GF-C0-Legacy converts all non-conjunctive well-formed outcomes to STOP for the historical binary interface. GF-C0-Typed keeps disagreement, missing observations, external terminal evidence, and established goal completion distinguishable. No adapter to a deployed or canonical executor is implemented or authorized in GF0-A.
