# INFORMATION ACCESS MATRIX · `SBP-01`

Explicit boundary separating hidden simulator state, ordinary public observation coordinates, structured comparators, and diagnostic-only oracles.

| Arm Class | Noisy ID / Role Signatures | Polarity & Relation Feats | Source ID & Timestamp | Exact Clean Public Key | Hidden World ID / Relevance / Supersession / Future State | Allowed Disposition |
|---|---|---|---|---|---|---|
| **Ordinary Mechanism / Learned Candidate** | YES | YES | When public (`None` if omitted) | NO | NO | Candidate capability claims allowed (`proposed`) |
| **Exact Public-Key Dictionary (`C2` Comparator)** | YES | YES | When public | YES (labeled `structured_key_comparator`) | NO | Exact deterministic baseline (explicitly separated) |
| **Frozen-Weight State-Only Control (`D4`)** | YES | YES | When public | NO | NO | Controls state evolution without parameter plasticity |
| **Oracle-Addressed / Oracle-Gated (`*oracle_diagnostic`)** | YES | YES | When public | YES | YES (hidden address or relevance mask) | **Diagnostic upper bound ONLY**; never attributed as learned capability |
