# LA-02 · Identity, Alias Diversity & Structural Containment Report

## Structural Complementary Coverage Across Sources
- **Typing + Identity (`Re-DocRED` + `DA-REG`):** Only `Re-DocRED` (fresh: `2,382` typed `K=4` occs in `DA-FRESH`, `7,785` in `DA-ACQ`) and `DA-REG` (`15,478` typed in-ontology occs across `GUM` + `LitBank`) supply simultaneous `K=4` (`PERSON/ORG/PLACE`) typing AND gold `IDENTITY` clusters.
- **Full-Article Geometry + Nesting + OOO (`CRAFT` + `DA-REG`):**
  - `DA-FRESH::CRAFT` supplies `8,896` nested mentions, `185` entity-in-entity containment pairs, `599` `APPOSITION` edges, and `13,346` domain biological entity mentions (`ENTITY_OUT_OF_ONTOLOGY`, `type_sup = false`).
  - `DA-FRESH::Re-DocRED` has only `7` nested mentions (`5` entity-in-entity pairs) because DocRED annotators rarely nest shorter `vertexSet` mentions inside longer ones — a real source property recorded transparently rather than synthesized.
  - `DA-REG` (`GUM` + `LitBank`) remains the primary **general-domain** regression source combining `K=4` named entities, `10,361` entity-in-entity nesting pairs, `1,037` `APPOSITION`, `466` `COPULAR`, and `4,843` `BRIDGING` edges.
