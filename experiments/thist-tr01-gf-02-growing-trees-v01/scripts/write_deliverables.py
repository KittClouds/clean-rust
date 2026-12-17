"""Generate the TR01 GF02 deliverables. Every table is read from the raw result files; nothing is retyped.

usage: python -I -B write_deliverables.py <repo-root> <data-dir-of-final-run>
"""
import hashlib
import json
import math
import subprocess
import sys
from pathlib import Path

REPO, DATA = Path(sys.argv[1]), Path(sys.argv[2])
CAMP = REPO / "experiments/thist-tr01-gf-02-growing-trees-v01"
RES, OUT = CAMP / "results", CAMP / "deliverables"
OUT.mkdir(exist_ok=True)
(CAMP / "manifests").mkdir(exist_ok=True)
PIN = "aeb190211a56f5e214672e559cd3f679ba56d631"


def load(name):
    return json.loads((RES / name).read_text(encoding="utf-8"))


def lines(name, base=RES):
    return [json.loads(x) for x in (base / name).read_text(encoding="utf-8").splitlines()]


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def git(*a):
    return subprocess.run(["git", "-C", str(REPO), *a], capture_output=True, text=True).stdout.strip()


def f(x, n=4):
    if x is None:
        return "—"
    if isinstance(x, float) and math.isinf(x):
        return "∞"
    if isinstance(x, float):
        return f"{x:.{n}g}"
    return str(x)


def dist(d):
    return f(d["distortion"] if d["distortion"] is not None else math.inf)


def table(head, rows):
    return "\n".join(["| " + " | ".join(head) + " |", "|" + "---|" * len(head)] + ["| " + " | ".join(str(c) for c in r) + " |" for r in rows])


HEADER = "Campaign `thist-tr01-gf-02-growing-trees-v01` · authority **proposed** · qualification **HOLD** · AI-only, not independently reviewed.\n"


def write(name, title, body):
    (OUT / f"{name}.md").write_text(f"# {name}\n\n**{title}**\n\n{HEADER}\n{body.strip()}\n", encoding="utf-8", newline="\n")


ref = load("R00-REFERENCE.json")
mut = json.loads((DATA / "r00/r00-mutation-fixtures.json").read_text())
(RES / "R00-MUTATION-FIXTURES.json").write_text(json.dumps(mut, indent=1), encoding="utf-8", newline="\n")
pm = load("R00D-PRODUCT-MANIFOLD.json")
sweep = lines("sweep.jsonl")
real = lines("real.jsonl")
prec = load("R01-PRECISION.json")
front = load("R01-FRONTIER.json")
mref = load("R01-MATH-REFERENCE.json")
res = load("RESOURCE-RECEIPTS.json")
S0, S1 = ref["h0"], ref["h0scale"]

# rank identity of the constant-radius arms against cosine
identity = {}
for tag in ("h0", "h0scale"):
    r = json.loads((DATA / f"r00/{tag}-rankings.json").read_text())
    for arm in ("a3_hybrid_constant_radius_h1", "a3_hybrid_constant_radius_h_q", "a3_poincare_only_constant_radius"):
        identity[(tag, arm)] = (sum(r[arm][q] == r["geom_sphere_cosine"][q] for q in r[arm]), len(r[arm]),
                                sum(set(r[arm][q][:10]) == set(r["geom_sphere_cosine"][q][:10]) for q in r[arm]))

# ---------------- R00-1 source excavation
srcs = ["rust-native/phoenix/crates/phoenix-hyperbolic/src/" + p for p in (
    "hybrid_space.rs", "poincare.rs", "sphere.rs", "ann_metric.rs", "ann/metric.rs", "lorentz_tree/geometry.rs", "lorentz_tree/score.rs",
    "lorentz_tree/forest.rs", "graph_adapter.rs", "graph_hardening.rs", "manifold_v2.rs")] + [
    "rust/phoenix/crates/phoenix-hyperbolic/src/product_manifold.rs", "rust/phoenix/crates/phoenix-hyperbolic/src/product_manifold_math.rs"]
src_rows = []
for p in srcs:
    pinned, now = git("rev-parse", f"{PIN}:{p}"), git("hash-object", p)
    src_rows.append([f"`{p}`", pinned[:12], "identical" if pinned == now else f"DIFFERS ({now[:12]})"])
adapter = ["experiments/phoenix-hybrid-01/src/" + p for p in ("geometry.rs", "corpus.rs", "embed.rs", "eval.rs", "hybrid.rs", "main.rs")]
ad_rows = [[f"`{p}`", (REPO / p).stat().st_size, sha(REPO / p)] for p in adapter]
pins = json.loads((CAMP / "manifests/INHERITANCE-PINS.json").read_text(encoding="utf-8"))
in_tree = git("diff", "--stat", PIN, "--", "rust-native/phoenix/crates/phoenix-hyperbolic", "rust/phoenix/crates/phoenix-hyperbolic")
write("TR01-R00-SOURCE-EXCAVATION-V01", "What was recovered, from where, and how it was pinned", f"""
## Inherited records (ORRÆNIX Workbench R02, read and digest-checked)

{table(["record", "revision", "bytes", "payload SHA-256 matches"], [[p["local_id"], f"`{p['revision_id']}`", p["bytes"], p["digest_verified"]] for p in pins])}

## Geometry sources: pinned commit `{PIN}` against the current checkout

Checkout HEAD at generation time: `{git("rev-parse", "HEAD")}` on `{git("rev-parse", "--abbrev-ref", "HEAD")}`. `git diff` of both `phoenix-hyperbolic` trees against the pin is {"empty" if not in_tree else "NOT empty"}.

{table(["file", "blob at pin", "current checkout"], src_rows)}

No frozen predecessor file was modified. The campaign links the two crates read-only as path dependencies.

## The historical adapter was found

`experiments/phoenix-hybrid-01/` is present on this machine, including `src/geometry.rs`. The earlier source study reported that file as absent at the pinned ref; its first commit is the later lab snapshot `7a1c22fe` (2026-12-05), which collected untracked files.

{table(["adapter file", "bytes", "SHA-256 (now)"], ad_rows)}

The H0-SCALE receipt does not hash the Rust sources, so these files are **not** proven to be the exact bytes that ran. The evidence that they match is behavioural: every recorded per-query metric reproduces (see the reproduction receipt). The corpora, queries and result files do match the receipt and erratum hashes.

## Data used

{table(["input (under experiments/phoenix-hybrid-01/)", "SHA-256"], [[f"`{k}`", v] for k, v in ref["inputs_sha256"].items()])}

The `.phxe1` embedding pages are read through the source's own verified reader (header and section hashes checked) and again by an independent Python reader. No new embeddings were produced.

## Not recovered or not opened

- The GO lists artifacts `art_3e2ae9c4fc9741b3`, `art_9d5dd8b5e6f5ec43`, `art_ced422d8cbd7b393`, `art_0857e2cbd3baf5c4`. Their IDs were **not** mapped to on-disk files; the on-disk H0 / H0-SCALE reports and raw results were used instead.
- H1 protocol documents and the H1 / fresh-dev query files were not opened, executed or consumed. Only `dev_queries_h0.json` and `dev_queries_h0_scale.json` were read.
- Lorentz H4/H768 and Hopf/cone methods of Workstream F were not reproduced: they are not part of the hybrid manifold under repair.
""")

# ---------------- R00-2 historical contract
write("TR01-R00-HISTORICAL-CONTRACT-V01", "The computation PHOENIX-HYBRID-01 actually ran", f"""
Read from `experiments/phoenix-hybrid-01/src/geometry.rs` and the pinned kernels. This is not the display geometry or a treemap.

| item | value |
|---|---|
| corpora | H0: {S0['spans']} spans, {S0['queries']} dev queries. H0-SCALE: {S1['spans']} spans, {S1['queries']} dev queries. Different compositions, so H0 → H0-SCALE is not a scaling experiment. |
| semantic vectors | EmbeddingGemma 300M Q4, 768-d, unit norm |
| structural input | `h = (max(heading_level,1) − 1) + min(start_byte/16384, 0.95)` |
| document coordinate | `p = r(h)·u`, curvature −1, `depth_scale = 0.45`, `Log1p`, floor 0.15 only when h>0, cap 12 |
| query coordinate (hybrid) | `HybridSpaceConfig::default()`: **`depth_scale = 1.0`**, depth 0.5, so h = ln 1.5 and r = 0.2 |
| hybrid distance | `0.72·(1 − s) + 0.28·d_P(p_q, p_d)`, score `1/(1+d)` |
| Poincaré-only | `exp(−d_P)`, query depth 1.0, curvature sweep 0.25 / 1 / 2 |
| cosine+depth control | `0.72·cos + 0.28·exp(−|ln 1.5 − ln(1+h)|)` |
| ranking | score descending, then numeric id; top 24 |
| precision | f32 kernels, f64 score accumulation |
| metrics | recall@5/10/20, MRR@10, nDCG@10, 1500-token packed variants |

`r(h) = tanh(k h / 2)/k`, `k = √c`, and `cosh(k d) = cosh(k(h1−h2)) + sinh(k h1)·sinh(k h2)·(1 − s)`.

## Discrepancies found

1. **Query and documents use different radial maps** (`depth_scale` 1.0 against 0.45). Not recorded in any inherited document.
2. **Weights:** the run used 0.72 / 0.28; the source default is 0.35 / 0.65. Both were evaluated and are reported separately.
3. The control's depth term uses `ln(1+h)` with no scale or floor, so "hybrid against cosine+depth" compares two different depth functions, not only two geometries.
4. The semantic term `1 − s` is not a metric (triangle inequality fails for angles 0°, 60°, 120°).
""")

# ---------------- R00-3 reproduction
rows = []
for tag, s in (("H0", S0), ("H0-SCALE", S1)):
    for m, v in s["reproduction"].items():
        rows.append([tag, m, v["queries"], v["metric_cells"], v["mismatched_cells"], f"{v['means']['recall_at_10']:.5f}", f"{v['means']['ndcg_at_10']:.5f}"])
cells = sum(r[3] for r in rows)
bad = sum(r[4] for r in rows)
par = []
for tag, s in (("H0", S0), ("H0-SCALE", S1)):
    for k in ("original_f32_kernel_vs_stable_fp64", "stable_radial_angular_fp64_vs_coordinates_fp64"):
        v = s["parity"][k]
        par.append([tag, k.replace("_", " "), f(v["max_abs_distance_error"], 3), f"{v['identical_ordered_top24']}/{v['queries']}"])
write("TR01-R00-REPRODUCTION-RECEIPT-V01", "Reproduction of the historical rankings and coordinate parity", f"""
**Reproduction by a transcribed harness:** the method bodies of the found adapter were transcribed into `native/src/bin/r00_historical.rs` and run on the stored historical vectors with the inherited kernels; per-query metrics were compared with the recorded evaluation matrices. The original binary was not executed (it rewrites its own `reports/`). Ranked lists were never persisted historically, so equality is established on metrics, not on ranked IDs.

## Per-query metric equality

{table(["corpus", "method", "queries", "metric cells", "mismatched", "R@10", "nDCG@10"], rows)}

Total: **{cells} cells, {bad} mismatched.** Packed-budget metrics were not compared (the token estimator was not re-implemented). H0 has no recorded cosine+depth row, so none is claimed.

## Coordinate and distance parity (hybrid arm)

{table(["corpus", "comparison", "max |Δd|", "identical ordered top-24"], par)}

- 50-digit spot check of the FP64 reference (200 pairs per corpus): max error {f(S1['parity']['mpmath50_max_abs_error_of_fp64_reference_200_pairs'], 3)}.
- Stored coordinate norm against `tanh(h/2)`: max {f(S1['parity']['max_abs_stored_radius_minus_tanh'], 3)}.
- Radius clipping never occurred: largest document radius {f(S1['parity']['doc_radius_max'])}, query radius {f(S1['parity']['query_radius'])}.
- `1/(1+d)` and `exp(−d)` are monotone, so score normalisation cannot change a ranking.
""")

# ---------------- R00-4 failure atlas
arm_names = ["geom_sphere_cosine", "geom_hybrid_interior", "geom_cos_plus_depth_ctrl", "a3_hybrid_constant_radius_h_q", "a3_poincare_only_constant_radius",
             "cf_hybrid_depth_permuted", "cf_hybrid_no_origin_points", "cf_hybrid_matched_depth_map", "cf_hybrid_source_default_weights", "geom_poincare_c100"]
arm_rows = [[a, *(f"{s['arms_dev'][a][k]:.5f}" if a in s["arms_dev"] else "—" for s in (S0, S1) for k in ("recall_at_10", "ndcg_at_10"))] for a in arm_names]
id_rows = [[t, a, f"{v[0]}/{v[1]}", f"{v[2]}/{v[1]}"] for (t, a), v in identity.items()]
mu = mut["mutation_r00b"]
mu_rows = [[k, f(v["semantic_cos_to_original_mean"]), f(v["semantic_cos_to_original_min"]), f(v["semantic_cos_min_excluding_origin_points"]),
            f(v["hybrid_distance_abs_change_max"], 3)] for k, v in mu.items()]
kt = [[f(r["r"], 8), f(r["angle"], 2), f(r["mpmath_on_same_f32_points"], 5), f(r["hybrid_kernel"], 5), f(r["ann_kernel"], 5)] for r in ref["kernel_truth"]]
fx = mut["fixtures_r00ac"]
struct_rows = [[t, f(s["structural_expression"]["spearman_hybrid_coordinate_distance_vs_tree_distance"], 3),
                f(s["structural_expression"]["spearman_cosine_distance_vs_tree_distance"], 3),
                f(s["structural_expression"]["spearman_radius_gap_vs_tree_distance"], 3), s["structural_expression"]["pairs"]] for t, s in (("H0", S0), ("H0-SCALE", S1))]
bd = S1["by_depth"]
bd_rows = [[k, v["spans"], v["gold_cells"], f(v["share_of_top10_geom_sphere_cosine"], 3), f(v["share_of_top10_geom_hybrid_interior"], 3),
            f(v["share_of_top10_geom_poincare_c100"], 3)] for k, v in bd.items()]
ov = [v["mean_top10_overlap_after_renaming_ids"] for v in pm["intents"].values()]
write("TR01-R00-FAILURE-MECHANISM-ATLAS-V01", "What was wrong with the original hybrid, mechanism by mechanism", f"""
All arms below are **DEV measurements on tiny query sets** (20 and 24 answerable). Arms named `cf_` / `a3_` are counterfactuals, not history.

{table(["arm", "H0 R@10", "H0 nDCG", "SCALE R@10", "SCALE nDCG"], arm_rows)}

## R00-A · The hierarchy coordinate reuses the semantic direction

`p = r(h)·u`, so the distance to a query is a function of the document radius and the same cosine `s` the semantic term already uses. With one radius for all documents the ranking returns to cosine:

{table(["corpus", "constant-radius arm", "identical ordered top-24 vs cosine", "identical top-10 set"], id_rows)}

Every departure of the historical hybrid from cosine therefore came from per-document radius: a re-weighting by heading level and byte offset. No branch, parent or sibling information enters the coordinate, so two spans with equal direction and depth in different branches are the same point (distance {f(fx['different_branches_same_direction_same_depth']['d_hyperbolic'])}).

The coordinate also follows the heading tree less closely than plain cosine does. Rank correlation with tree distance over sampled span pairs:

{table(["corpus", "historical coordinate distance", "plain cosine distance", "radius gap", "pairs"], struct_rows)}

**Why it still moved the metrics (H0-SCALE):** the radius acts as a prior against deep headings, and this query set has almost no relevant spans there.

{table(["span depth", "spans", "relevant cells", "share of cosine top-10", "share of hybrid top-10", "share of Poincaré-only top-10"], bd_rows)}

One deterministic permutation of depths across documents lowers H0-SCALE results and barely changes H0 (table above). Poincaré-only is poor because radius matching dominates angle at these small radii.

## R00-A2 · Origin collapse

Depth 0 gives radius 0: **{S1['depth_zero_spans']} of {S1['spans']}** H0-SCALE spans ({S0['depth_zero_spans']} of {S0['spans']} in H0) sit on the origin. Their hierarchy term is the constant {f(S1['channel_anatomy']['origin_point_hierarchy_distance_constant'])} for every query and carries none of their direction; two orthogonal documents there are at distance 0. Removing origin points changes the DEV metrics only slightly, so this is a representational defect, not the cause of the score gap.

## R00-B · Coordinate operators rewrite the semantic channel

Applied to every H0-SCALE point (cosine between the operator's `semantic_direction` and the original embedding):

{table(["operator", "mean cos", "min cos", "min cos off origin", "max |Δ hybrid distance|"], mu_rows)}

`project_interior` and `from_poincare_interior` are harmless away from the origin and replace the semantic direction with the fixed axis e1 for origin points. `derive_child_point`, Möbius translation and the exponential map change the semantic channel by construction. Preserved as found; not repaired.

## R00-C · Numerical behaviour (f32)

{table(["radius", "angle", "true distance (same f32 points)", "hybrid kernel", "ANN kernel"], kt)}

- The ANN kernel clamps the **product** of the two boundary factors at 1e-6, so near the boundary it returns about 1.76 for distances of 4.6 to 18.3. The hybrid kernel clamps each factor and fails later.
- Near-coincident points lose precision to `1 + tiny` rounding (angle 1e-5 returns 0).
- A dimension mismatch is silently truncated (2-d against 3-d gives {f(fx['dimension_mismatch_kernel']['d_2_vs_3'])}).
- Non-finite and zero embeddings are accepted and mapped to e1.
- Radius cap 12 maps to r = {f(fx['radius_saturation']['poincare_at_cap'], 8)} and recovers h = {f(fx['radius_saturation']['h_recovered_from_poincare'], 8)}.

None of these touched the historical run: its largest radius was {f(S1['parity']['doc_radius_max'])}, and FP64 ranks equal the original ranks.

## R00-D · `product_manifold.rs`

| coordinate | actual source |
|---|---|
| semantic anchor | the embedding (real) |
| lane depths | supplied by the caller |
| lane branch / direction vectors | compile-time constants per lane |
| Lorentz direction | first 4 embedding components + 0.07 × FNV hash of the node id |
| fiber phases, chart, cell | FNV hash of the node id |

Probe on {pm['points']} H0 spans: renaming every node id keeps only **{min(ov):.0%}–{max(ov):.0%}** of top-10 neighbours; identical content and structure under two ids are {f(pm['identical_content_and_structure_distance'], 3)} apart; the largest difference between `Before` and `After` distances is {f(pm['max_abs_before_minus_after'])}, and between `Ancestors` and `Descendants` {f(pm['max_abs_ancestors_minus_descendants'])}. A depth-0 point is refused (`{pm['depth_zero_projection']}`). This is a probe configuration, not a historical run.

## Behaviour worth keeping

- The semantic anchor is stored unchanged and exact cosine stays available.
- The stable radial/angular form reproduces the kernels and is safer numerically.
- A light structural prior can help a query set; it should be declared as a prior, not called geometry.

## Unresolved

- Exact source bytes of the historical binary are unproven (behaviour matches).
- Artifact IDs were not mapped to files.
- Whether the radial-map mismatch was intended is unknown; matching the maps lowers DEV nDCG on both corpora, so it was left as found.
""")

# ---------------- R01-1 anatomy
refrows = [r for r in sweep if r["stage"] == "reference"]
rr = [[f(r["tau"]), f(r["diag"]["rho_min"]), dist(r["diag"]),
       r["diag"]["collisions"], f(r["diag"]["sibling_rho_mean"]), f(r["diag"]["neighbor_map"]), f(r["diag"]["ancestor_monotonicity"]),
       f(r["certificate_slack"], 3), f(r["global_poincare_f32_max_abs_distance_error"], 4), r["global_poincare_f32_outside_ball_pairs"]] for r in refrows]
eu = next(r for r in sweep if r["stage"] == "control" and r["control"] == "euclidean_same_directions" and r["tree"] == "ternary_d4" and r["tau"] == 0.001)
write("TR01-R01-STRUCTURAL-ANATOMY-V01", "How an independent structural coordinate behaves, on the 121-node reference", f"""
## The builder

Coordinates come from topology and declared edge lengths only. Each node stores one local edge frame (unit direction in its parent's frame, plus length τ = √c·ℓ). Placing a child is a boost by τ followed by a reflection onto the chosen direction; the parent is then always at −e1 in the child's frame, so sibling and incoming directions are separated by construction. Sibling order is derived from subtree shape, never from identifiers. Distances are evaluated in the frame of the lowest common ancestor.

Controls that pass (9 tests): malformed, cyclic, multi-parent, forest and non-positive-weight refusal; dimension and scale refusal; exact edge lengths; sibling distance `cosh d = 1 + 2 sinh²τ sin²(θ/2)`; agreement with global coordinates when shallow; invariance to identifiers and input order; path-incidence squared distance = tree distance; certificate ⇒ no collision; missing/incompatible structure refusal; DAG projection accounting.

## Reference: complete ternary tree, 121 nodes, 7,260 pairs, planar parent-slot placement

ρ = d_H / (τ·d_T). Exact edge lengths make ρ ≤ 1, so there is no expansion, only contraction.

{table(["τ", "min ρ", "distortion max/min ρ", "collisions", "sibling ρ", "neighbour MAP", "ancestor monotonicity", "certificate slack", "f32 global max |Δd|", "f32 pairs outside ball"], rr)}

An independent 80-digit construction by Möbius addition (no shared code) agrees with the builder; largest relative difference in min ρ is {f(max(r['relative_difference_rho_min'] for r in mref), 2)}. The figures also match the Scientist's reported values at τ = 0.5, 1, 2, 3, 4.

## Why small scales contract everything

As τ → 0 the hyperbolic plane looks flat, and the parent-slot placement of a ternary tree turns by multiples of 90°: it becomes a walk on a square lattice, which revisits sites. The matched flat construction with the same directions has **{eu['diag']['collisions']}** coincident pairs. Hyperbolic volume only separates the branches once τ is large enough for a child's cone to shrink: the boost maps a boundary half-angle β to γ with `tan(γ/2) = e^(−τ) tan(β/2)`. Curvature is not a separate lever: only τ = √c·ℓ matters (c = 4, ℓ = 1 gives the same geometry as c = 1, ℓ = 2, with distances divided by √c).

## Matched controls (same pairs)

{table(["tree", "control", "dim", "τ", "min ρ", "distortion", "collisions"], list({tuple(map(str, row)): row for row in [[r["tree"], r["control"], f(r.get("dim")), f(r.get("tau")), f(r["diag"]["rho_min"], 3), dist(r["diag"]), r["diag"]["collisions"]] for r in sweep if r["stage"] == "control" and r.get("tau") != 0.001 and not (r["control"] == "euclidean_same_directions" and r["tree"] == "ternary_d4" and r["tau"] not in (1.0, 4.0))]}.values()))}

Path-incidence vectors give tree distance exactly as **squared** Euclidean distance; as a plain Euclidean metric they distort. Exact tree distance is the reference every other row is judged against.
""")

# ---------------- R01-2 construction atlas
con = [[r["construction"], r["dim"], f(r["tau"]), f(r["diag"]["rho_min"]), dist(r["diag"]), f(r["diag"]["neighbor_map"])] for r in sweep if r["stage"] == "construction" and r["tau"] in (0.5, 1.0, 2.0, 4.0)]
ct = {(r["tree"], r["construction"], r["dim"]): r["tau"] for r in sweep if r["stage"] == "certified_tau"}
cert_rows = {(r["tree"], r["construction"], r["dim"]): r for r in sweep if r["stage"] == "certified"}
crows = []
for tree in dict.fromkeys(k[0] for k in ct):
    for (con_name, dim) in (("spherical_code", 2), ("leaf_sector", 2), ("spherical_code", 8)):
        key = (tree, con_name, dim)
        if key not in ct:
            continue
        r = cert_rows.get(key)
        crows.append([tree, con_name, dim, f(ct[key]), f(r["diag"]["rho_min"], 3) if r else "—", f(r["diag"]["distortion"]) if r else "—"])
fam = [[r["tree"], r["nodes"], r["construction"], r["dim"], f(r["diag"]["rho_min"], 3), dist(r["diag"]), r["diag"]["collisions"], f(r["diag"]["neighbor_map"], 3)]
       for r in sweep if r["stage"] in ("family", "deep") and r["tau"] == 2.0]
two = {(r["tree"], r["construction"]): r["diag"] for r in sweep if r["stage"] in ("family", "deep") and r["tau"] == 2.0 and r["dim"] == 2}
write("TR01-R01-CONSTRUCTION-ATLAS-V01", "Constructive placements compared (no learned placement)", f"""
| construction | rule | dimensions |
|---|---|---|
| equal_slot | equal angles, one slot reserved for the parent (planar Sarkar-style reference; no claim of reproducing the published algorithm) | 2 |
| leaf_sector | angular sector part uniform, part proportional to leaf count | 2 |
| spherical_code | deterministic repulsion code with the parent direction fixed; equals equal_slot in 2-d | any |
| random_direction | seeded control | any |

## Ternary depth 4 across dimension and scale

{table(["construction", "dim", "τ", "min ρ", "distortion", "neighbour MAP"], con)}

Dimensions 4, 8 and 16 give the same distortion here. Dimension 3 already has room for the best four-direction code (a tetrahedron) but measures worse than 4; the cause was not investigated.

## All families at τ = 2

{table(["tree", "nodes", "construction", "dim", "min ρ", "distortion", "collisions", "neighbour MAP"], fam)}

## Leaf-weighted against uniform placement, 2-d, τ = 2

{table(["tree", "uniform (spherical_code) distortion", "leaf_sector distortion"], [[t, dist(two[(t, "spherical_code")]), dist(two[(t, "leaf_sector")])] for t in dict.fromkeys(k[0] for k in two) if (t, "leaf_sector") in two])}

The two are equal on complete trees and stars. On the irregular random trees leaf weighting is clearly better at this τ; on the caterpillar it is slightly worse; at each tree's certified τ (next table) the result is mixed. Only 2-d was tested.

## Certified minimum scale

The certificate checks that sibling subtree cones are disjoint and miss the parent direction.

{table(["tree", "construction", "dim", "certified τ", "min ρ there", "distortion there"], crows)}

**The certificate guarantees separation, not low distortion.** Stars and chains certify at τ = 0.001 (leaves have zero-width cones) while stars can still distort heavily. Use it as a safety check, never as a quality criterion.
""")

# ---------------- R01-3 distortion frontier
fr = {}
for r in front:
    fr.setdefault((r["tree"], r["target_distortion"]), {})[r["dim"]] = r
frows = [[t, target, *(("—" if v[d]["tau"] is None else f"{v[d]['tau']:.2f} (R {v[d]['max_root_radius_bound']:.0f})") for d in (2, 3, 4, 8, 16))] for (t, target), v in fr.items()]
write("TR01-R01-DISTORTION-FRONTIER-V01", "Smallest edge scale reaching a distortion target, and the radius it costs", f"""
Spherical-code construction, bisection on a uniform τ. Cell = τ (R = τ × tree height, the radius a global coordinate must represent).

{table(["tree", "target max/min ρ", "dim 2", "dim 3", "dim 4", "dim 8", "dim 16"], frows)}

- **Dimension is the main lever for high degree.** It lowers the required τ and therefore the radius.
- **Depth sets the radius** at any fixed τ, which is what breaks global coordinates (see the precision atlas).
- A cell reading τ = 0.01 is the search floor, not a measured minimum. Stars reach D ≤ 2 there once the dimension is high enough (star_64 at 8 and 16, star_512 at 16): their distortion then depends on how evenly the directions spread, hardly on τ.
- Bisection assumes distortion falls with τ; that was not proven for every family.
""")

# ---------------- R01-4 precision atlas
reps = ["local_f64", "local_f32", "global_poincare_f64", "global_poincare_f32", "global_lorentz_f64", "global_lorentz_f32"]
prow = []
for r in prec:
    if r["dim"] != 2:
        continue
    cells_ = []
    for n in reps:
        v = r["representations"][n]
        e = "all non-finite" if v["max_abs_error"] is None else f"{v['max_abs_error']:.1e}"
        cells_.append(e + (f" ({v['nonfinite']}✗)" if v["nonfinite"] and v["max_abs_error"] is not None else ""))
    prow.append([r["depth"], f(r["tau"]), f(r["max_root_radius"], 3), *cells_])
worst = {n: max((r["representations"][n]["max_abs_error"] or 0) for r in prec) for n in reps}
inv = {n: max((r["representations"][n]["rank_inversion_rate"] or 0) for r in prec) for n in reps}
lns = sum(r["local_ns_per_pair"] for r in prec) / len(prec)
gns = sum(r["global_ns_per_pair"] for r in prec) / len(prec)
store = next(r for r in real if r["stage"] == "storage" and r["set"] == "h0scale")
write("TR01-R01-PRECISION-ATLAS-V01", "Coordinate representations against a high-precision reference", f"""
Caterpillar trees of depth 4–128, dimensions 2 and 8, τ 0.5–4, 60 pairs each (deepest structures plus random). Truth: an independent mpmath composition of the same edge frames with precision scaled to the path length. This measures representation and arithmetic error, not construction error.

## Maximum absolute distance error, dim 2 (✗ = pairs returned non-finite)

{table(["depth", "τ", "root radius", *reps], prow)}

## Worst case over all {len(prec)} configurations

{table(["representation", "max |Δd|", "worst rank-inversion rate"], [[n, f(worst[n], 2), f(inv[n], 3)] for n in reps])}

- **Local frames stay accurate at every depth tested** (radius up to {f(max(r['max_root_radius'] for r in prec), 3)}), using a log-domain distance and rescaled composition.
- **Global coordinates lose accuracy as the radius grows and then fail outright:** f32 Poincaré points reach the boundary of the ball, and the textbook Lorentz `acosh(−⟨x,y⟩)` cancels. A higher-precision hyperboloid with a stable distance formula was not tested; the failure is of these representations, not of the hyperboloid model.
- The inherited `lorentz_tree` fixes 4 spatial dimensions; that is a limit of that code, not of the model. The reference here is dimension-general.

## Cost

| | local frames | global coordinates |
|---|---|---|
| mean time per pair distance (this CPU, release build, scalar code, not tuned) | {lns:.0f} ns (grows with path length) | {gns:.0f} ns |
| bytes per node, 8-d | {store['local_frame_bytes_per_node_general']} general; {store['local_frame_bytes_per_node_with_codebook']} with a direction codebook (estimate, not implemented) | {store['global_f64_bytes_per_node_dim8']} (f64) |

Without a codebook, local frames cost more memory than global f64; their value is correctness at depth. Error growth with depth was measured, not bounded analytically.
""")

# ---------------- R01-5 real hierarchy
topo = {r["set"]: r for r in real if r["stage"] == "topology"}
joined = [[r["set"], r["dim"], f(r["tau"]), "yes" if r["certified"] else "", f(r["diag"]["rho_min"], 3), f(r["diag"]["distortion"]), f(r["diag"]["neighbor_map"], 3), f(r["max_root_radius_bound"], 3)] for r in real if r["stage"] == "joined"]
perdoc = [[r["set"], r["dim"], f(r["tau"]), r["frames"], f(r["worst_rho_min"], 3), f(r["median_distortion"], 3), f(r["p99_distortion"], 3), f(r["max_distortion"], 3), r["collisions"], f(r["mean_neighbor_map"], 4)] for r in real if r["stage"] == "per_document"]
dags = [r for r in real if r["stage"] == "dag"]
write("TR01-R01-REAL-HIERARCHY-EVALUATION-V01", "Admitted real hierarchies: markdown heading trees", f"""
Authority: document → section nesting from ATX heading levels in byte order, and each span's recorded `section_id`. No similarity-derived edges. All {topo['h0scale']['checks']['ast_parent_span_edges']:,} span-level parent links recorded by the H0-SCALE exporter agree with this tree. **The single root joining documents is synthetic** and is not authoritative.

{table(["corpus", "nodes", "documents", "sections", "spans", "max depth", "root degree", "max degree below root"], [[k, t["nodes"], t["documents"], t["sections"], t["spans"], t["max_depth"], t["root_degree"], t["max_degree_below_root"]] for k, t in ((k, v["topology"]) for k, v in topo.items())])}

## One joined tree

{table(["corpus", "dim", "τ", "certified", "min ρ", "distortion", "neighbour MAP", "radius bound"], joined)}

The synthetic root has degree {topo['h0scale']['topology']['root_degree']}: the plane holds it poorly, and 8 or 16 dimensions hold it well.

## One frame per document (cross-document distance refused)

{table(["corpus", "dim", "τ", "frames", "worst min ρ", "median distortion", "p99", "max", "collisions", "mean MAP"], perdoc)}

## DAG refusal

The corpus folder's typed graph ({dags[0]['nodes']} nodes, {dags[0]['edges']} edges) is refused as a tree (`{dags[0]['tree_refusal']}`). The declared projection (first parent in id order, treating `source` as parent, which is an assumption) keeps {dags[0]['projected_edges']} edges and lists the {len(dags[0]['excluded_edges'])} excluded ones: `{dags[0]['excluded_edges']}`. It demonstrates the control; it is not an admitted hierarchy.

## Not measured

Manuscript chapters, experiment lineage and taxonomies were not evaluated.
""")

# ---------------- R01-6 rescued hybrid
nb = [[r["set"], r["arm"], f(r["same_section"], 3), f(r["same_document"], 3), f(r["mean_tree_distance"], 4), f(r["mean_semantic_angle"], 4), f(r["overlap_with_semantic_only"], 3), f(r["overlap_with_exact_tree_counterpart"], 3)] for r in real if r["stage"] == "anchored_neighbourhood"]
dq = [[r["set"], r["arm"], r["answerable"], f"{r['recall_at_10']:.5f}", f"{r['ndcg_at_10']:.5f}"] for r in real if r["stage"] == "dev_queries_independent_anchor"]
cf = {r["set"]: r for r in real if r["stage"] == "counterfactuals"}
c1 = cf["h0scale"]
write("TR01-R01-RESCUED-HYBRID-V01", "Frozen anchor + independent structural coordinate + declared observation", f"""
```
node  ->  semantic anchor u (unchanged embedding)
      ->  membership (hierarchy frame, node) -> local-frame coordinate
D^2 = alpha * angle(u_q, u_d)^2 + beta * (d_H / tau)^2
```

Rules enforced in code: structure that is missing or from another frame is **refused**, never treated as zero; with β = 0 the metric is exactly the semantic angle; a free-text query has **no** structural coordinate; no oracle-derived anchor is used; geometry creates no graph edge. Intent scoring is not part of the metric. The public pairwise call agrees with the bulk evaluator to {f(c1['api_vs_bulk_max_abs_error'], 2)} edge units.

## Anchored neighbourhoods (the anchor is a corpus span, so its membership is known)

8-d spherical code at the certified τ. H0: all spans; H0-SCALE: every fifth span.

{table(["corpus", "metric", "same section", "same document", "mean tree distance", "mean angle", "overlap with semantic-only", "overlap with exact-tree counterpart"], nb)}

- Structure-only hyperbolic neighbourhoods have the same mean tree distance as exact-tree neighbourhoods. Their overlap is below 1; ties among equidistant nodes are a likely reason, not quantified.
- Shuffling membership destroys the structure, so the effect comes from placement.
- **The exact tree distance does the same job.** The coordinate is a geometric representation of the same information, not new information. With local frames a distance still walks the path to the common ancestor, so it is neither fixed-width nor cheaper than the tree.

## Counterfactuals present in the data (H0-SCALE)

| case | count | observation |
|---|---|---|
| identical content in different documents | {c1['identical_content_cross_document_pairs']} pairs | angle ≤ {f(c1['max_semantic_angle_among_identical_content'], 2)}, structural distance ≥ {f(c1['min_hyperbolic_structural_distance_among_identical_content'], 3)} edges |
| same section, angle > 1 rad | {c1['same_section_pairs_with_angle_above_1rad']} of {c1['same_section_pairs']} pairs | structure says near, content says far |
| different documents, angle < 0.35 rad | {c1['cross_document_pairs_with_angle_below_0.35rad']} pairs | content says near, structure says far |

The two factors stay distinguishable, which is the property the original lacked.

## Dev queries with an independently acquired anchor (exploratory)

The anchor is the cosine top-1 hit; candidates are then ranked by D to the query vector and that anchor's membership. Semantic-only equals the historical cosine figures exactly.

{table(["corpus", "metric", "answerable", "R@10", "nDCG@10"], dq)}

With 20 and 24 queries and β chosen by looking, **no retrieval benefit is claimed.** Larger β hurts on H0, the small β = 0.01 row is higher on both, and shuffled membership is clearly worse.
""")

# ---------------- R01-7 negative ledger
write("TR01-R01-NEGATIVE-RESULTS-LEDGER-V01", "What did not work, or does not support a stronger claim", f"""
| # | result | evidence |
|---|---|---|
| N1 | The historical hybrid's coordinate adds no structural information beyond per-document radius. | constant-radius arms equal cosine; tree-distance correlation below cosine's |
| N2 | Planar parent-slot placement collapses at small τ (lattice collisions). | anatomy |
| N3 | The separation certificate does not bound distortion. | stars certify at τ = 0.001 with large distortion |
| N4 | Global f32 coordinates (Poincaré or Lorentz) are unusable for deep or high-τ trees; global f64 also fails beyond moderate radius. | precision atlas |
| N5 | 2-d is unfit for high-degree hierarchies, including the joined real tree. | frontier, real evaluation |
| N6 | leaf_sector equals uniform placement on complete trees and stars; its gain on irregular trees does not hold at every τ or family. | construction atlas |
| N7 | Product-metric neighbourhoods reproduce what exact tree distance gives; no informational gain from hyperbolic coordinates was shown. | rescued hybrid |
| N8 | Dev-query gains from an anchored structural term are small, β-sensitive and not confirmable. | rescued hybrid |
| N9 | Local frames without a codebook use more memory than global f64 and cost more per distance. | precision atlas |
| N10 | `product_manifold.rs` distances depend on node identifiers. | atlas R00-D |
| N11 | The source ANN kernel underestimates near-boundary distances by up to about 10×. | atlas R00-C |

## Not attempted in this campaign

Degree-adaptive edge lengths, learned or embedding-informed placement, a published-algorithm reproduction of Sarkar or HS-DTE, subtree relocation and structural transport, entailment cones, multiple hierarchies, warped metrics, GPU or SIMD work, ANN indexing over the product metric, grid points for branching 16 beyond depth 2.
""")

# ---------------- manifests
man = []
for p in sorted(CAMP.rglob("*")):
    rel = p.relative_to(CAMP).as_posix()
    if p.is_file() and not rel.startswith(("manifests/", "receipts/", "ledger/", "deliverables/")):
        man.append({"path": rel, "bytes": p.stat().st_size, "sha256": sha(p)})
(CAMP / "manifests/SOURCE-AND-RESULTS-MANIFEST.json").write_text(json.dumps({
    "pinned_commit": PIN, "checkout_head": git("rev-parse", "HEAD"), "files": man,
    "predecessor_sources": {p: git("hash-object", p) for p in srcs + adapter},
    "inputs_sha256": ref["inputs_sha256"], "binary_sha256": res["binary_sha256"]}, indent=1), encoding="utf-8", newline="\n")
print("deliverables", len(list(OUT.glob("*.md"))), "manifest files", len(man))


# ---------------- handoff
def diag(set_, dim, tau):
    return next(r["diag"] for r in real if r["stage"] == "joined" and r["set"] == set_ and r["dim"] == dim and r["tau"] == tau)


pd8 = next(r for r in real if r["stage"] == "per_document" and r["set"] == "h0scale" and r["dim"] == 8 and r["tau"] == 2.0)
j8 = diag("h0scale", 8, 2.0)
lf = worst["local_f64"]
disposition = [
    ["A0 exact cosine", "keep as reference", "frozen semantic anchor"],
    ["A1 historical hybrid p = r(h)·u", "do not advance; keep frozen as reference", "coordinate is a radius re-weighting"],
    ["A2 cosine + scalar depth", "keep as control", "honest form of the depth prior"],
    ["A3 constant radius", "keep as control", "equals cosine"],
    ["A4 stable radial/angular form", "keep as reference kernel", "matches historical ranks"],
    ["A5 exact tree distance", "keep as authoritative reference", "what coordinates are judged against"],
    ["spherical-code local frames", "advance to R02", "dimension-general, accurate at depth"],
    ["log-domain polar distance + rescaled composition", "advance to R02", "no depth overflow"],
    ["equal_slot (planar)", "reference only", "collapses at small τ, fails at high degree"],
    ["leaf_sector", "hold for R02", "clear 2-d gain on irregular trees at τ = 2; untested above 2-d"],
    ["random directions", "control only", ""],
    ["separation certificate", "advance as a safety check only", "does not bound distortion"],
    ["global f32 coordinates", "reject for hierarchy storage", "fails at depth"],
    ["global f64 coordinates", "shallow trees only", "fails beyond moderate radius"],
    ["product metric D² = αθ² + β(d_H/τ)²", "advance as interface; weights uncalibrated", "explicit missingness"],
    ["anchor acquired from cosine top-1", "hold (exploratory)", "no confirmatory evidence"],
    ["product_manifold.rs distance", "do not advance", "identifier-dependent"],
    ["ANN Poincaré kernel near boundary", "do not reuse for deep coordinates", "product clamp"],
]
write("TR01-GF02-SCIENTIFIC-HANDOFF-V01", "Terminal disposition for R00 + R01", f"""
**Disposition: `R00_REPRODUCED__R01_COMPLETE_WITHIN_SCOPE__HOLD__NO_PROMOTION`.** No superiority claim beyond the measured scope. No production change, no protected evaluation, no deployment.

## The seven questions

**1. What was wrong with the original hybrid?** Its hierarchy coordinate was `r(depth)·u`: the same direction again. It could only re-weight cosine by heading level and byte offset, knew nothing of branches or parents, put {S1['depth_zero_spans']} of {S1['spans']} spans on the origin, built queries with a different radial map from documents, and followed the heading tree less closely than plain cosine does. Its coordinate operators also rewrite the semantic channel. All recorded numbers reproduce ({cells} metric cells, {bad} mismatches).

**2. What behaviour is worth preserving?** The untouched semantic anchor; exact cosine as a fallback; the stable radial/angular form; and the idea that a light structural prior can help, stated as a prior.

**3. Do independent coordinates express hierarchy?** Yes, when built from topology with enough scale and dimension. On the joined H0-SCALE heading tree ({topo['h0scale']['topology']['nodes']} nodes), 8-d at τ = 2 gives min ρ {f(j8['rho_min'], 3)}, distortion {f(j8['distortion'], 3)}, neighbour MAP {f(j8['neighbor_map'], 3)}. Per document, median distortion {f(pd8['median_distortion'], 3)}. It expresses the hierarchy it is given; it does not add to it.

**4. Which construction regimes are stable?** Spherical-code directions with the dimension raised as degree grows (8 was enough for both real trees, whose largest degree is 469 at the synthetic root) and τ of about 2 (the certified minimum guarantees separation only); chains are exact at any τ. In the plane at τ = 2, the chain, the binary and ternary trees and the caterpillar stayed below distortion 2; the trees with four or more children, the stars and the random trees did not.

**5. Precision against distortion?** Distortion falls as τ grows; the radius a global coordinate must hold grows as τ × depth. Global f32 and f64 coordinates fail on deep trees. Local frames stayed within {f(lf, 2)} of the high-precision reference across every configuration.

**6. Are local frames worthwhile?** Yes for correctness at depth. Not for speed or memory in their present form: slower per pair, and larger than global f64 unless directions come from a codebook.

**7. Which organs advance to R02?** The tree validator and refusal rules; spherical-code local frames; the log-domain distance; the frame/membership type with explicit incompatibility; the product-metric interface; the certificate as a check.

## Candidate disposition matrix

{table(["candidate", "disposition", "reason"], disposition)}

## Suggested R02 questions (not authorised)

- Subtree relocation: in local frames, moving a subtree changes one edge frame. What does it do to sibling separation at the new parent, and to relations with nodes outside the subtree?
- A direction codebook with exact parity, to make local frames smaller than global f64.
- Degree-adaptive edge scale against a declared per-edge target.
- Leaf-weighted direction allocation above 2-d.
- Whether the structural factor helps any task for which the exact tree distance cannot be used directly (for example a fixed-width index).

## Scope limits

Two heading-tree corpora from one repository and one embedder; 20 and 24 dev queries; no independent review; no latency qualification; real hierarchies other than heading trees not evaluated. Wall time of the recorded run: {sum(s['wall_seconds'] for s in res['steps']):.0f} s on CPU; largest peak working set {max((s['peak_working_set_bytes'] or 0) for s in res['steps']) / 2**20:.0f} MiB.
""")
print("handoff written")
