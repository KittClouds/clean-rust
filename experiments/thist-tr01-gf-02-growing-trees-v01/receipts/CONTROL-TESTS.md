# Control tests

`cargo test --release --offline --test controls` on the recorded source.

```
running 9 tests
test builders_refuse_incompatible_dimensions_and_scales ... ok
test dag_projection_reports_every_excluded_edge ... ok
test malformed_trees_are_refused ... ok
test hybrid_refuses_missing_or_incompatible_structure_and_keeps_semantic_parity ... ok
test geometry_is_invariant_to_identifiers_and_input_order ... ok
test local_frames_agree_with_global_coordinates_when_shallow ... ok
test path_incidence_squared_euclidean_equals_tree_distance ... ok
test certificate_implies_no_collision_and_bounded_contraction ... ok
test edges_have_exact_length_and_siblings_obey_the_closed_form ... ok
test result: ok. 9 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.01s
```
