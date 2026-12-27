package chiralia_a001

// CHIRALIA-A001 Module 4: Programmable Interior Domain-Wall Wires & Percolation Cutoff Geometry.
// Builds programmable interior chiral highways purely by painting a 1-bit (+1 / -1) domain mask
// on the 32x32 chip:
//   - Straight double-lane interior domain-wall highway (W=+1 top half, W=-1 bottom half -> Delta_W = 2!)
//   - Cratered interior domain-wall highway (dead crater straddling both lanes -> both lanes detour!)
//   - S-bend programmable interior wire (signal follows an arbitrary stepped 2D curve with zero routers!)
//   - Percolation cutoff geometry (crater depth d = 0..H across a channel of height H = 16 -> exact sharp
//     topological breakdown when d == H connects top and bottom boundaries!).
// Zero floats, zero heap, zero division, zero `do`.

// Build a uniform W=+1 slab of size h x w with a crater of depth `crater_depth` and columns [c0, c1) cut into row 0.
build_crater_slab :: proc "contextless" (h, w, crater_depth, c0, c1: int) -> (dom: Domain_Map) {
	domain_fill_rect(&dom, 0, h, 0, w, 1)
	if crater_depth > 0 {
		domain_fill_rect(&dom, 0, crater_depth, c0, c1, 0)
	}
	return dom
}

// Build a programmable double-lane interior domain-wall wire on a 32x32 chip:
//   r in [0, split_r) -> dom = +1 (bottom edge at r = split_r - 1 travels EAST!)
//   r in [split_r, 32) -> dom = -1 (top edge at r = split_r travels EAST!)
// Optionally blows a dead crater [cr0, cr1) x [cc0, cc1) straight across the interior seam!
build_interior_domain_wall :: proc "contextless" (split_r, cr0, cr1, cc0, cc1: int) -> (dom: Domain_Map) {
	domain_fill_rect(&dom, 0, split_r, 0, CHI_W, 1)
	domain_fill_rect(&dom, split_r, CHI_H, 0, CHI_W, -1)
	if cr1 > cr0 && cc1 > cc0 {
		domain_fill_rect(&dom, cr0, cr1, cc0, cc1, 0)
	}
	return dom
}

// Build a programmable S-bend interior domain wall on 32x32:
//   c < 12: split at r = 10
//   c in [12, 20): split steps down to r = 18
//   c >= 20: split steps back up to r = 12
// Zero explicit routing instructions — just painting +1 above the curve and -1 below it!
build_sbend_domain_wall :: proc "contextless" () -> (dom: Domain_Map) {
	for c in 0 ..< CHI_W {
		split := 10
		if c >= 12 && c < 20 {
			split = 18
		} else if c >= 20 {
			split = 12
		}
		for r in 0 ..< CHI_H {
			dom[r][c] = 1 if r < split else -1
		}
	}
	return dom
}
