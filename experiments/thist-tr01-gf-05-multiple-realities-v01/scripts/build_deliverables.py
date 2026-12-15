"""Generate the reports from the result files and re-evaluate every claim against them.

usage: python -I -B scripts/build_deliverables.py <campaign-root>
"""
import json
import sys
from pathlib import Path

ROOT = Path(sys.argv[1]).resolve()
RES, OUT = ROOT / "results", ROOT / "deliverables"


def load(name):
    return json.loads((RES / name).read_text(encoding="utf-8"))


A, B, C, D, E = (load(f"r04{x}.json") for x in "abcde")
REAL, REF, FRESH, DIAG = load("real.json"), load("reference-independent.json"), load("fresh-lock.json"), load("diag-reflections.json")


def table(headers, rows):
    out = ["| " + " | ".join(headers) + " |", "|" + "|".join("---" for _ in headers) + "|"]
    out += ["| " + " | ".join(str(c) for c in r) + " |" for r in rows]
    return "\n".join(out)


def sci(v):
    return "-" if v is None else f"{v:.1e}"


def pct(v):
    return f"{100 * v:.1f}%"


def doc(name, title, sources, body):
    OUT.mkdir(exist_ok=True)
    head = (f"# {title}\n\nCampaign `thist-tr01-gf-05-multiple-realities-v01` · exploratory research · authority: proposed · "
            f"qualification: HOLD · review: AI only\n\nEvidence: {sources}. Regenerate with `scripts/build_deliverables.py`.\n\n")
    (OUT / name).write_text(head + body.strip() + "\n", encoding="utf-8", newline="\n")


def cover(rep, kind):
    return next(c for c in rep["covers"] if c["cover"] == kind)


def reps(n):
    return [r for r in B["representations"] if r["n"] == n]


# ---------------------------------------------------------------- membership
m, h = A["membership_atlas"], A["historical_forest"]
doc("TR01-R04-MEMBERSHIP-AND-IDENTITY-V01.md", "R04-A · One identity, several realities", "`results/r04a.json`, `tests/controls.rs` c19-c21", f"""
## What the historical forest does

Source: the `lorentz_tree` module at `aeb190211a56f5e214672e559cd3f679ba56d631`, compiled unchanged under `native/src/legacy/`.

{table(["observed behaviour", "value"], [
    ["second parent for one identity inside one tree", h["second_parent_in_same_tree"]],
    ["membership of one identity in a second tree", h["membership_in_second_tree_accepted"]],
    ["occurrences of an identity per tree", h["occurrences_per_identity_per_tree"]],
    ["moving a point is seen by every tree that holds the identity", h["relocation_is_seen_by_every_tree"]],
    ["writing the public node map can create a cycle", h["direct_map_write_creates_cycle_detected_only_on_traversal"]],
])}

The forest already separates trees. It cannot give one identity two parents in one reality, two positions in two realities, or two occurrences in one.

## The atlas built here (`native/src/membership.rs`)

Separate objects: identity (a number), semantic anchor (shared, never copied), reality (relation contract, frame, structural revision, metric revision), occurrence, declared non-membership, coordinate, and the transitions that claim frames are equivalent.

{table(["required behaviour", "result"], [
    ["membership states for six identities", ", ".join(m["membership_states_for_identities_0_to_5"])],
    ["one identity with two occurrences, one of them with two parents", m["one_identity_two_occurrences_one_with_two_parents"]],
    ["relocation leaves the structure untouched", m["structure_untouched_by_relocation"]],
    ["a commit leaves other realities untouched", m["other_reality_untouched_by_commit"]],
    ["an earlier reader keeps its generation", m["earlier_reader_keeps_old_generation"]],
    ["failed validation publishes nothing", m["failed_validation_publishes_nothing"]],
    ["stale transaction", m["stale_transaction"]],
    ["retiring an occurrence that has successors", m["retire_with_successors"]],
    ["retired numbers are reused", not m["retired_number_not_reused"]],
])}

Absence has four different meanings here and they are never merged: unknown, explicit non-member, inapplicable, and member whose coordinate was not acquired.
A change of relation contract advances the structural revision, so observations made under the old meaning are stale.
A commit that leaves the transitions path-dependent is refused (control c21).

## Cost and its limit

{table(["occurrences", "membership payload bytes", "bytes if each membership copied a 1024-d f32 anchor", "relocation commit µs", "structural commit µs"],
    [[s["occurrences"], s["membership_payload_bytes"], s["bytes_if_each_membership_copied_a_1024d_f32_anchor"],
      s["relocation_commit_us_median"], s["structural_commit_us_median"]] for s in A["scale"]])}

Coordinates are copied one chunk of 1024 at a time. **A structural edit still copies the whole reality's structure**, so its cost grows with size.
A persistent adjacency structure would be the next repair; it was not built.
""")

# ---------------------------------------------------------------- DAG order and index atlas
ex = B["exhaustive"]
rows_cover = []
smallest, worst = 0, 0.0
for r in reps(4096):
    mc, ac = cover(r, "minimum"), cover(r, "ancestor")
    rows_cover.append([r["population"], mc["chains"], ac["chains"], f"{ac['cover_ms']:.1f}", f"{mc['cover_ms']:.0f}",
                       r["closure_bytes"], mc["dense_bytes"], mc["dense_bytes_narrow_ranks"], mc["sparse_bytes"], r["intervals"]["bytes"]])
    best = min(r["closure_bytes"], mc["dense_bytes_narrow_ranks"], mc["sparse_bytes"], r["intervals"]["bytes"])
    smallest += r["intervals"]["bytes"] == best
    worst = max(worst, r["intervals"]["bytes"] / best)
partial = {}
for r in B["partial_realizers"]:
    partial.setdefault((r["population"], r["kind"]), {})[r["k"]] = r["negative_queries_rejected"]
ks = sorted({r["k"] for r in B["partial_realizers"]})
doc("TR01-R04-DAG-ORDER-AND-INDEX-ATLAS-V01.md", "R04-B · DAG order, dimension and chain indexes", "`results/r04b.json`", f"""
## Exhaustive check of the dimension recogniser

Every naturally labelled strict order up to eight elements, against an independent bit-matrix search.

{table(["n", "orders", "dim ≤ 2", "dim ≥ 3", "longest obstruction", "disagreements or bad certificates"],
    [[r["n"], r["naturally_labelled_orders"], r["dim_at_most_2"], r["obstructed"], r["longest_witness"],
      r["disagreements_or_bad_certificates"]] for r in ex])}

A positive answer carries two linear extensions whose intersection is the order. A negative answer carries a forcing chain that can be checked without rerunning the search.

## Where dimension two holds

{table(["population", "n", "result", "recognise ms", "witness length"],
    [[r["population"], r["n"], r["result"], f"{r['recognise_ms']:.2f}", r.get("witness_length", "-")] for r in B["recognition"]
     if r["n"] >= 64 or r["population"].startswith("standard_S")])}

So two-dimensional coordinates should be **tried by recognition**, not by search. The inherited studies used a random greedy search with forced reversals and Pass II rejects naive random search as a default. Our simpler version, without forced reversals, does not finish even where two extensions suffice:

{table(["n", "extensions drawn", "extensions that helped", "pairs still unseparated", "extensions the recogniser needs"],
    [[r["n"], r["extensions_drawn"], r["extensions_kept"], r["pairs_left"], r["recogniser_extensions"]] for r in B["greedy_baseline"]])}

## Chain indexes at n = 4096

Threshold table: for each element and chain, the first position reachable. Bytes include the chain id and rank per element.

{table(["population", "minimum chains", "ancestor-greedy chains", "greedy ms", "minimum ms (needs closure)", "packed closure B",
        "dense B (2-byte ranks)", "dense B (narrow ranks)", "sparse B", "interval index B"], rows_cover)}

Readings:

- **"Narrow versus wide" does not decide the representation.** Sparse thresholds and the tree-cover interval index stay far below the closure on very wide tree-like orders, because most entries are unreachable.
- The interval index (Agrawal, Borgida, Jagadish 1989) needs no closure, is the smallest form on {smallest} of {len(rows_cover)} populations and never more than {worst:.1f} times the smallest. It is the baseline a chain method has to beat.
- One-byte rank entries halve the dense table when chains are shorter than 255.
- Greedy ancestor covering needs no closure; its width was up to about 60% above the minimum. Its time grows with edges × width: on the standard example it was far slower than the minimum cover.
- The standard example defeats both threshold forms; only the interval index stays small.

## Partial realizers: a negative filter, not an index

`k` linear extensions can prove "does not reach" and can never prove "reaches". No false rejection occurred at any `k`.

Share of negative queries settled at n = 2048:

{table(["population", "extensions"] + [f"k = {k}" for k in ks],
    [[p, kind] + [pct(v[k]) if k in v else "-" for k in ks] for (p, kind), v in sorted(partial.items())])}

## Chain-tight source maps

Construction after Felsner and co-authors (GD 2026); it is prior work, reimplemented and checked, not new here.

{table(["population", "n", "width", "maps", "source-map errors", "full-realizer errors", "all linear", "bytes", "threshold bytes"],
    [[r["population"], r["n"], r["width"], r["maps"], r["source_map_wrong"], r["full_realizer_wrong"], r["all_linear_extensions"],
      r["atlas_bytes"], r["threshold_bytes"]] for r in B["atlases"]])}

The maps cost the same storage as the thresholds they encode and need the closure to build. **No storage advantage was found.**
""")

# ---------------------------------------------------------------- occurrences and metric contracts
ab = C["absence"]
bounds = C["bounds"]
doc("TR01-R04-OCCURRENCE-AND-METRIC-CONTRACTS-V01.md", "R04-C · Occurrences and what a distance is allowed to mean", "`results/r04b.json` (occurrences), `results/r04c.json`, controls c08-c13", f"""
## Occurrences without unfolding

A serial diamond has 3k+1 identities and 2^k root paths. An occurrence is addressed by (identity, path rank); the path is decoded on demand.

{table(["diamonds", "identities", "paths to the last element", "unfolded occurrences", "implicit bytes", "decode ns", "round-trip failures"],
    [[r["diamonds"], r["identities"], r["paths_to_last"] or "exceeds u128: reported as none", r["eager_unfolded_occurrences"] or "-",
      r["implicit_bytes"], r["decode_ns"] or "-", r["roundtrip_failures"]] for r in B["occurrences"]])}

## A product distance over whatever two items share is not a metric

With factors `A=(0,?,0)`, `B=(0,0,?)`, `C=(?,0,10)`, the shared-factor distances are {C["counterexamples"]["shared_factor_AB_BC_AC"]}: the triangle inequality fails.

{table(["share of factors missing", "ordered triples", "triangle violations"],
    [[pct(r["missing_fraction"]), r["ordered_triples"], r["triangle_violations"]] for r in C["pair_dependent_factors"]])}

## Several occurrences per identity

Closest-pair distance on `{{0}}`, `{{1, 99}}`, `{{100}}` gives {C["counterexamples"]["closest_AB_BC_AC"]}; Hausdorff gives {C["counterexamples"]["hausdorff_AB_BC_AC"]}.
On {C["occurrence_sets"]["ordered_triples"]:,} random triples closest-pair broke the triangle inequality {C["occurrence_sets"]["closest_violations"]:,} times and Hausdorff {C["occurrence_sets"]["hausdorff_violations"]} times.
Hausdorff is a metric on **sets of positions**, not on identities: two identities with the same positions are at distance {C["counterexamples"]["distinct_identities_same_occurrences_hausdorff"]:g}.

## Absence

Truncating every factor at λ and giving an absent factor distance λ keeps the triangle inequality but changes distances between present items.
The anchored extension, distance λ + d(x, origin) to "absent", keeps it and changes none.

{table(["extension", "λ", "present pairs", "present pairs altered", "triangle violations"],
    [[r["extension"], r["lambda"], r["present_pairs"], r["present_pairs_altered"], r["triangle_violations"]] for r in ab])}

The admissible one-point values are exactly those with `|f(x) − f(y)| ≤ d(x,y) ≤ f(x) + f(y)` (Katětov);
the condition agreed with a direct triangle check in all {C["one_point_extensions"]["cases"]:,} random cases.

The implementation returns different results, never a number that hides the difference: exact, bounded, conditional lower bound, or outside the contract.
An inapplicable factor is outside the contract; unknown and stale factors are never silently treated as absent.

## Bounds for factors not yet acquired

{bounds["items"]} items, {bounds["factors"]} factors, {bounds["queries"]} nearest-neighbour queries.

{table(["sketch values per factor", "share of factors acquired", "unsound bounds", "nearest-neighbour errors"],
    [[r["sketch_values_per_factor"], pct(r["factor_acquisitions_fraction"]), r["unsound_bounds"], r["nearest_neighbour_errors"]] for r in bounds["rows"]])}

**Scope:** in two dimensions a sketch of 4 or more values is larger than the point itself. This shows the bounds are sound, and pays off only where a factor is expensive to fetch.

## Different relations do not compose by union

Over {C["cross_reality"]["pairs_of_random_orders"]} pairs of random strict orders the union had a cycle {C["cross_reality"]["union_contains_a_cycle"]} times; the intersection was never anything but a strict order.
""")

# ---------------------------------------------------------------- frames and cycles
cond = {}
for r in D["conditioning"]:
    cond.setdefault((r["noise"], r["landmarks"], r["separation"]), {})[r["method"]] = r
methods = ["naive_linear", "reflections_fp64", "anchored_procrustes", "centroid_procrustes", "refined", "reflections_pivoted"]
nets = D["cycles"]["networks"]
loc = D["localisation"]
inj = [dict(i, frames=n["frames"]) for n in nets for i in n["injected"]]
doc("TR01-R04-FRAMES-AND-CYCLES-V01.md", "R04-D · Frames, landmarks and cycle witnesses", "`results/r04d.json`, `results/r04d.before-pivoted-reflections.json`, `results/diag-reflections.json`, `results/fresh-lock.json`", f"""
## Exact alignment by reflections

See `derivations/DERIVATIONS.md`, result 1. Exact rationals, no square roots.

{table(["m", "landmark rank", "trials", "failures", "max reflections", "unresolved dimension", "proper solutions", "mean µs"],
    [[r["m"], r["rank"], r["trials"], r["failures"], r["max_reflections"], r["unresolved_dimension"], r["proper_solutions"], f"{r['mean_us']:.0f}"] for r in D["exact"]["rows"]])}

Refused: a moved landmark (`{D["exact"]["moved_landmark"]}`), swapped correspondence, a point off the hyperboloid.
**Not detectable:** a wrong correspondence that respects the landmarks' own symmetry is accepted (`{D["exact"]["symmetric_wrong_correspondence_accepted"]}`).
The landmarks cannot tell it apart; only other evidence can.

## Noisy data in H³ with FP64

Median relative matrix error against the true isometry.

{table(["noise", "landmarks", "separation"] + methods,
    [[sci(k[0]), k[1], sci(k[2])] + [sci(v[x]["matrix_error_median"]) for x in methods] for k, v in sorted(cond.items())])}

- Centroid Procrustes is preferred. It returns an isometry and its error grows like noise/separation.
- Unconstrained least squares is **not** an isometry. At noise 1e-6 it scales like Procrustes, a few times worse. At noise 1e-12 and small separation it degrades much faster (about 1/separation²), which is what solving the normal equations in floating point would do.
- Held-out error far from the landmarks grows with distance: a transition fitted on a tight cluster is only as good as the region it was observed in.

## A failed first repair

Applying the exact construction directly to noisy data (`reflections_fp64`) failed. A follow-up diagnostic shows when: every difference left after alignment is noise, and reflecting it is arbitrary but still flips the determinant.

{table(["landmarks", "share of trials failed (noise 1e-12, proper true transform)"], [[r["landmarks"], pct(r["share_failed"])] for r in DIAG])}

Odd counts always fail; even counts from four up recover. The repair reflects the worst remaining landmark first and stops at the noise floor (`reflections_pivoted`).
It works but stays behind Procrustes, badly so at the smallest separations.

## Cycle audits

Spanning-forest gauge, then the full matrix residual of every other transition.

{table(["frames", "injected defect", "where", "witnesses", "determinant sees it", "origin point sees it", "full residual sees it", "suspects", "true edge among them"],
    [[i["frames"], i["defect"], i["place"], i["witnesses"], i["seen_by_determinant"], i["seen_by_origin_point"], i["seen_by_full_residual"], i["suspect_edges"], i["true_edge_among_suspects"]] for i in inj])}

A determinant check sees only reflections. Checking one representative point depends on the gauge and can miss a rotation.
A consistent loop of {D["cycles"]["long_loop"]["frames"]} frames audited with no witness in {D["cycles"]["long_loop"]["audit_ms"]:.0f} ms, gauge entries up to {D["cycles"]["long_loop"]["max_gauge_bits"]} bits.

## What a witness can and cannot name

{loc["single_faults"]} single faults on {loc["graphs"]} random networks: the suspect set differed from the faulty edge's series class {loc["suspect_set_differs_from_series_class"]} times
({loc["uniquely_localised"]} were unique; {loc["on_bridges_and_silent"]} of {loc["bridges"]} faults on bridges were silent; two cancelling faults gave {loc["witnesses_for_two_cancelling_faults"]} witnesses).
See derivations, result 2. **A witness never names a single culprit unless the network's cycles do.**

## Disagreement that is not a contradiction

With one shared landmark, many transitions meet each pairwise contract. An arbitrary choice produced {D["not_contradictions"]["single_landmark"]["witnesses_for_arbitrary_choice"]} cycle witness; another admissible choice produced {D["not_contradictions"]["single_landmark"]["witnesses_for_another_admissible_choice"]}.
An underdetermined overlap must be reported as underdetermined. In curved space a loop of translations also rotates:

{table(["triangle leg", "loop rotation angle", "triangle area", "origin displacement"],
    [[r["leg"], f"{r['loop_rotation_angle']:.12f}", f"{r['triangle_area']:.12f}", sci(r["origin_displacement"])] for r in D["not_contradictions"]["holonomy"]])}
""")

# ---------------------------------------------------------------- mutation
s = E["single_edge"]
doc("TR01-R04-MUTATION-AND-REVISION-V01.md", "R04-E · Mutation, revision safety and lifecycle cost", "`results/r04e.json`, controls c22-c23", f"""
## One edge at a time

{s["trials"]} random 64-node DAGs. Insertion `u → v` adds exactly `Pred*(u) × Succ*(v)`: {s["delta_formula_mismatches"]} mismatches over {s["new_relations"]} new relations.
{s["insertions_invalidating_the_old_extension"]} insertions invalidated the linear extension used as a negative filter; keeping it would have produced {s["stale_false_negatives_if_kept"]} false "does not reach".
Deletions left {s["stale_positives_after_deletions"]} cached "reaches" wrong.

## When a cached observation may still be used

{table(["history", "rule", "served from cache", "wrong answers served"],
    [[r["history"], r["rule"], pct(r["served_from_cache"]), r["wrong_answers_served"]] for r in E["guard_rules"]])}

A cached "yes" survives insertions and a cached "no" survives deletions. Stamping each source with the last insertion and the last deletion that could affect it
serves the most answers and served no wrong one. A single global revision is safe and nearly useless.

## Maintaining chain thresholds incrementally

{table(["population", "n", "mutations", "wrong answers", "invalid covers", "rows written per mutation", "chains: start", "after maintenance", "fresh cover"],
    [[r["population"], r["n"], r["mutations"], r["wrong_answers"], r["invalid_covers"], f"{r['rows_written_per_mutation']:.0f}", r["initial_chains"],
      r["growth"][-1]["maintained_chains"], r["growth"][-1]["fresh_chains"]] for r in E["live_chains"]])}

Incremental chain indexes are prior work (Pass II cites one from SEA 2025); this is a simple version without chain merging and was not compared with it.
It stays exact. It does **not** stay small: a deletion splits a chain and nothing merges chains back, so width drifts to several times a fresh cover. Periodic re-covering is required.

## Lifecycle cost

Same mutation sequence for every strategy; microseconds per mutation. "Queries to repay" is how many queries per mutation make maintenance cheaper than traversing every time.

{table(["population", "n", "incremental chains", "incremental closure", "rebuild chains", "rebuild intervals", "traversal µs/query", "queries to repay (chains / closure)"],
    [[r["population"], r["n"], f"{r['mutation_us']['incremental_chains']:.0f}", f"{r['mutation_us']['incremental_closure']:.0f}",
      f"{r['mutation_us']['rebuild_chains']:.0f}", f"{r['mutation_us']['rebuild_intervals']:.0f}", f"{r['traversal_us']:.1f}",
      f"{r['queries_per_mutation_to_repay']['incremental_chains']:.0f} / {r['queries_per_mutation_to_repay']['incremental_closure']:.0f}"] for r in E["lifecycle"]])}

At these sizes **maintaining the plain closure is usually as fast as or faster than maintaining chains**. Chains win where the order is narrow and large, mainly on memory.
Timings are single runs on a shared workstation.
""")

# ---------------------------------------------------------------- real evidence
L_, K, Dp, Co = REAL["lineage"], REAL["containment"], REAL["dependency"], REAL["dependency_core"]
ix = K["analysis"]["interval_index"]


def small_row(name, g):
    a = g["analysis"]
    return [name, g["shape"]["nodes"], g["shape"]["edges"], g["shape"]["nodes_with_several_parents"], a["relations"], a["width"], a["dimension"]["result"],
            a["bytes"]["closure"], a["bytes"]["thresholds_dense"], a["bytes"]["thresholds_sparse"], a["bytes"]["intervals"], a["wrong_answers"]]


unresolved = Dp["unresolved_path_dependencies"]
doc("TR01-R04-REAL-STRUCTURAL-EVIDENCE-V01.md", "R04 · Real recorded relations of this repository", "`results/real.json`, `scripts/export_real.py`, `results/reference-independent.json`", f"""
Exported read-only from commit `{REAL["commit"]}`: ids and edges only, no names, messages or addresses. These are three recorded relations, not a sample of anything.

{table(["relation", "nodes", "edges", "several parents", "reachability pairs", "width", "dimension", "closure B", "dense B", "sparse B", "intervals B", "wrong"],
    [small_row("commit lineage", L_), small_row("crate path dependency, all", Dp), small_row("crate path dependency, without experiments/", Co)])}

- Lineage is nearly a chain (one merge): width 1, dimension 2.
- Both dependency graphs have **dimension at least 3**, each with a verified witness. Two-coordinate order embeddings cannot represent them exactly.
- The dependency export could not resolve {unresolved["no_package_at_target"]} path entries with no tracked package at the target, {unresolved["absolute_path"]} absolute paths and {unresolved["outside_repository"]} paths outside the repository. The graph is what the tracked manifests support, no more.

## Git object containment

{K["shape"]["nodes"]:,} distinct objects, {K["shape"]["edges"]:,} edges, {K["shape"]["nodes_with_several_parents"]:,} objects under several directories (at most {K["shape"]["max_parents"]}).
Packed closure would be {K["shape"]["closure_bytes_packed"]:,} bytes; the interval index is {ix["bytes"]:,} bytes, built in {ix["build_ms"]:.0f} ms,
{K["analysis"]["wrong_answers"]} wrong answers on {K["analysis"]["sampled_pairs"]:,} sampled pairs (checked by traversal, not exhaustively).
Path counting gives {int(K["analysis"]["occurrences_by_path_count"]):,} occurrences; with the {K["analysis"]["shadowed_paths"]} paths folded because one directory lists the same object twice
this equals the {K["analysis"]["tracked_entries_plus_root"]:,} tracked entries plus the root (reconciles: {K["analysis"]["occurrences_reconcile"]}).

This is the campaign's clearest real case of one identity with many occurrences.

## Two relations over the same crates

{table(["population", "directory-contains pairs", "depends pairs", "in both, same direction", "in both, opposite direction", "union acyclic"],
    [[n, r["directory_contains_pairs"], r["depends_reachability_pairs"], r["pairs_in_both_same_direction"], r["pairs_in_both_opposite_direction"], r["union_is_acyclic"]]
     for n, r in (("all crates", REAL["cross_reality_on_crates"]), ("without experiments/", REAL["cross_reality_on_core_crates"]))])}

Both relations are acyclic alone and their union is not. Storing them as one "parent" relation would have manufactured cycles from real data.

## Not done

Research lineage, artifact derivation and computational inheritance from the Library were not used: no admitted, complete edge export was available to this campaign. No relationship was invented to stand in for them.

## Independent check

Plain Python, different algorithms where available: {REF["orders_checked"]} orders for dimension ({REF["dimension_disagreements"]} disagreements),
{REF["transitions_checked"]} transition matrices against the definition with exact fractions ({REF["transition_failures"]} failures), and width, pair counts and cross-relation counts on the real graphs (all agree: {REF["all_agree"]}).
It is still the same author and the same session: not an independent review.
""")

# ---------------------------------------------------------------- claims
recog = {(r["population"], r["n"]): r for r in B["recognition"]}


def all_reps(f):
    return all(f(r, c) for r in B["representations"] for c in r["covers"])


claims = [
    ("C01", "dimension recogniser agrees with brute force on every naturally labelled order up to n = 8", "r04b.json",
     all(r["disagreements_or_bad_certificates"] == 0 for r in ex) and ex[-1]["n"] == 8),
    ("C02", "every planted two-dimensional order is recovered with no realizer error", "r04b.json",
     all(r["result"] == "dim <= 2" and r.get("realizer_errors") == 0 for r in B["recognition"] if r["population"] == "planted_dim2")),
    ("C03", "standard examples from n = 3 are obstructed with a verified witness", "r04b.json",
     all(r["result"] == "dim >= 3" and r["witness_verified"] for (p, _), r in recog.items() if p.startswith("standard_S") and p != "standard_S2")),
    ("C04", "every representation answers without error", "r04b.json",
     all_reps(lambda r, c: c["dense_wrong"] == 0 and c["sparse_wrong"] == 0) and all(r["intervals"]["wrong"] == 0 for r in B["representations"])),
    ("C05", "sparse thresholds are below a tenth of the packed closure on the very wide random tree at 4096", "r04b.json",
     any(r["population"] == "random_tree" and cover(r, "minimum")["sparse_bytes"] * 10 < r["closure_bytes"] for r in reps(4096))),
    ("C06", "partial realizers never reject a true relation", "r04b.json", all(r["false_rejections"] == 0 for r in B["partial_realizers"])),
    ("C07", "chain-tight maps are exact and give no storage advantage (within 2 bytes per element)", "r04b.json",
     all(r["source_map_wrong"] == 0 and r["full_realizer_wrong"] == 0 and r["atlas_bytes"] + 2 * r["n"] >= r["threshold_bytes"] for r in B["atlases"])),
    ("C08", "pair-dependent factor distances violate the triangle inequality only when factors are missing", "r04c.json",
     all((r["triangle_violations"] == 0) == (r["missing_fraction"] == 0) for r in C["pair_dependent_factors"])),
    ("C09", "anchored absence alters no present distance and keeps the triangle inequality", "r04c.json",
     all(r["present_pairs_altered"] == 0 and r["triangle_violations"] == 0 for r in ab if r["extension"] == "anchored")),
    ("C10", "bounds for unacquired factors were never unsound and lost no nearest neighbour", "r04c.json",
     all(r["unsound_bounds"] == 0 and r["nearest_neighbour_errors"] == 0 for r in bounds["rows"])),
    ("C11", "exact alignment succeeds at every rank with at most rank reflections", "r04d.json, fresh-lock.json",
     all(r["failures"] == 0 and r["max_reflections"] <= r["rank"] for r in D["exact"]["rows"]) and all(r["failures"] == 0 for r in FRESH["frames"]["exact"])),
    ("C12", "centroid Procrustes is never worse than pivoted reflections on noisy data", "r04d.json",
     all(v["centroid_procrustes"]["matrix_error_median"] <= v["reflections_pivoted"]["matrix_error_median"] for v in cond.values())),
    ("C13", "unpivoted reflections fail for every odd landmark count and recover for even counts from 4", "diag-reflections.json",
     all(r["share_failed"] == (1.0 if r["landmarks"] % 2 else 0.0) for r in DIAG)),
    ("C14", "every injected single cycle defect is seen by the full residual and is among the suspects", "r04d.json",
     all(i["seen_by_full_residual"] and i["true_edge_among_suspects"] for i in inj)),
    ("C15", "single-fault suspects equal the series class in every trial", "r04d.json", loc["suspect_set_differs_from_series_class"] == 0),
    ("C16", "the insertion delta formula has no mismatch", "r04e.json", s["delta_formula_mismatches"] == 0),
    ("C17", "per-source polarity guard serves no wrong answer and at least as many as the other safe rules", "r04e.json",
     all(r["wrong_answers_served"] == 0 for r in E["guard_rules"] if r["rule"] != "no_guard")
     and all(next(r for r in E["guard_rules"] if r["history"] == hist and r["rule"] == "per_source_and_polarity")["served_from_cache"]
             >= max(r["served_from_cache"] for r in E["guard_rules"] if r["history"] == hist and r["rule"] in ("global_revision", "per_source"))
             for hist in {r["history"] for r in E["guard_rules"]})),
    ("C18", "incremental chain thresholds stayed exact and their cover grew beyond a fresh one", "r04e.json",
     all(r["wrong_answers"] == 0 and r["invalid_covers"] == 0 and r["growth"][-1]["maintained_chains"] > r["growth"][-1]["fresh_chains"] for r in E["live_chains"])),
    ("C19", "both real dependency graphs have dimension at least 3 with verified witnesses", "real.json",
     all(g["analysis"]["dimension"]["result"] == "dim >= 3" and g["analysis"]["dimension"]["witness_verified"] for g in (Dp, Co))),
    ("C20", "containment path counts reconcile with tracked entries", "real.json", K["analysis"]["occurrences_reconcile"]),
    ("C21", "Python reference agrees", "reference-independent.json", REF["all_agree"]),
    ("C22", "post-lock families match the answers known from theory", "fresh-lock.json",
     all(r["expected_dim_le_2"] == r["got_dim_le_2"] and r["certificate_verified"] and r["width"] == r["antichain"] and r["index_errors"] == 0 for r in FRESH["orders"])
     and all(r["errors"] == 0 for r in FRESH["mutation"])),
]
rec = {"method": "each claim is re-evaluated from the result files by scripts/build_deliverables.py",
       "review": "AI-only; the checks share the campaign's own result files and are not an independent verification",
       "claims": [{"id": i, "claim": c, "source": src, "holds_in_data": bool(ok)} for i, c, src, ok in claims]}
(ROOT / "receipts").mkdir(exist_ok=True)
(ROOT / "receipts/CLAIM-RECONCILIATION.json").write_text(json.dumps(rec, indent=1), encoding="utf-8", newline="\n")
failed = [c["id"] for c in rec["claims"] if not c["holds_in_data"]]
print(f"{len(claims)} claims, failed: {failed}")
sys.exit(1 if failed else 0)
