# DE01 population freeze design · V01

Freeze before candidate policies are implemented or selected:

- Numeric source populations: roles `DEV=128`, `SELECT=1,024`, `SCALE-4096=4,096`, `STRESS=16,384`; dimension 32; eight query directions; seven prespecified families (isotropic, lowrank, shifted-energy, shared-center, ties/duplicates, zero-query, heterogeneous-residual). Seeds are fixed by `freeze_de01_populations.py`.
- Every numeric population includes stable candidate IDs, typed directed root-to-candidate edges for three consumers plus an unrelated decoy root, and exact integer coordinates/queries in a versioned binary fixture. Frozen task contract uses exact integer dot products, score descending then ID ascending, `k=4`, exact score and authorized witness delivery.
- Query controls cover one-shot, repeated identical, nearby, and widely varying directions. Mutation controls use complete changed-ID sets and new generation identities; no mutation is inferred from missing deltas.
- Small finite-world reference fixtures freeze XOR complementarity, addressing, redundant/complementary probes, setup groups, impossible distinctions, misleading greedy gains, and transcript authority cases. They are stored separately from policy inputs; policies see only the runtime observation interface.
- Small atlas, cooperative interval, mutation, and finite-field construction controls are frozen separately. Exact oracle outputs are not written into SELECT/STRESS policy input fixtures.
- `DEV` may be used for policy development. `SELECT`, `SCALE-4096`, and `STRESS` policies are frozen before their evaluation. All populations are synthetic; no sealed holdout or real archive is involved.

If any fixture fails its parser, arithmetic, identity, or authority contract, the affected arm refuses. Population hashes and generator hash are recorded in `DE01-POPULATION-MANIFEST-V01.json`.
