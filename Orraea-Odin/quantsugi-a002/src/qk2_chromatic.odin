package quantsugi_a002

import qk1 "../../quantsugi-a001/src"
import wv "../../walshveil/src"

// Live walshveil CHROMATIC integration on the Spatial Axis of Q-KINTSUGI:
//   1. Morphogenetic Blueprint Compiler (Engine A):
//      Builds the local-window ambiguity conflict graph (Chebyshev distance <= radius)
//      on a raw multi-colour motif (<= 256 cells), invokes live wv.graph_color(.DSATUR)
//      + wv.color_recolor + wv.schedule_from_coloring, and maps the resulting chromatic
//      classes directly into Q-KINTSUGI's 16 Z[i] lanes (states 1..15) with zero random search.
//   2. Zero-Conflict Fano-MDS Family Scheduler (Engine B):
//      Partitions the 32x32 torus's 1,024 families into 4 parity cosets of 256 families
//      (= wv.MAX_BLOCKS), builds the exact cell-sharing conflict graph inside the 256-family
//      coset, colors it with live wv.graph_color(.DSATUR) + wv.color_recolor, certifies zero
//      clashes + orthogonal Walsh schedule (wv.schedule_from_coloring), and produces
//      lock-free independent color classes for Gauss-Seidel cascading Fano repair.

FANO_COSET_N :: 256 // 16x16 parity coset == wv.MAX_BLOCKS
MAX_FANO_CLASSES :: 64

Chromatic_Compile_Report :: struct {
	motif_cells:     int,
	visual_kinds:    int,
	clique_lower:    int,
	total_states:    int, // excluding background state 0; must be <= 15 for Z[i] 16-lane fit
	clashes:         int,
	walsh_status:    wv.Wv_Status,
	walsh_log_m:     uint,
	walsh_rank:      int,
	fits_16_lanes:   bool,
	recolor_work:    u64,
}

// Compiles a raw ASCII motif (e.g., kintsugi BOWL_FRAMED or CUP_FRAMED) into a <=15-state
// 32x32 Q_Morph_Picture using live walshveil CHROMATIC (DSATUR + recolor + Walsh schedule).
// Visual symbols: '#' = kind 1 (clay), '*' = kind 2 (gold), '=' = kind 3 (frame), '.' = empty (0).
// Two cells of the SAME visual kind within Chebyshev distance <= radius are linked in Wv_Graph
// so every local neighborhood receives distinct hidden states without manual tuning.
qk2_compile_motif_chromatic :: proc "contextless" (
	rows: []string,
	offset_x, offset_y: int,
	radius: int,
	out_pic: ^qk1.Q_Morph_Picture,
	out_rep: ^Chromatic_Compile_Report,
) -> bool {
	out_pic^ = {}
	out_rep^ = {}

	xs: [wv.MAX_BLOCKS]int
	ys: [wv.MAX_BLOCKS]int
	kind: [wv.MAX_BLOCKS]u8
	n := 0
	for row, ry in rows {
		for rx in 0 ..< len(row) {
			k: u8 = 0
			switch row[rx] {
			case '#': k = 1
			case '*': k = 2
			case '=': k = 3
			}
			if k == 0 {
				continue
			}
			if n >= wv.MAX_BLOCKS {
				return false
			}
			xs[n] = rx
			ys[n] = ry
			kind[n] = k
			n += 1
		}
	}
	out_rep.motif_cells = n
	if n == 0 {
		return false
	}

	// Build unified conflict graph across all motif cells:
	//   - Same-kind cells within Chebyshev distance <= radius conflict (local disambiguation).
	//   - Cells of DIFFERENT visual kinds always conflict so their color sets stay strictly disjoint
	//     (preserving exact visual-kind recoverability from internal state).
	g: wv.Wv_Graph
	g.n = n
	for i in 0 ..< n {
		for j in i + 1 ..< n {
			if kind[i] != kind[j] {
				wv.graph_link(&g, i, j)
				continue
			}
			dx := xs[i] - xs[j]
			if dx < 0 { dx = -dx }
			dy := ys[i] - ys[j]
			if dy < 0 { dy = -dy }
			if dx <= radius && dy <= radius {
				wv.graph_link(&g, i, j)
			}
		}
	}

	// Live walshveil CHROMATIC solve: DSATUR + recolor + exact clash check + Walsh schedule.
	col: wv.Wv_Coloring
	wv.graph_color(&g, .DSATUR, &col)
	wv.color_recolor(&g, &col)
	clashes := wv.coloring_clashes(&g, col.color[:n])

	sched: wv.Wv_Label_Schedule
	ws := wv.schedule_from_coloring(&g, &col, &sched)

	kind_mask: u8 = 0
	for i in 0 ..< n {
		kind_mask |= u8(1) << kind[i]
	}
	vk := 0
	for b in u8(1) ..= 3 {
		if (kind_mask >> b) & 1 != 0 {
			vk += 1
		}
	}

	out_rep.visual_kinds = vk
	out_rep.clique_lower = col.lower
	out_rep.total_states = col.colors
	out_rep.clashes = clashes
	out_rep.walsh_status = ws
	out_rep.walsh_log_m = sched.m
	out_rep.walsh_rank = wv.labels_rank(&sched)
	out_rep.recolor_work = col.work
	out_rep.fits_16_lanes = (clashes == 0 && col.colors <= (qk1.LANES - 1))

	if !out_rep.fits_16_lanes {
		return false
	}

	// Embed compiled states 1..col.colors into 32x32 sheet (background remains 0).
	for i in 0 ..< n {
		st := u8(col.color[i] + 1)
		out_pic.cells[qk1.cell_index(offset_x + xs[i], offset_y + ys[i])] = st
	}
	return true
}

// Zero-conflict Chromatic Gauss-Seidel schedule over all 1,024 Fano-MDS families.
// Each class contains families whose 7 SEAT cells are pairwise disjoint (0 write races).
Fano_Chromatic_Schedule :: struct {
	coset_colors:   int,
	coset_lower:    int,
	coset_clashes:  int,
	total_classes:  int, // 4 * coset_colors
	walsh_status:   wv.Wv_Status,
	walsh_log_m:    uint,
	walsh_rank:     int,
	intra_collisions: int, // verified 0 across all 1,024 families
	class_start:    [MAX_FANO_CLASSES + 1]u16,
	order:          [qk1.CELLS]u16, // permutation of 0..1023 grouped by independent color class
}

@(private)
coset_family_id :: #force_inline proc "contextless" (px, py, u: int) -> int {
	// u in 0..255 -> (ux, uy) in 0..15 x 0..15; family (fx, fy) = (2*ux + px, 2*uy + py).
	ux := u & 15
	uy := (u >> 4) & 15
	fx := (ux << 1) | (px & 1)
	fy := (uy << 1) | (py & 1)
	return (fy << qk1.SIDE_SHIFT) | fx
}

// Builds the exact zero-conflict chromatic family schedule using live walshveil CHROMATIC.
qk2_build_fano_chromatic_schedule :: proc "contextless" (out: ^Fano_Chromatic_Schedule) -> bool {
	out^ = {}

	// Build exact cell-sharing conflict graph on coset (0, 0) (256 families == wv.MAX_BLOCKS).
	// Two families u, v in coset (0,0) share a cell iff some SEAT[a] of u equals SEAT[b] of v.
	g: wv.Wv_Graph
	g.n = FANO_COSET_N

	// Map each of the 1,024 cells to the list of coset-(0,0) families touching it.
	cell_owners: [qk1.CELLS][qk1.MEMBERS]u16
	cell_deg: [qk1.CELLS]u8
	for u in 0 ..< FANO_COSET_N {
		f := coset_family_id(0, 0, u)
		for m in 0 ..< qk1.MEMBERS {
			c := qk1.fano_cell_of(f, m)
			deg := cell_deg[c]
			if int(deg) < qk1.MEMBERS {
				cell_owners[c][deg] = u16(u)
				cell_deg[c] = deg + 1
			}
		}
	}
	for c in 0 ..< qk1.CELLS {
		deg := int(cell_deg[c])
		for a in 0 ..< deg {
			for b in a + 1 ..< deg {
				wv.graph_link(&g, int(cell_owners[c][a]), int(cell_owners[c][b]))
			}
		}
	}

	col: wv.Wv_Coloring
	wv.graph_color(&g, .DSATUR, &col)
	wv.color_recolor(&g, &col)
	clashes := wv.coloring_clashes(&g, col.color[:FANO_COSET_N])

	sched: wv.Wv_Label_Schedule
	ws := wv.schedule_from_coloring(&g, &col, &sched)

	out.coset_colors = col.colors
	out.coset_lower = col.lower
	out.coset_clashes = clashes
	out.walsh_status = ws
	out.walsh_log_m = sched.m
	out.walsh_rank = wv.labels_rank(&sched)

	total_classes := col.colors << 2
	if clashes != 0 || ws != .CERTIFIED_EXACT || total_classes > MAX_FANO_CLASSES {
		return false
	}
	out.total_classes = total_classes

	// Emit all 4 parity cosets x col.colors into flat class-grouped permutation `order`.
	cursor := 0
	cls := 0
	for coset in 0 ..< 4 {
		px := coset & 1
		py := (coset >> 1) & 1
		for q in 0 ..< col.colors {
			out.class_start[cls] = u16(cursor)
			for u in 0 ..< FANO_COSET_N {
				if int(col.color[u]) == q {
					out.order[cursor] = u16(coset_family_id(px, py, u))
					cursor += 1
				}
			}
			cls += 1
		}
	}
	out.class_start[total_classes] = u16(cursor)
	if cursor != qk1.CELLS {
		return false
	}

	// Exhaustive verification: assert 0 intra-class cell collisions across all classes!
	seen_stamp: [qk1.CELLS]u16
	for k in 0 ..< total_classes {
		stamp := u16(k + 1)
		a := int(out.class_start[k])
		b := int(out.class_start[k + 1])
		for pos in a ..< b {
			f := int(out.order[pos])
			for m in 0 ..< qk1.MEMBERS {
				c := qk1.fano_cell_of(f, m)
				if seen_stamp[c] == stamp {
					out.intra_collisions += 1
				}
				seen_stamp[c] = stamp
			}
		}
	}
	return out.intra_collisions == 0
}
