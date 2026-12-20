# R05 derivations used by the code

Same-author derivations, checked by the named tests and experiments. They are not independently reviewed.

## Model

Metric tree with base distance d, homogeneous edge warp W > 0, vertex wells 0 < w_z < W, fiber angle theta >= 0.
An itinerary that dwells at one well z and has total base length l = d(p,z) + d(z,q) costs, with J0 = W^2 theta / hypot(l, W theta):

    F(l, m, theta) = hypot(l, W theta)                      if J0 <= m
    F(l, m, theta) = m theta + l sqrt(1 - (m/W)^2)          otherwise
    D(p,q;theta)   = min( hypot(d(p,q), W theta), min_z F(d(p,z)+d(z,q), w_z, theta) )

## D1. Witness-floor repair (the organ R05 adds)

Each term of D depends on one well. A change of well z therefore changes one term of the minimum and no other.

State per pair: the base term; up to two exact current values (z_i, v_i); and `floor`, a lower bound on every well
term that is not listed.

- Edit of a listed well: replace its value with the new term, computed in O(1).
- Edit of an unlisted well: compute the new term; insert it. A value pushed out of the two slots lowers `floor` to it.
- The pair is resolved exactly when min(base, v_1) <= floor. Otherwise rescan that pair over all wells.

Invariant: listed values are exact for the current generation and `floor` bounds the rest, so a resolved value is D.
It holds under any net change set, including edits seen late, because every changed well is re-evaluated.
A pure decrease never unresolves a pair.

Lazy form: let u be the k-th smallest of the pairs' current upper values min(base, v_1). The k-th distance is at
most u. An unresolved pair with floor > u is certainly outside the top k and need not be rescanned.

Selector: when the unresolved pairs times the number of wells exceeds a multiple of the vertex count, one front
pass from p recomputes every pair exactly (floor := value).

Contrast with Pass III's transport: D' >= max(a D, min(D, H_Delta)) keeps only a bound, so a changed winner costs a
rescan. The witness form keeps the identity of the winner and updates it in place. It costs more bytes per pair.

## D2. Immunity, and why it does not validate caches

Premise: F(l, m, theta) >= l. In the direct branch F = hypot(l, W theta) >= l. In the warped branch J0 > m means
theta > m l / (W sqrt(W^2 - m^2)), so with r = m/W: F > l (r^2 / sqrt(1-r^2) + sqrt(1-r^2)) = l / sqrt(1-r^2) >= l.

Hence if d(p,z) > D_k (the current k-th distance), every term through z is at least d(p,z) > D_k, before and after
the edit: the top k cannot change. The premise says nothing about stored values of candidates outside the top k.
Those may now be stale, and a later edit can promote one. The negative control `unsound_immunity` advances the
cache cursor on an immune edit and returns wrong rankings.

## D3. Exterior portal front

For r a tree vertex and p, q in subtree(r), a well z outside the subtree has d(p,z) + d(z,q) = d(p,r) + d(r,q) + 2 d(r,z).
So exterior wells act on the subtree only through the Pareto front of (2 d(r,z), w_z), and
D = min(D_internal, front evaluated at base length d(p,r) + d(r,q)).
It stays exact when the subtree is reattached or the exterior is edited, after recomputing the front only.

## D4. Order certificates for route dominance

With base = min well, a route's cost is the minimum over a multiplier J in [0, base] of
J theta + sum l_i f(w_i), where f(w) = sqrt(1 - (J/w)^2) is increasing and concave in w.

- warp tail: m_A <= m_B and, for every level t, the length of A at warp >= t is at most that of B.
- increasing concave order: m_A <= m_B, length_A <= length_B and sum l min(w - m_A, t) over A at most that over B
  for every breakpoint t.

Either implies D_A(theta) <= D_B(theta) for all theta. Both are sufficient, not necessary.
`warp_tail_f64` and `concave_order_f64` are outward-rounded forms; they refuse equality cases that are not exact.

## D5. Angle interval from the Phoenix codec

The codec stores a per-row scale chosen so that x . x_hat = 1 for unit x. Then e = x_hat - x is orthogonal to x.
For unit q with s = q . x and t = q . x_hat: (t - s) = q . e = q_perp . e, so (t - s)^2 <= |e|^2 (1 - s^2).
With r = |e|:  s in [ t - r sqrt(1 + r^2 - t^2), t + r sqrt(1 + r^2 - t^2) ] / (1 + r^2).
This needs one stored number per row (r), and holds in the codec's rotated basis up to f32 rounding (slack added).

## D6. Recruited anchor on a two-level corpus tree

With tree = root -> resource -> row, an anchor recruited as the nearest row by angle, and any monotone metric
product hypot(d, W theta): the anchor row has d = 0 and the smallest theta, and every row of every other resource
has the same d. Resource ranking by best row is therefore identical to ranking by angle. Such a construction can
change nothing on this corpus; structure between resources is needed for it to act.
