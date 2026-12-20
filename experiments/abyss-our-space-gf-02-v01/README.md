# ABYSS · Our Space · Greenfield I

This isolated workspace covers GF-00 and GF-01 only. It contains geometry-neutral contracts, transparent exact reference algorithms, and small deterministic synthetic populations. It does not contain candidate numerical bodies or production integration.

## Run

From this directory, run `./scripts/run-gf01.ps1`. The script keeps Cargo's build output on `D:\abyss-our-space-gf-01-target`, runs the locked offline workspace checks, emits the deterministic receipts, and cross-checks the exact dyadic controls with Python's standard-library `fractions` module.

The local `G:` build volume was full at preflight and is assigned to a separate experiment. This campaign leaves it untouched. No external Rust dependencies or semantic encoder calls are required.

The runner accepts `census`, `fixtures`, `verify`, `exact`, or `all <result-directory>`. `all` writes the frozen synthetic fixture bundle and the GF-00/GF-01 result files.

## Scope and status

GF-01 references can be qualified on the checked-in synthetic fixtures. GF-00 remains a bounded synthetic census: ORRÆNIX's accessible Library listing and research-graph projection do not expose a complete ABYSS source population. Missing archive data is recorded as unavailable, not zero. Scientific qualification remains on HOLD until scientists review the source-bound requirements and population limits.
