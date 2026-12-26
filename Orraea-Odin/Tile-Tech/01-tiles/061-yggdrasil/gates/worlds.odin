package gates

import ygg "../src"

// Deterministic inputs. The oracle rebuilds all of them from the same seeds.

SEED :: u64(20261223)

Rng :: struct { state: u64 }

next :: proc(r: ^Rng) -> u64 {
	r.state += 0x9E37_79B9_7F4A_7C15
	return ygg.mix64(r.state)
}

below :: proc(r: ^Rng, n: int) -> int { return int((next(r) >> 32) * u64(n) >> 32) }

between :: proc(r: ^Rng, lo, hi: int) -> int { return lo + below(r, hi - lo + 1) }

World :: enum u8 { Clustered, Diffuse, Duplicates, All_Identical }

N       :: 1024
GROUPS  :: 16
PER     :: 64
TOP     :: 10

Scene :: struct {
	points:  ygg.Points,
	queries: []i32,
	asked:   int,
}

// Four far centres with four nearer ones around each, `spread` around those. With `mixed`, every coordinate of a query
// comes from a different cluster, so it lies near none.
scene_make :: proc(world: World, dim: int, seed: u64, spread := 12, mixed := false) -> (s: Scene) {
	r := Rng{seed}
	s.asked = 16 if world == .All_Identical else 64
	s.points = {make([]i32, N * dim), N, dim}
	s.queries = make([]i32, s.asked * dim)
	centres := make([]i32, GROUPS * dim)
	defer delete(centres)
	switch world {
	case .Clustered:
		far := make([]i32, 4 * dim)
		defer delete(far)
		for &x in far { x = -32 if below(&r, 2) == 0 else 32 }
		for g in 0..<GROUPS { for j in 0..<dim { centres[g * dim + j] = far[(g >> 2) * dim + j] + (-20 if below(&r, 2) == 0 else 20) } }
		for i in 0..<N { for j in 0..<dim { s.points.coords[i * dim + j] = centres[(i >> 6) * dim + j] + i32(between(&r, -spread, spread)) } }
	case .Diffuse:
		for &x in s.points.coords { x = i32(between(&r, -32, 32)) }
	case .Duplicates:
		for &x in centres { x = i32(between(&r, -32, 32)) }
		for i in 0..<N { copy(ygg.point(s.points, i), centres[(i & 15) * dim:][:dim]) }
	case .All_Identical:
		for &x in s.points.coords { x = 7 }
	}
	for q in 0..<s.asked {
		g := below(&r, GROUPS)
		for &x, j in s.queries[q * dim:][:dim] {
			if mixed { g = below(&r, GROUPS) }
			switch world {
			case .Clustered:     x = centres[g * dim + j] + i32(between(&r, -spread, spread))
			case .Diffuse:       x = i32(between(&r, -32, 32))
			case .Duplicates:    x = centres[g * dim + j] + i32(between(&r, -3, 3))
			case .All_Identical: x = i32(between(&r, -10, 10))
			}
		}
	}
	return s
}

scene_destroy :: proc(s: ^Scene) {
	delete(s.points.coords)
	delete(s.queries)
}
