# TR01-R01-REAL-HIERARCHY-EVALUATION-V01

**Admitted real hierarchies: markdown heading trees**

Campaign `thist-tr01-gf-02-growing-trees-v01` · authority **proposed** · qualification **HOLD** · AI-only, not independently reviewed.

Authority: document → section nesting from ATX heading levels in byte order, and each span's recorded `section_id`. No similarity-derived edges. All 4,200 span-level parent links recorded by the H0-SCALE exporter agree with this tree. **The single root joining documents is synthetic** and is not authoritative.

| corpus | nodes | documents | sections | spans | max depth | root degree | max degree below root |
|---|---|---|---|---|---|---|---|
| h0 | 951 | 79 | 364 | 507 | 5 | 79 | 15 |
| h0scale | 8488 | 469 | 2978 | 5040 | 6 | 469 | 90 |

## One joined tree

| corpus | dim | τ | certified | min ρ | distortion | neighbour MAP | radius bound |
|---|---|---|---|---|---|---|---|
| h0 | 2 | 2 |  | 0.00576 | 173.5 | 0.479 | 10 |
| h0 | 2 | 4 |  | 0.235 | 4.254 | 0.933 | 20 |
| h0 | 2 | 3.791 | yes | 0.209 | 4.774 | 0.933 | 19 |
| h0 | 4 | 2 |  | 0.504 | 1.985 | 1 | 10 |
| h0 | 4 | 4 |  | 0.721 | 1.386 | 1 | 20 |
| h0 | 4 | 1.614 | yes | 0.328 | 3.045 | 0.929 | 8.07 |
| h0 | 8 | 2 |  | 0.684 | 1.462 | 1 | 10 |
| h0 | 8 | 4 |  | 0.844 | 1.185 | 1 | 20 |
| h0 | 8 | 1.331 | yes | 0.503 | 1.987 | 1 | 6.66 |
| h0 | 16 | 2 |  | 0.736 | 1.36 | 1 | 10 |
| h0 | 16 | 4 |  | 0.875 | 1.143 | 1 | 20 |
| h0 | 16 | 1.248 | yes | 0.577 | 1.734 | 1 | 6.24 |
| h0scale | 2 | 2 |  | 0.000315 | 3179 | 0.121 | 12 |
| h0scale | 2 | 4 |  | 0.0159 | 62.81 | 0.934 | 24 |
| h0scale | 2 | 5.571 | yes | 0.0173 | 57.92 | 0.941 | 33.4 |
| h0scale | 8 | 2 |  | 0.582 | 1.718 | 1 | 12 |
| h0scale | 8 | 4 |  | 0.775 | 1.29 | 1 | 24 |
| h0scale | 8 | 1.673 | yes | 0.502 | 1.993 | 1 | 10 |
| h0scale | 16 | 2 |  | 0.698 | 1.433 | 1 | 12 |
| h0scale | 16 | 4 |  | 0.847 | 1.181 | 1 | 24 |
| h0scale | 16 | 1.356 | yes | 0.566 | 1.767 | 1 | 8.14 |

The synthetic root has degree 469: the plane holds it poorly, and 8 or 16 dimensions hold it well.

## One frame per document (cross-document distance refused)

| corpus | dim | τ | frames | worst min ρ | median distortion | p99 | max | collisions | mean MAP |
|---|---|---|---|---|---|---|---|---|---|
| h0 | 2 | 2 | 79 | 0.0542 | 1.47 | 18.5 | 18.5 | 0 | 0.9692 |
| h0 | 2 | 4 | 79 | 0.414 | 1.18 | 2.41 | 2.41 | 0 | 1 |
| h0 | 8 | 1.5 | 79 | 0.599 | 1.18 | 1.67 | 1.67 | 0 | 1 |
| h0 | 8 | 2 | 79 | 0.719 | 1.14 | 1.39 | 1.39 | 0 | 1 |
| h0 | 8 | 4 | 79 | 0.878 | 1.07 | 1.14 | 1.14 | 0 | 1 |
| h0scale | 2 | 2 | 469 | 0.00415 | 1.72 | 241 | 241 | 0 | 0.9294 |
| h0scale | 2 | 4 | 469 | 0.21 | 1.26 | 2.14 | 4.76 | 0 | 0.9982 |
| h0scale | 8 | 1.5 | 469 | 0.561 | 1.25 | 1.64 | 1.78 | 0 | 1 |
| h0scale | 8 | 2 | 469 | 0.69 | 1.18 | 1.38 | 1.45 | 0 | 1 |
| h0scale | 8 | 4 | 469 | 0.838 | 1.08 | 1.14 | 1.19 | 0 | 1 |

## DAG refusal

The corpus folder's typed graph (25 nodes, 13 edges) is refused as a tree (`MultipleParents("3")`). The declared projection (first parent in id order, treating `source` as parent, which is an assumption) keeps 8 edges and lists the 5 excluded ones: `[['2', '3'], ['3', '8'], ['4', '5'], ['9', '3'], ['9', '8']]`. It demonstrates the control; it is not an admitted hierarchy.

## Not measured

Manuscript chapters, experiment lineage and taxonomies were not evaluated.
