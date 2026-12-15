# GF-05 Authorization and Disclosure Receipts v01

The generation contract separates content, computational and authority identities. A matching payload digest permits byte reuse only; it does not establish applicable dependencies, current permission or evidence validity.

Synthetic controls verified current permission before delivery, refused a revoked permission, and rebound evidence while reusing computation. Three disclosure checks were recorded; the positive control delivered 12 bytes. A historical reader's pin does not bypass present permission.

Limit: current authorization checks are not TOCTOU-linearized against a permission change concurrent with source disclosure. The controls use synthetic records and establish no real archive scope. No unauthorized delivery occurred in the tested controls. Missing authority, stale dependencies, invalid evidence, unknown permission or incompatible generations must refuse.

See the generation authority contract and independent parity receipt for exact fields and test lineage.
