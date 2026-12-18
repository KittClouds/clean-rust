package thist_space

import "core:math"
import "core:mem"

// Organs 1-2 - Moving-Forest parent-relative frames in SO+(1,m).
//
// Coordinates live on the unit hyperboloid <X,X>_L = -1 with J = diag(-1,+1,...,+1) and the
// origin (1,0,...,0). Curvature is -c with k = sqrt(c): a geodesic of length l is a boost of
// rapidity k*l and every distance is (1/k) acosh(-<X,Y>_L).
//
// Each non-root node v stores the edge isometry G_v (parent frame <- child frame):
//   G = B(v,l) diag(1,R),  B(v,l) = [[t, s v^T], [s v, I + (t-1) v v^T]],  t = cosh(kl), s = sinh(kl)
// together with l and the incoming direction v. G^-1 = J G^T J.
//
// frame_distance resolves the lowest common ancestor symbolically (SoA parents, depth, binary
// lifting). The root-to-LCA prefix cancels before any floating-point operation; only the two
// residual chains G(a<-x), G(a<-y) are composed, with a per-product rounding bound and the
// Lorentz residual of every matrix used. Near cancellation or overflow the stable chord
//   d = (2/k) asinh( hypot( sinh(k(h_x-h_y)/2), sqrt(sinh kh_x) sqrt(sinh kh_y) ||u-v||/2 ) )
// replaces acosh and used_stable_fallback is set.

MAX_LOG :: 16

Frame_Error :: enum u8 {
	None,
	Bad_Dimension,
	Bad_Curvature,
	Capacity,
	Bad_Node,
	Root_Move,
	Cycle,
	Bad_Direction,
	Bad_Rotation,
	Bad_Length,
	Not_SO_Plus,
	Non_Finite,
}

Forest :: struct {
	k:          f64,
	m:          int,
	count:      int,
	cap:        int,
	parent:     []i32,
	depth:      []i32,
	up:         [][MAX_LOG]i32,
	first_kid:  []i32,
	next_sib:   []i32,
	tin:         []i32,
	tout:        []i32,
	euler_order: []i32,
	euler_valid: bool,
	ell:        []f64,
	dir:        []Dir,
	G:          []Mat,
	lor_res:    []f64, // max |G^T J G - J| of the stored edge matrix
	anchor:     []Vec, // attached local coordinates of the node's point (origin by default)
	scratch:    []i32,
	stamp:      Three_Cursor_Stamp,
	gauge_rev:  u64,
	edges_mutated: u64,
	allocator:  mem.Allocator,
}

mat_identity :: proc "contextless" () -> (r: Mat) {
	for i in 0 ..< LORENTZ_N do r[i][i] = 1
	return r
}

vec_origin :: proc "contextless" () -> (r: Vec) {
	r[0] = 1
	return r
}

rot_identity :: proc "contextless" () -> (r: Rot) {
	for i in 0 ..< MAX_HYP_DIM do r[i][i] = 1
	return r
}

@(private)
jsign :: #force_inline proc "contextless" (i: int) -> f64 {
	return i == 0 ? -1.0 : 1.0
}

lorentz_inner :: #force_inline proc "contextless" (a, b: ^Vec, n: int) -> f64 {
	s := -a[0] * b[0]
	for i in 1 ..< n do s += a[i] * b[i]
	return s
}

mat_mul :: proc "contextless" (a, b: ^Mat, n: int) -> (r: Mat) {
	for i in 0 ..< n {
		for j in 0 ..< n {
			s := 0.0
			for l in 0 ..< n do s += a[i][l] * b[l][j]
			r[i][j] = s
		}
	}
	for i in n ..< LORENTZ_N do r[i][i] = 1
	return r
}

mat_vec :: #force_inline proc "contextless" (a: ^Mat, v: ^Vec, n: int) -> (r: Vec) {
	for i in 0 ..< n {
		s := 0.0
		for j in 0 ..< n do s += a[i][j] * v[j]
		r[i] = s
	}
	return r
}

// G^-1 = J G^T J
lorentz_inverse :: proc "contextless" (g: ^Mat, n: int) -> (r: Mat) {
	for i in 0 ..< n {
		for j in 0 ..< n {
			r[i][j] = jsign(i) * jsign(j) * g[j][i]
		}
	}
	for i in n ..< LORENTZ_N do r[i][i] = 1
	return r
}

// max |G^T J G - J|
lorentz_residual :: proc "contextless" (g: ^Mat, n: int) -> f64 {
	worst := 0.0
	for i in 0 ..< n {
		for j in 0 ..< n {
			s := 0.0
			for l in 0 ..< n do s += g[l][i] * jsign(l) * g[l][j]
			want := i == j ? jsign(i) : 0.0
			worst = max(worst, abs(s - want))
		}
	}
	return worst
}

// Determinant by Gaussian elimination with partial pivoting (validation only).
mat_det :: proc "contextless" (g: ^Mat, n: int) -> f64 {
	a := g^
	det := 1.0
	for c in 0 ..< n {
		p := c
		for r in c + 1 ..< n {
			if abs(a[r][c]) > abs(a[p][c]) do p = r
		}
		if a[p][c] == 0 do return 0
		if p != c {
			a[p], a[c] = a[c], a[p]
			det = -det
		}
		det *= a[c][c]
		for r in c + 1 ..< n {
			f := a[r][c] / a[c][c]
			for l in c ..< n do a[r][l] -= f * a[c][l]
		}
	}
	return det
}

@(private)
dir_valid :: proc "contextless" (d: ^Dir, m: int) -> bool {
	s := 0.0
	for i in 0 ..< m {
		if !is_finite_f64(d[i]) do return false
		s += d[i] * d[i]
	}
	return abs(s - 1) <= 1.0e-12
}

@(private)
rot_valid :: proc "contextless" (r: ^Rot, m: int) -> bool {
	for i in 0 ..< m {
		for j in 0 ..< m {
			s := 0.0
			for l in 0 ..< m do s += r[l][i] * r[l][j]
			want := i == j ? 1.0 : 0.0
			if !(abs(s - want) <= 1.0e-12) do return false
		}
	}
	g: Mat
	for i in 0 ..< m do for j in 0 ..< m do g[i][j] = r[i][j]
	return mat_det(&g, m) > 0
}

// G = B(v, l) diag(1, R)
edge_matrix :: proc "contextless" (k: f64, m: int, ell: f64, v: ^Dir, R: ^Rot) -> (G: Mat) {
	n := m + 1
	t := math.cosh(k * ell)
	s := math.sinh(k * ell)
	B: Mat
	B[0][0] = t
	for i in 0 ..< m {
		B[0][1 + i] = s * v[i]
		B[1 + i][0] = s * v[i]
		for j in 0 ..< m {
			B[1 + i][1 + j] = (i == j ? 1.0 : 0.0) + (t - 1) * v[i] * v[j]
		}
	}
	for a in 0 ..< n {
		G[a][0] = B[a][0]
		for j in 0 ..< m {
			acc := 0.0
			for i in 0 ..< m do acc += B[a][1 + i] * R[i][j]
			G[a][1 + j] = acc
		}
	}
	for i in n ..< LORENTZ_N do G[i][i] = 1
	return G
}

// Recover (l, v) from an edge matrix: G e0 = (cosh kl, sinh kl v).
edge_decompose :: proc "contextless" (k: f64, m: int, G: ^Mat, prev: Dir) -> (ell: f64, v: Dir) {
	r := 0.0
	for i in 0 ..< m do r = math.hypot(r, G[1 + i][0])
	ell = math.asinh(r) / k
	if r > 0 {
		for i in 0 ..< m do v[i] = G[1 + i][0] / r
	} else {
		v = prev
	}
	return ell, v
}

forest_init :: proc(f: ^Forest, m: int, k: f64, cap: int, allocator := context.allocator) -> Frame_Error {
	if m != 2 && m != 4 && m != 8 do return .Bad_Dimension
	if !(k > 0) || !is_finite_f64(k) do return .Bad_Curvature
	if cap <= 0 do return .Capacity
	f^ = {}
	f.k = k
	f.m = m
	f.cap = cap
	f.allocator = allocator
	f.parent = make([]i32, cap, allocator)
	f.depth = make([]i32, cap, allocator)
	f.up = make([][MAX_LOG]i32, cap, allocator)
	f.first_kid = make([]i32, cap, allocator)
	f.next_sib = make([]i32, cap, allocator)
	f.tin = make([]i32, cap, allocator)
	f.tout = make([]i32, cap, allocator)
	f.euler_order = make([]i32, cap, allocator)
	f.ell = make([]f64, cap, allocator)
	f.dir = make([]Dir, cap, allocator)
	f.G = make([]Mat, cap, allocator)
	f.lor_res = make([]f64, cap, allocator)
	f.anchor = make([]Vec, cap, allocator)
	f.scratch = make([]i32, cap, allocator)
	return .None
}

forest_destroy :: proc(f: ^Forest) {
	a := f.allocator
	delete(f.parent, a)
	delete(f.depth, a)
	delete(f.up, a)
	delete(f.first_kid, a)
	delete(f.next_sib, a)
	delete(f.tin, a)
	delete(f.tout, a)
	delete(f.euler_order, a)
	delete(f.ell, a)
	delete(f.dir, a)
	delete(f.G, a)
	delete(f.lor_res, a)
	delete(f.anchor, a)
	delete(f.scratch, a)
	f^ = {}
}

@(private)
node_ok :: #force_inline proc "contextless" (f: ^Forest, v: i32) -> bool {
	return v >= 0 && int(v) < f.count
}

@(private)
set_lifting :: proc "contextless" (f: ^Forest, v: i32) {
	p := f.parent[v]
	if p < 0 {
		f.depth[v] = 0
		for j in 0 ..< MAX_LOG do f.up[v][j] = v
		return
	}
	f.depth[v] = f.depth[p] + 1
	f.up[v][0] = p
	for j in 1 ..< MAX_LOG {
		f.up[v][j] = f.up[f.up[v][j - 1]][j - 1]
	}
}

forest_add_root :: proc "contextless" (f: ^Forest) -> (i32, Frame_Error) {
	if f.count >= f.cap do return -1, .Capacity
	v := i32(f.count)
	f.count += 1
	f.parent[v] = -1
	f.first_kid[v] = -1
	f.next_sib[v] = -1
	f.ell[v] = 0
	f.dir[v] = {}
	f.G[v] = mat_identity()
	f.lor_res[v] = 0
	f.anchor[v] = vec_origin()
	set_lifting(f, v)
	f.euler_valid = false
	return v, .None
}

@(private)
check_edge :: proc "contextless" (f: ^Forest, ell: f64, v: ^Dir, R: ^Rot) -> Frame_Error {
	if !(ell >= 0) || !is_finite_f64(ell) do return .Bad_Length
	if !dir_valid(v, f.m) do return .Bad_Direction
	if !rot_valid(R, f.m) do return .Bad_Rotation
	if !is_finite_f64(math.cosh(f.k * ell)) do return .Non_Finite
	return .None
}

@(private)
link_child :: proc "contextless" (f: ^Forest, p, v: i32) {
	f.next_sib[v] = f.first_kid[p]
	f.first_kid[p] = v
}

@(private)
unlink_child :: proc "contextless" (f: ^Forest, p, v: i32) {
	if f.first_kid[p] == v {
		f.first_kid[p] = f.next_sib[v]
	} else {
		c := f.first_kid[p]
		for c >= 0 {
			if f.next_sib[c] == v {
				f.next_sib[c] = f.next_sib[v]
				break
			}
			c = f.next_sib[c]
		}
	}
	f.next_sib[v] = -1
}

forest_add_child :: proc "contextless" (f: ^Forest, p: i32, ell: f64, v: Dir, R: Rot) -> (i32, Frame_Error) {
	if !node_ok(f, p) do return -1, .Bad_Node
	if f.count >= f.cap do return -1, .Capacity
	vv, rr := v, R
	if e := check_edge(f, ell, &vv, &rr); e != .None do return -1, e
	c := i32(f.count)
	f.count += 1
	f.parent[c] = p
	f.first_kid[c] = -1
	f.next_sib[c] = -1
	link_child(f, p, c)
	f.ell[c] = ell
	f.dir[c] = vv
	f.G[c] = edge_matrix(f.k, f.m, ell, &vv, &rr)
	f.lor_res[c] = lorentz_residual(&f.G[c], f.m + 1)
	f.anchor[c] = vec_origin()
	set_lifting(f, c)
	f.euler_valid = false
	return c, .None
}

// Rebuild preorder subtree intervals without allocation. DFS preorder makes each subtree a
// contiguous interval; the reverse pass computes inclusive tout values from child intervals.
forest_rebuild_euler :: proc "contextless" (f: ^Forest) -> bool {
	if f == nil || f.count < 0 || f.count > f.cap || len(f.tin) < f.count || len(f.tout) < f.count ||
	   len(f.euler_order) < f.count || len(f.scratch) < f.count {
		return false
	}
	clock := 0
	for root in 0 ..< f.count {
		if f.parent[root] >= 0 do continue
		sp := 1
		f.scratch[0] = i32(root)
		for sp > 0 {
			sp -= 1
			v := f.scratch[sp]
			f.tin[v] = i32(clock)
			f.euler_order[clock] = v
			clock += 1
			child := f.first_kid[v]
			for child >= 0 {
				if sp >= f.count do return false
				f.scratch[sp] = child
				sp += 1
				child = f.next_sib[child]
			}
		}
	}
	if clock != f.count do return false
	for i := clock-1; i >= 0; i -= 1 {
		v := f.euler_order[i]
		last := f.tin[v]
		child := f.first_kid[v]
		for child >= 0 {
			last = max(last, f.tout[child])
			child = f.next_sib[child]
		}
		f.tout[v] = last
	}
	f.euler_valid = true
	return true
}

forest_is_ancestor :: #force_inline proc "contextless" (f: ^Forest, ancestor, node: i32) -> bool {
	if f == nil || !f.euler_valid || ancestor < 0 || node < 0 || int(ancestor) >= f.count || int(node) >= f.count do return false
	return f.tin[ancestor] <= f.tin[node] && f.tin[node] <= f.tout[ancestor]
}

forest_lca :: proc "contextless" (f: ^Forest, x, y: i32) -> i32 {
	a, b := x, y
	if f.depth[a] < f.depth[b] do a, b = b, a
	diff := f.depth[a] - f.depth[b]
	for j in 0 ..< MAX_LOG {
		if (diff >> uint(j)) & 1 != 0 do a = f.up[a][j]
	}
	if a == b do return a
	for j := MAX_LOG - 1; j >= 0; j -= 1 {
		if f.up[a][j] != f.up[b][j] {
			a = f.up[a][j]
			b = f.up[b][j]
		}
	}
	return f.up[a][0]
}

@(private)
vec_inf_norm :: #force_inline proc "contextless" (v: ^Vec, n: int) -> f64 {
	s := 0.0
	for i in 0 ..< n do s = max(s, abs(v[i]))
	return s
}

@(private)
vec_l1_norm :: #force_inline proc "contextless" (v: ^Vec, n: int) -> f64 {
	s := 0.0
	for i in 0 ..< n do s += abs(v[i])
	return s
}

// Point of node x expressed in the frame of its ancestor a, with an absolute error bound.
@(private)
residual_chain :: proc "contextless" (f: ^Forest, x, a: i32, n: int) -> (v: Vec, abs_err: f64, local_sum: f64) {
	v = f.anchor[x]
	g := gamma_n(n)
	node := x
	for node != a {
		G := &f.G[node]
		r: Vec
		round := 0.0
		gnorm := 0.0
		for i in 0 ..< n {
			s := 0.0
			sa := 0.0
			rowabs := 0.0
			for j in 0 ..< n {
				p := G[i][j] * v[j]
				s += p
				sa += abs(p)
				rowabs += abs(G[i][j])
			}
			r[i] = s
			round = max(round, sa)
			gnorm = max(gnorm, rowabs)
		}
		vin := vec_inf_norm(&v, n)
		rnd := g * round + f.lor_res[node] * vin * f64(n)
		abs_err = gnorm * abs_err + rnd
		rn := vec_inf_norm(&r, n)
		if rn > 0 do local_sum += rnd / rn
		v = r
		node = f.parent[node]
	}
	return v, abs_err, local_sum
}

@(private)
vec_finite :: proc "contextless" (v: ^Vec, n: int) -> bool {
	for i in 0 ..< n do if !is_finite_f64(v[i]) do return false
	return true
}

// Stable chord distance between two hyperboloid points expressed in one frame (unit curvature).
@(private)
chord_distance :: proc "contextless" (X, Y: ^Vec, n: int) -> (d: f64, s_arg: f64) {
	rx, ry := 0.0, 0.0
	for i in 1 ..< n {
		rx = math.hypot(rx, X[i])
		ry = math.hypot(ry, Y[i])
	}
	hx := math.asinh(rx)
	hy := math.asinh(ry)
	du := 0.0
	if rx > 0 && ry > 0 {
		for i in 1 ..< n do du = math.hypot(du, X[i] / rx - Y[i] / ry)
	}
	a := math.sinh(0.5 * (hx - hy))
	b := math.sqrt(rx) * math.sqrt(ry) * du * 0.5
	s_arg = math.hypot(a, b)
	return 2 * math.asinh(s_arg), s_arg
}

FALLBACK_CANCEL_RATIO :: 65536.0 // (|X0 Y0| + sum |Xi Yi|) / Q above this switches to the chord
FALLBACK_NEAR         :: 1.0 / 1024.0 // Q - 1 below this switches to the chord

@(private)
distance_from_vectors :: proc "contextless" (X, Y: ^Vec, ex, ey: f64, n: int, k: f64, env: ^Error_Envelope) -> (f64, Lookup_Status) {
	if !vec_finite(X, n) || !vec_finite(Y, n) do return 0, .Invalid_State
	Q := X[0] * Y[0]
	mag := abs(X[0] * Y[0])
	for i in 1 ..< n {
		p := X[i] * Y[i]
		Q -= p
		mag += abs(p)
	}
	dQ := ex * vec_l1_norm(Y, n) + ey * vec_l1_norm(X, n) + gamma_n(n) * mag
	use_chord := !is_finite_f64(Q) || !is_finite_f64(mag) || Q - 1 < FALLBACK_NEAR || mag > FALLBACK_CANCEL_RATIO * Q
	d: f64
	if !use_chord {
		d = math.acosh(max(1.0, Q)) / k
		sq := math.sqrt((Q - 1) * (Q + 1))
		env.distance_error_bound = dQ / sq / k + 4 * U64_ROUNDOFF * d
	} else {
		dc, s := chord_distance(X, Y, n)
		if !is_finite_f64(dc) do return 0, .Invalid_State
		d = dc / k
		env.used_stable_fallback = true
		// first-order: perturbation of unit directions and radii by the vector errors
		rx := math.sqrt(max(0.0, X[0] * X[0] - 1))
		ry := math.sqrt(max(0.0, Y[0] * Y[0] - 1))
		rel := 0.0
		if rx > 0 do rel += ex / rx
		if ry > 0 do rel += ey / ry
		ds := (s + math.sqrt(rx * ry)) * (rel + 8 * U64_ROUNDOFF) + ex + ey
		env.distance_error_bound = 2 * ds / math.sqrt(1 + s * s) / k + 8 * U64_ROUNDOFF * d
	}
	env.conditioned = env.distance_error_bound <= CONDITIONED_REL * max(1.0, d)
	return d, .Present
}

// Distance between the points of nodes x and y (their anchors), symbolic LCA first.
frame_distance :: proc "contextless" (f: ^Forest, x, y: i32) -> (d: f64, env: Error_Envelope, status: Lookup_Status) {
	if !node_ok(f, x) || !node_ok(f, y) do return 0, {}, .Invalid_State
	n := f.m + 1
	a := forest_lca(f, x, y)
	X, ex, lx := residual_chain(f, x, a, n)
	Y, ey, ly := residual_chain(f, y, a, n)
	env.local_error_sum = lx + ly
	d, status = distance_from_vectors(&X, &Y, ex, ey, n, f.k, &env)
	return d, env, status
}

// Distance between explicit local points attached at nodes x and y.
frame_distance_points :: proc "contextless" (f: ^Forest, x: i32, px: Vec, y: i32, py: Vec) -> (d: f64, env: Error_Envelope, status: Lookup_Status) {
	if !node_ok(f, x) || !node_ok(f, y) do return 0, {}, .Invalid_State
	saved_x, saved_y := f.anchor[x], f.anchor[y]
	f.anchor[x] = px
	f.anchor[y] = py
	d, env, status = frame_distance(f, x, y)
	f.anchor[x] = saved_x
	f.anchor[y] = saved_y
	return d, env, status
}

// Global coordinates by full composition from the root (naive control; no LCA cancellation).
frame_global_naive :: proc "contextless" (f: ^Forest, x: i32) -> Vec {
	n := f.m + 1
	v := f.anchor[x]
	node := x
	for f.parent[node] >= 0 {
		v = mat_vec(&f.G[node], &v, n)
		node = f.parent[node]
	}
	return v
}

naive_global_distance :: proc "contextless" (f: ^Forest, x, y: i32) -> f64 {
	n := f.m + 1
	X := frame_global_naive(f, x)
	Y := frame_global_naive(f, y)
	Q := -lorentz_inner(&X, &Y, n)
	return math.acosh(max(1.0, Q)) / f.k
}

// Exact additive tree distance along the unique path (edge lengths summed in path order).
weighted_lca_distance :: proc "contextless" (f: ^Forest, x, y: i32) -> (f64, Lookup_Status) {
	if !node_ok(f, x) || !node_ok(f, y) do return 0, .Invalid_State
	a := forest_lca(f, x, y)
	s := 0.0
	v := x
	for v != a {
		s += f.ell[v]
		v = f.parent[v]
	}
	t := 0.0
	v = y
	for v != a {
		t += f.ell[v]
		v = f.parent[v]
	}
	return s + t, .Present
}

// ---------------------------------------------------------------- mutation

// Atomic subtree relocation. Every check runs before the first write: a rejected call
// leaves the forest bit-identical. Exactly one attachment edge changes; internal-subtree
// and stationary pair distances are preserved because no other edge matrix is touched.
cut_and_link :: proc "contextless" (f: ^Forest, s: i32, new_parent: i32, ell: f64, v: Dir, R: Rot) -> Frame_Error {
	if !node_ok(f, s) || !node_ok(f, new_parent) do return .Bad_Node
	if f.parent[s] < 0 do return .Root_Move
	if new_parent == s do return .Cycle
	// cycle: new_parent must not lie inside subtree(s)
	w := new_parent
	for w >= 0 {
		if w == s do return .Cycle
		w = f.parent[w]
	}
	vv, rr := v, R
	if e := check_edge(f, ell, &vv, &rr); e != .None do return e
	G := edge_matrix(f.k, f.m, ell, &vv, &rr)
	res := lorentz_residual(&G, f.m + 1)
	for i in 0 ..< f.m + 1 do for j in 0 ..< f.m + 1 do if !is_finite_f64(G[i][j]) do return .Non_Finite
	// depth bound check for the lifting table (2^MAX_LOG levels)
	// (subtree height + new depth) - computed without mutation
	f.scratch[0] = s
	sp := 1
	max_rel := i32(0)
	base := f.depth[s]
	for sp > 0 {
		sp -= 1
		u := f.scratch[sp]
		max_rel = max(max_rel, f.depth[u] - base)
		c := f.first_kid[u]
		for c >= 0 {
			f.scratch[sp] = c
			sp += 1
			c = f.next_sib[c]
		}
	}
	if int(f.depth[new_parent]) + 1 + int(max_rel) >= (1 << MAX_LOG) do return .Capacity

	// ---- commit (no failure possible past this line)
	unlink_child(f, f.parent[s], s)
	f.parent[s] = new_parent
	link_child(f, new_parent, s)
	f.ell[s] = ell
	f.dir[s] = vv
	f.G[s] = G
	f.lor_res[s] = res
	// LCA metadata for the moved subtree, parents before children
	f.scratch[0] = s
	sp = 1
	for sp > 0 {
		sp -= 1
		u := f.scratch[sp]
		set_lifting(f, u)
		c := f.first_kid[u]
		for c >= 0 {
			f.scratch[sp] = c
			sp += 1
			c = f.next_sib[c]
		}
	}
	f.stamp.bound_transport_rev += 1
	f.edges_mutated += 1
	f.euler_valid = false
	if !forest_rebuild_euler(f) do return .Capacity
	return .None
}

relocate_subtree :: cut_and_link

// Is H in SO+(1,m)? (Lorentz residual, time orientation, det +1)
is_so_plus :: proc "contextless" (H: ^Mat, n: int) -> bool {
	for i in 0 ..< n do for j in 0 ..< n do if !is_finite_f64(H[i][j]) do return false
	if lorentz_residual(H, n) > 1.0e-12 do return false
	if !(H[0][0] >= 1) do return false
	return mat_det(H, n) > 0
}

// Passive gauge at node v: the frame of v changes by H_v. Its own edge becomes G_v H_v
// (H_parent = I), every child edge becomes H_v^-1 G_c, and the attached local point of v is
// re-expressed as H_v^-1 p. Every distance is invariant; the tree is not relocated.
apply_passive_gauge :: proc "contextless" (f: ^Forest, v: i32, H: Mat) -> Frame_Error {
	if !node_ok(f, v) do return .Bad_Node
	n := f.m + 1
	HH := H
	if !is_so_plus(&HH, n) do return .Not_SO_Plus
	Hinv := lorentz_inverse(&HH, n)
	if f.parent[v] >= 0 {
		G := mat_mul(&f.G[v], &HH, n)
		f.G[v] = G
		f.lor_res[v] = lorentz_residual(&f.G[v], n)
		f.ell[v], f.dir[v] = edge_decompose(f.k, f.m, &f.G[v], f.dir[v])
	}
	c := f.first_kid[v]
	for c >= 0 {
		G := mat_mul(&Hinv, &f.G[c], n)
		f.G[c] = G
		f.lor_res[c] = lorentz_residual(&f.G[c], n)
		f.ell[c], f.dir[c] = edge_decompose(f.k, f.m, &f.G[c], f.dir[c])
		c = f.next_sib[c]
	}
	f.anchor[v] = mat_vec(&Hinv, &f.anchor[v], n)
	f.gauge_rev += 1
	return .None
}

// ---------------------------------------------------------------- Sarkar placement

@(private)
rotate_in_plane :: proc "contextless" (a: Dir, m: int, angle: f64) -> (r: Dir) {
	// companion direction w orthogonal to a inside span(e1, e2) or the first usable axis
	w: Dir
	if m >= 2 {
		w[0] = -a[1]
		w[1] = a[0]
		nw := math.hypot(w[0], w[1])
		if nw < 1.0e-8 {
			w = {}
			w[2 % m] = 1
		} else {
			w[0] /= nw
			w[1] /= nw
		}
		// Gram-Schmidt against a
		dp := 0.0
		for i in 0 ..< m do dp += w[i] * a[i]
		nn := 0.0
		for i in 0 ..< m {
			w[i] -= dp * a[i]
			nn += w[i] * w[i]
		}
		nn = math.sqrt(nn)
		for i in 0 ..< m do w[i] /= nn
	}
	c := math.cos(angle)
	s := math.sin(angle)
	for i in 0 ..< m do r[i] = c * a[i] + s * w[i]
	nr := 0.0
	for i in 0 ..< m do nr += r[i] * r[i]
	nr = math.sqrt(nr)
	for i in 0 ..< m do r[i] /= nr
	return r
}

// Sarkar parent-centred placement of a tree given by parents (parents[0] = -1, parents[i] < i).
// Siblings are equally spaced around the reserved incoming parent ray; the sibling distance is
// (2/k) asinh(sinh(k l) sin(theta/2)). Every edge has length `scale` and R = I.
sarkar_build :: proc "contextless" (f: ^Forest, parents: []i32, scale: f64) -> Frame_Error {
	if len(parents) == 0 || parents[0] != -1 do return .Bad_Node
	if len(parents) > f.cap do return .Capacity
	f.count = 0
	_, e0 := forest_add_root(f)
	if e0 != .None do return e0
	// child rank among siblings and sibling counts
	for i in 1 ..< len(parents) {
		p := parents[i]
		if p < 0 || int(p) >= i do return .Bad_Node
		nkids := 0
		rank := 0
		for j in 1 ..< len(parents) {
			if parents[j] == p {
				if j < i do rank += 1
				nkids += 1
			}
		}
		d: Dir
		if p == 0 {
			first: Dir
			first[0] = 1
			d = rotate_in_plane(first, f.m, 2 * math.PI * f64(rank) / f64(nkids))
		} else {
			back: Dir
			for l in 0 ..< f.m do back[l] = -f.dir[p][l]
			d = rotate_in_plane(back, f.m, 2 * math.PI * f64(rank + 1) / f64(nkids + 1))
		}
		_, e := forest_add_child(f, p, scale, d, rot_identity())
		if e != .None do return e
	}
	return .None
}

sarkar_sibling_distance :: proc "contextless" (k, ell, theta: f64) -> f64 {
	return 2 / k * math.asinh(math.sinh(k * ell) * math.sin(0.5 * theta))
}
