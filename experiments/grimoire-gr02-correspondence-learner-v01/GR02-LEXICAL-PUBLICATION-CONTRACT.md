# GR-02 · Lexical publication contract (A0, V01)

## 1. Qualification

Eligible only when the outcome is `IDENTIFIED`. Qualification then requires all of:

- no quarantined observation and no unresolved prediction anywhere in the trial;
- a qualification set fixed before learning, using worlds and entity pairs absent from acquisition;
- at least 4 qualification observations, every one matched by the survivor;
- among them at least one where the survivor predicts `SUPPORTED` and at least one `REFUTED`, so that agreement is not only on absence of evidence. If the fixed set cannot meet this, the result is `QUALIFICATION_INSUFFICIENT`, not a pass;
- a valid construction interface and predicate signature in the current generation;
- provenance for every observation used.

A failed or insufficient qualification is kept. Its observations are not reused for learning.

Qualification can only falsify. A meaning outside `H0` that agrees with the survivor on every acquisition and qualification world will be published. The experiment measures how often.

## 2. Publication

Requires an explicit harness-issued authorization value; the learner cannot construct it. Record:

```text
lexical_identity, correspondence_id, predicate_id@version, interface, role map,
acquisition_record digest, qualification_receipt digest,
parent_generation, published_generation
```

- Generations are immutable; earlier ones remain loadable for replay.
- Publishing a lexical identity that already maps in the parent generation is rejected (`ALREADY_MAPPED`). Revision of meaning belongs to a later camp.
- Rejection changes nothing; the generation counter does not advance.
- Publication admits no evidence and edits no predicate, construction, instruction or engine source.
