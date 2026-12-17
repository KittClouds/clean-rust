# GF-03 geometric contract · v01

## Identity and generations

Every result is bound to a frozen population manifest, fixture identity, metric label and immutable representation generation. A mutation creates a new generation. Query preparation, candidate bounds, refinements and delivered witnesses must all name the same generation.

Object identity is the fixture's dense integer ID. Candidate membership and the path domain are independent declarations: an external query may be ranked against candidates in a declared pool, but it cannot add paths or edges to the metric's source domain.

## Distance scope

A distance contract declares units, geometry, scale/curvature, arithmetic, population and operation. Euclidean, spherical, hyperbolic, weighted-graph path distance and arbitrary typed reachability remain distinct contracts. No cross-contract comparison is inferred from a shared numeric value.

The checked matrix validator enforces zero diagonal within tolerance, nonnegative entries, symmetry and triangle inequality. It does not enforce positive separation for distinct identities; absent a separate separation check the verified property is a pseudometric. A strict metric claim additionally requires d(i,j)>0 for distinct IDs.

Missing graph edges mean unknown direct constraints. A disconnected graph has no inferred infinite distance. The sparse positive-weight upper-constraint closure is a shortest-path upper envelope; a lower bound above that envelope is rejected with a concrete path witness. A selected finite cross-component completion is a mathematical metric completion, not a graph path, entailment or evidence edge.

## Certified ranking

Landmark distances are encoded as outward intervals. Bounds are conservative and only apply to the declared metric generation. Top-k acquisition retains every candidate whose lower bound can tie or beat the current kth exact distance, then exactly refines the ambiguous set. A returned order is exact under the declared arithmetic and tie rule; ties do not authorize dropping candidates.

This atlas measures exact decisions and witness delivery on the full declared candidate pool. It does not certify an omitted or inaccessible candidate block. Candidate restriction is not permission to traverse a different path domain.

## Structural cooperation and atlas rules

Structural filters may restrict candidates only under a separately declared policy. Structural reachability, evidence, entailment and metric proximity are not interchangeable. Typed directed composition remains explicit; unrestricted connectivity is not an authorized relation rule.

Bounds may be intersected only when both certify the same distance function, units, source snapshot and generation. A separator formula is valid only when its interface and local distances are certified for the same global path metric. Chart agreement on overlaps does not prevent a shorter global route; every claimed isometric chart system must check for shortcuts.

## Resource and admission contract

The current loader rejects empty inputs, malformed records, inputs above 64 MiB and populations above 128 objects before allocating population-sized arrays. Dense matrices are capped at 256 MiB; at the admitted maximum n=128, an f64 matrix is 131,072 bytes. The process guard is 256 MiB working set. These ceilings limit the tested build; they are not a production admission or performance guarantee.

No semantic encoder, sealed holdout, production integration, or GF-04 operation is admitted by this contract. Scientific qualification remains HOLD.