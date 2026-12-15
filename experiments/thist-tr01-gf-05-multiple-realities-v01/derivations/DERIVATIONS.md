# GF05 derivations

AI-only work. These are elementary results derived during this campaign; no novelty is claimed for any of them.

## 1. Exact Lorentz alignment by reflections

Let `x_i, y_i` (i = 1..k) be future unit points of `R^{1,m}` with equal Gram matrices, `<x_i,x_j> = <y_i,y_j>`.
Start with `F = I`. For `i = 1..k` let `w = F x_i − y_i`; if `w ≠ 0`, replace `F` by `R_w F`, where `R_w v = v − 2 (<v,w>/<w,w>) w`.

- **Earlier points stay put.** With `F x_j = y_j` for `j < i`: `<w, y_j> = <F x_i, F x_j> − <y_i, y_j> = <x_i,x_j> − <y_i,y_j> = 0`, so `R_w y_j = y_j`.
- **The reflection is defined.** For future unit vectors `a, b`: `<a,b> ≤ −1`, with equality iff `a = b`. So `<a−b, a−b> = −2 − 2<a,b> > 0` when `a ≠ b`: `w` is spacelike.
- **It does the job.** `<a,w> = −1 − <a,b> = <w,w>/2`, so `R_w a = a − w = b`.
- **Time orientation is preserved**, since `w` is spacelike.
- **At most `rank(x)` reflections.** If `x_i = Σ c_j x_j` over earlier points, then `z = y_i − Σ c_j y_j` is orthogonal to the span of the `y`. That span holds a timelike vector, so the form is nondegenerate on it and `z = 0`. Hence `w = 0`.

So `F` is a rational future-preserving isometry with `F x_i = y_i`, computed without square roots, and `det F = (−1)^#reflections`.

**Ambiguity.** The solutions differ by the orientation-preserving-in-time isometries fixing the span of the `y`, a group acting on a space of dimension `m+1−rank`.

**Proper solutions.** One exists iff `#reflections` is even or `rank ≤ m`: in the second case reflect once more in a spacelike vector orthogonal to every `y`.

**Noise.** The argument needs equal Gram matrices. With noisy data every remaining `w` is noise, its direction is arbitrary, and each extra reflection still flips the determinant. This is the failure recorded in ledger entry A06.

## 2. What one faulty transition can be localised to

Take a network of isometries that is path independent, and replace the transition on one edge `e` by a different one.
Gauge along a spanning forest; the residual of a chord is the holonomy of its fundamental cycle, which is a conjugate of the defect (or its inverse) if the cycle contains `e` and the identity otherwise.

So the set of violated chords is exactly the set of fundamental cycles through `e`. An edge `f` explains the same observation iff it lies in exactly the same cycles, that is `f = e` or `{e, f}` is a 2-edge cut (a series class).

- A fault on a bridge lies in no cycle and cannot be seen.
- A fault can be named uniquely iff its series class is a single edge.
- Two faults can cancel on every cycle; no cycle test detects that.

## 3. Absence as one extra point

A value `f(x) > 0` can be the distance from a new point to `x` in a metric space iff `|f(x) − f(y)| ≤ d(x,y) ≤ f(x) + f(y)` (Katětov).

For an origin `o` and `λ > 0`, `f(x) = λ + d(x,o)` qualifies: the left inequality is the reverse triangle inequality, the right one is the triangle inequality through `o`.
Present distances are unchanged. Truncation, `min(d, λ)` with absent at `λ`, also gives a metric but changes every distance above `λ`.

## 4. Which cached reachability answers survive an edit

Inserting `u → v` into a DAG adds exactly `Pred*(u) × Succ*(v)` to reachability (a new path uses the new edge once). Deleting an edge only removes pairs.

So a cached "yes" survives insertions and a cached "no" survives deletions. Either edit of `u → v` can change answers only for sources in `Pred*(u)`.
A linear extension used as a negative filter stays valid under an insertion iff it places `u` before `v`, and always under deletion.
