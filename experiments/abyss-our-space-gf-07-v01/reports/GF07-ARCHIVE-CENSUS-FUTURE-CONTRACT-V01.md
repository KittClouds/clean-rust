# GF-07 future archive census contract · V01

This is a read-only admission specification. It does not request or perform archive traversal.

Before a future census, require a separate explicit source grant, named scope, principal, generation and rate/resource ceiling. Record completeness metadata and a bounded snapshot identity before enumerating.

For every authorized view, collect: stable object identity and source provenance; typed directed relation identity/type/endpoints; edge authority and composition policy; visibility and disclosure scope; graph component/cycle/DAG topology; snapshot/generation and mutation history; numerical representation, units, precision and metric/score contract; task/query distribution and exact required outputs; witnesses/evidence obligations; mutation frequency and permitted edit vocabulary; retention/reader lifetime; bytes, build/acquisition/verification/evidence costs; and explicit coverage gaps/refusals.

Use separate values for `ABSENT_IN_COMPLETE_VIEW`, `NOT_OBSERVED`, `NOT_AUTHORIZED`, `UNAVAILABLE`, and `CENSUS_INCOMPLETE`. Never turn missing data into a zero count or negative finding. Cross-check per-view counts against source manifests and independently recomputed identity/hash samples. Do not combine generations or infer entailment from connectivity.

GF07 has no access to protected real populations and established no complete archive census. Any real-data execution, semantic encoder call, holdout access, production integration or numerical qualification requires separate authorization.
