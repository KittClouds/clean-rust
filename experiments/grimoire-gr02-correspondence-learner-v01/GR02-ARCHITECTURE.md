# GR-02 · Architecture (A0, V01)

- **Authorization:** `OWNER_GO__GRIMOIRE__GR02__CORRESPONDENCE_LEARNER`
- **Campaign:** `grimoire-gr02-correspondence-learner-v01`
- **Status:** design only. No GR-02 code exists and nothing has been executed.
- **Companion contracts:** acquisition calculus, observation contract, lexical publication contract, experimental contract.

## 1. Entry boundary: not met

| Required record (directive section 4) | State on 2026-12-08 |
|---|---|
| Qualified GR-00 source identity | None. `GR00_SISA_K0_HOLD`, waiting for reference revision R3. |
| Qualified GR-01 source identity | None. GR-01 has A0 design only. |
| Instruction inventory, validation interface, canonical identity, authority boundary, limits | Known from GR-00 source and the GR-01 A0 contracts; pinned at qualification. |
| Construction registry identity, envelope schema, capture and binding contracts | Design only (`grimoire.gr01.envelope.v1`). |

A1 and later may not start.

## 2. One gap found in the GR-01 design

GR-02 begins where a construction matches but its predicate word has no meaning yet. The GR-01 A0 contracts cannot express that. A pattern slot matches an occurrence that "offers a candidate of that category", so a word with an empty predicate list offers nothing, no construction matches, and the outcome is `UNKNOWN_CONSTRUCTION`. The envelope text says an empty list means "recognised but unresolved", but nothing records *what kind* of word it is.

**Proposed amendment to GR-01 (not applied):** each content occurrence carries `category` (`predicate`, `entity`, `concept`, `literal`), independent of its candidate lists. Slots match on `category`; an empty candidate list then yields `UNRESOLVED_REFERENCE`, which is the acquisition request. GR-01 A1 has not started, so nothing built is affected. The change needs the owner's approval because GR-02 may not expand GR-01 on its own.

The recognition of "this unknown word behaves like a predicate" is supplied knowledge. GR-02 gets no credit for it.

## 3. Pipeline

```text
envelope with unresolved predicate anchor
  -> GR-01 transducer: UNRESOLVED_REFERENCE   (acquisition request)
  -> hypothesis generation   H0 from the K0 snapshot and role map
  -> for each observation, for each h in H:
         substitute h as the anchor's only candidate
         GR-01 transduce -> program;  K0 evaluate in the observation's world
  -> filter H, record eliminations
  -> qualification on held-out observations
  -> publication: new correspondence generation
  -> adapter fills the anchor's candidate list from that generation
  -> unmodified GR-01 transducer
```

Hypotheses are evaluated one at a time. GR-01 allows 8 reference candidates per occurrence and H0 has up to 16, so they are never placed together in one envelope.

## 4. Dependencies and authority

- One crate, `grimoire-correspondence`; dependencies `grimoire-k0`, `grimoire-construction`, `serde`, `serde_json`; `#![forbid(unsafe_code)]`.
- The learner takes `&Registry`, `&Store` and the construction snapshot. It never holds a mutable store or a `TrustedHarness`. Worlds are built by the oracle in the test harness. A source check enforces this, since `TrustedHarness::acquire` is public.
- Publication changes only the correspondence registry, owned by GR-02.
- The learner's entry point accepts no gold data of any kind.

## 5. The adapter

`enrich(envelope, correspondence_generation) -> envelope`: for each predicate occurrence with no candidates, if the generation maps its lexical identity, add that predicate and record `provenance: correspondence:<id>`. Nothing else changes. It reads only the published registry.
