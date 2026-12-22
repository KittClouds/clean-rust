package warper_lab

// ── Project ÆON · WARPER-LAB-a001 (`Stages I–V: Selection, Composition, Operator Transport, Reconstruction, Generalization`) ──
// Zero floats. Zero specialist bright-Ocelli imports.
// Zero edits to any of the 26 frozen predecessor roots (incl. jesternomics-a001 & a002).

WL_POLICY_ID :: u32(0xAE03_0001)

Proj_Kind :: enum u8 {
	Pi_And = 0, // pi_g(x) = x & g
	Pi_Or  = 1, // pi_g(x) = x | g
}

Bool_Op :: enum u8 {
	Not  = 0,
	And  = 1,
	Or   = 2,
	Xor  = 3,
	Xnor = 4,
	Nand = 5,
	Nor  = 6,
	Imp  = 7,
}

BOOL_OP_NAMES := [8]string{"NOT", "AND", "OR", "XOR", "XNOR", "NAND", "NOR", "IMP"}
PROJ_NAMES    := [2]string{"pi_AND(x)=x&g", "pi_OR(x)=x|g"}

// Minimal AST combinator discovered by Stage III synthesizer (zero hardcoded op->rule map!).
Comb_ID :: enum u8 {
	None          = 0,
	Raw_Not_U     = 1,  // ~u
	Raw_And       = 2,  // u & v
	Raw_Or        = 3,  // u | v
	Raw_Xor       = 4,  // u ^ v
	Raw_Xnor      = 5,  // ~(u ^ v)
	Raw_Nand      = 6,  // ~(u & v)
	Raw_Nor       = 7,  // ~(u | v)
	Raw_Imp       = 8,  // (~u) | v
	G_Xor_U       = 9,  // g ^ u         (relative complement!)
	G_And_Not_U   = 10, // g & ~u
	G_Or_Not_U    = 11, // g | ~u
	And_Mask_G    = 12, // (u & v) & g
	Or_Mask_G     = 13, // (u | v) & g
	Xor_Mask_G    = 14, // (u ^ v) & g
	Xnor_Mask_G   = 15, // (~(u ^ v)) & g
	Nand_Mask_G   = 16, // (~(u & v)) & g
	Nor_Mask_G    = 17, // (~(u | v)) & g
	Imp_Mask_G    = 18, // ((~u) | v) & g
	And_Join_G    = 19, // (u & v) | g
	Or_Join_G     = 20, // (u | v) | g
	Xor_Join_G    = 21, // (u ^ v) | g
	Xnor_Join_G   = 22, // (~(u ^ v)) | g
	Nand_Join_G   = 23, // (~(u & v)) | g
	Nor_Join_G    = 24, // (~(u | v)) | g
	Imp_Join_G    = 25, // ((~u) | v) | g
	And_Xor_G     = 26, // (u & v) ^ g
	Or_Xor_G      = 27, // (u | v) ^ g
	Xor_Xor_G     = 28, // (u ^ v) ^ g
}

COMB_NAMES := [29]string{
	"NONE",
	"~u", "u&v", "u|v", "u^v", "~(u^v)", "~(u&v)", "~(u|v)", "(~u)|v",
	"g^u", "g&(~u)", "g|(~u)",
	"(u&v)&g", "(u|v)&g", "(u^v)&g", "(~(u^v))&g", "(~(u&v))&g", "(~(u|v))&g", "((~u)|v)&g",
	"(u&v)|g", "(u|v)|g", "(u^v)|g", "(~(u^v))|g", "(~(u&v))|g", "(~(u|v))|g", "((~u)|v)|g",
	"(u&v)^g", "(u|v)^g", "(u^v)^g",
}

// Exact structural cost of each combinator (so synthesizer picks minimum-cost law!).
COMB_COSTS := [29]u8{
	255,
	1, 1, 1, 1, 2, 2, 2, 2,
	1, 2, 2,
	2, 2, 2, 3, 3, 3, 3,
	2, 2, 2, 3, 3, 3, 3,
	2, 2, 2,
}

Transport_Law_4 :: struct #align(4) {
	comb:         Comb_ID,
	cost:         u8,
	raw_survived: u8, // 1 if unmodified raw_op worked, 0 if operator had to transform!
	verified:     u8, // 1 if proven on all 8 (x,y,g) rows AND 32,768-bit sample pairs
}
#assert(size_of(Transport_Law_4) == 4 && align_of(Transport_Law_4) == 4)

Transport_Table_64 :: struct #align(64) {
	laws: [2][8]Transport_Law_4, // [proj][op] = 2 * 8 * 4 = 64 B!
}
#assert(size_of(Transport_Table_64) == 64 && align_of(Transport_Table_64) == 64)

Warper_Capsule_128 :: struct #align(64) {
	incarnation: u32,
	policy_id:   u32,
	search_ops:  u32,
	flags:       u32,
	pad0:        [48]u8,
	table:       Transport_Table_64,
}
#assert(size_of(Warper_Capsule_128) == 128 && align_of(Warper_Capsule_128) == 64)

// Exact 32,768-bit truth-vector primitives
TV_WORDS    :: 512
TV32K       :: [TV_WORDS]u64
TV_Tri      :: struct { w: [3]TV32K }
TV_Hash_Cap :: 4096

TV_Entry :: struct { tv: TV32K, used: bool }

WL_Math_WS :: struct {
	atoms:          [6]TV_Tri,
	dx_ht:          [TV_Hash_Cap]TV_Entry,
	na_ht:          [TV_Hash_Cap]TV_Entry,
	dx_pool:        [1024]TV_Tri,
	na_pool:        [1024]TV_Tri,
	guards:         [512]TV32K,
	guard_popcnt:   [512]u32,
	guard_cnt:      int,
	guard_ht:       [TV_Hash_Cap]TV_Entry,
	// 41 Round-2 fragments (atoms + a&b + D(a)&b)
	r2_frags:       [64]TV32K,
	r2_cnt:         int,
	r2_ht:          [TV_Hash_Cap]TV_Entry,
	// Target suites for Stage IV & Stage V!
	deep_and:       [120]TV32K, // ((x&y)^(v&w)) & D2(b)
	deep_and_cnt:   int,
	deep_xnor:      [120]TV32K, // (~((x&y)^(v&w))) & D2(b)  -> needs transported NOT -> g^u!
	deep_xnor_cnt:  int,
	deep_or_dual:   [120]TV32K, // ((x&y)^(v&w)) | D2(b)     -> needs pi_OR + transported XOR -> (u^v)|g!
	deep_or_cnt:    int,
	deep_comp:      [120]TV32K, // ((x&y)^(v&w)) & (D2(a)&D2(c)) -> Stage II composed guards!
	deep_comp_cnt:  int,
	deep_lit:       [60]TV32K,  // ((a^b)&c)^((d&e)&D2(a))   -> honest non-single-guard boundary!
	deep_lit_cnt:   int,
	// scratch dedup HTs & solver buffers (zero stack bloat)
	tmp_ht:         [TV_Hash_Cap]TV_Entry,
	cand_g:         [64]TV32K,
	proj_val:       [64]TV32K,
	proj_head:      [128]i32,
	proj_next:      [64]i32,
}

wl_mix64 :: #force_inline proc "contextless" (x_in: u64) -> u64 {
	x := x_in + 0x9e37_79b9_7f4a_7c15
	x = (x ~ (x >> 30)) * 0xbf58_476d_1ce4_e5b9
	x = (x ~ (x >> 27)) * 0x94d0_49bb_1331_11eb
	return x ~ (x >> 31)
}
tv_hash :: proc "contextless" (tv: ^TV32K) -> u64 {
	h: u64 = 0xcbf2_9ce4_8422_2325
	for i := 0; i < TV_WORDS; i += 8 do h = (h ~ tv[i]) * 0x1000_0000_01b3
	return wl_mix64(h ~ tv[1] ~ (tv[7] << 1) ~ tv[511])
}
tv_eq :: #force_inline proc "contextless" (a, b: ^TV32K) -> bool {
	for i in 0..<TV_WORDS { if a[i] != b[i] do return false }
	return true
}
tv_is_zero :: #force_inline proc "contextless" (a: ^TV32K) -> bool {
	for i in 0..<TV_WORDS { if a[i] != 0 do return false }
	return true
}
tv_is_ones :: #force_inline proc "contextless" (a: ^TV32K) -> bool {
	for i in 0..<TV_WORDS { if a[i] != ~u64(0) do return false }
	return true
}
tv_popcnt :: proc "contextless" (a: ^TV32K) -> u32 {
	c: u32 = 0
	for i in 0..<TV_WORDS { x := a[i]; for x != 0 { x &= x - 1; c += 1 } }
	return c
}
tv_xor :: #force_inline proc "contextless" (dst, a, b: ^TV32K) { for i in 0..<TV_WORDS do dst[i] = a[i] ~ b[i] }
tv_and :: #force_inline proc "contextless" (dst, a, b: ^TV32K) { for i in 0..<TV_WORDS do dst[i] = a[i] & b[i] }
tv_or  :: #force_inline proc "contextless" (dst, a, b: ^TV32K) { for i in 0..<TV_WORDS do dst[i] = a[i] | b[i] }
tv_not :: #force_inline proc "contextless" (dst, a: ^TV32K)    { for i in 0..<TV_WORDS do dst[i] = ~a[i] }

ht_clear :: proc "contextless" (ht: []TV_Entry) { for i in 0..<len(ht) do ht[i].used = false }
ht_insert :: proc "contextless" (ht: []TV_Entry, tv: ^TV32K) -> bool {
	msk := len(ht) - 1; idx := int(tv_hash(tv) & u64(msk))
	for {
		if !ht[idx].used { ht[idx] = {tv = tv^, used = true}; return true }
		if tv_eq(&ht[idx].tv, tv) do return false
		idx = (idx + 1) & msk
	}
}

@(private)
tri_op :: proc "contextless" (op: u8, x, y: ^TV_Tri, out: ^TV_Tri) {
	switch op {
	case 'D': out.w[0] = x.w[1]; out.w[1] = x.w[2]; out.w[2] = {}
	case 'N': for l in 0..<3 do tv_not(&out.w[l], &x.w[l])
	case 'X': for l in 0..<3 do tv_xor(&out.w[l], &x.w[l], &y.w[l])
	case 'A': for l in 0..<3 do tv_and(&out.w[l], &x.w[l], &y.w[l])
	}
}

wl_build_math_ws :: proc "contextless" (ws: ^WL_Math_WS) {
	cols: [15]TV32K
	for i in 0..<15 {
		for wi in 0..<TV_WORDS {
			word: u64 = 0; base := wi * 64
			for b in 0..<64 { if (((base + b) >> uint(i)) & 1) != 0 do word |= u64(1) << uint(b) }
			cols[i][wi] = word
		}
	}
	for c in 0..<5 { ws.atoms[c].w[0] = cols[c]; ws.atoms[c].w[1] = cols[c+5]; ws.atoms[c].w[2] = cols[c+10] }
	for l in 0..<3 { for wi in 0..<TV_WORDS do ws.atoms[5].w[l][wi] = ~u64(0) }

	// Generate DX and NA banks
	gen_two :: proc "contextless" (atoms: ^[6]TV_Tri, ops: string, pool: ^[1024]TV_Tri, ht: []TV_Entry) {
		ht_clear(ht); cnt := 6
		for i in 0..<6 { pool[i] = atoms[i]; _ = ht_insert(ht, &atoms[i].w[0]) }
		start := 0; tmp: TV_Tri
		for _ in 0..<2 {
			end := cnt
			for i := start; i < end; i += 1 {
				for oi in 0..<len(ops) {
					o := ops[oi]; jhi := i if (o == 'X' || o == 'A') else 0
					for j := 0; j <= jhi; j += 1 {
						tri_op(o, &pool[i], &pool[j], &tmp)
						if ht_insert(ht, &tmp.w[0]) { pool[cnt] = tmp; cnt += 1 }
					}
				}
			}
			start = end
		}
	}
	gen_two(&ws.atoms, "DX", &ws.dx_pool, ws.dx_ht[:])
	gen_two(&ws.atoms, "NA", &ws.na_pool, ws.na_ht[:])

	// 275 raw non-trivial DX U NA guards
	ht_clear(ws.guard_ht[:]); ws.guard_cnt = 0
	for s in 0..<TV_Hash_Cap {
		if ws.dx_ht[s].used && !tv_is_zero(&ws.dx_ht[s].tv) && !tv_is_ones(&ws.dx_ht[s].tv) {
			if ht_insert(ws.guard_ht[:], &ws.dx_ht[s].tv) && ws.guard_cnt < 512 {
				ws.guards[ws.guard_cnt] = ws.dx_ht[s].tv
				ws.guard_popcnt[ws.guard_cnt] = tv_popcnt(&ws.dx_ht[s].tv)
				ws.guard_cnt += 1
			}
		}
	}
	for s in 0..<TV_Hash_Cap {
		if ws.na_ht[s].used && !tv_is_zero(&ws.na_ht[s].tv) && !tv_is_ones(&ws.na_ht[s].tv) {
			if ht_insert(ws.guard_ht[:], &ws.na_ht[s].tv) && ws.guard_cnt < 512 {
				ws.guards[ws.guard_cnt] = ws.na_ht[s].tv
				ws.guard_popcnt[ws.guard_cnt] = tv_popcnt(&ws.na_ht[s].tv)
				ws.guard_cnt += 1
			}
		}
	}

	// 41 Round-2 fragments
	ht_clear(ws.r2_ht[:]); ws.r2_cnt = 0; t1, t2, t3, t4, tout: TV32K
	for i in 0..<6 { if ht_insert(ws.r2_ht[:], &ws.atoms[i].w[0]) { ws.r2_frags[ws.r2_cnt] = ws.atoms[i].w[0]; ws.r2_cnt += 1 } }
	for i in 0..<5 { for j := i + 1; j < 5; j += 1 {
		tv_and(&t1, &ws.atoms[i].w[0], &ws.atoms[j].w[0])
		if ht_insert(ws.r2_ht[:], &t1) { ws.r2_frags[ws.r2_cnt] = t1; ws.r2_cnt += 1 }
	}}
	for i in 0..<5 { for j in 0..<5 {
		tv_and(&t1, &ws.atoms[i].w[1], &ws.atoms[j].w[0])
		if ht_insert(ws.r2_ht[:], &t1) { ws.r2_frags[ws.r2_cnt] = t1; ws.r2_cnt += 1 }
	}}

	// Build 4 Warper target families + 1 honest non-single-guard boundary family!
	// Reuse ws.tmp_ht sequentially to stay 100% stack-safe!
	ht_clear(ws.tmp_ht[:]); ws.deep_and_cnt = 0
	for a in 0..<5 { for b in 0..<5 { if b == a do continue
		for c in 0..<5 { if c == a || c == b do continue
			for d in 0..<5 { if d == a || d == b || d == c do continue
				tv_and(&t1, &ws.atoms[a].w[0], &ws.atoms[b].w[0])
				tv_and(&t2, &ws.atoms[c].w[1], &ws.atoms[d].w[0])
				tv_xor(&t3, &t1, &t2)
				tv_and(&tout, &t3, &ws.atoms[b].w[2])
				if ht_insert(ws.tmp_ht[:], &tout) && ws.deep_and_cnt < 120 { ws.deep_and[ws.deep_and_cnt] = tout; ws.deep_and_cnt += 1 }
			}
		}
	}}
	ht_clear(ws.tmp_ht[:]); ws.deep_xnor_cnt = 0
	for a in 0..<5 { for b in 0..<5 { if b == a do continue
		for c in 0..<5 { if c == a || c == b do continue
			for d in 0..<5 { if d == a || d == b || d == c do continue
				tv_and(&t1, &ws.atoms[a].w[0], &ws.atoms[b].w[0])
				tv_and(&t2, &ws.atoms[c].w[1], &ws.atoms[d].w[0])
				tv_xor(&t3, &t1, &t2)
				tv_not(&t4, &t3)
				tv_and(&tout, &t4, &ws.atoms[b].w[2])
				if ht_insert(ws.tmp_ht[:], &tout) && ws.deep_xnor_cnt < 120 { ws.deep_xnor[ws.deep_xnor_cnt] = tout; ws.deep_xnor_cnt += 1 }
			}
		}
	}}
	ht_clear(ws.tmp_ht[:]); ws.deep_or_cnt = 0
	for a in 0..<5 { for b in 0..<5 { if b == a do continue
		for c in 0..<5 { if c == a || c == b do continue
			for d in 0..<5 { if d == a || d == b || d == c do continue
				tv_and(&t1, &ws.atoms[a].w[0], &ws.atoms[b].w[0])
				tv_and(&t2, &ws.atoms[c].w[1], &ws.atoms[d].w[0])
				tv_xor(&t3, &t1, &t2)
				tv_or(&tout, &t3, &ws.atoms[b].w[2])
				if ht_insert(ws.tmp_ht[:], &tout) && ws.deep_or_cnt < 120 { ws.deep_or_dual[ws.deep_or_cnt] = tout; ws.deep_or_cnt += 1 }
			}
		}
	}}
	ht_clear(ws.tmp_ht[:]); ws.deep_comp_cnt = 0
	for a in 0..<5 { for b in 0..<5 { if b == a do continue
		for c in 0..<5 { if c == a || c == b do continue
			for d in 0..<5 { if d == a || d == b || d == c do continue
				tv_and(&t1, &ws.atoms[a].w[0], &ws.atoms[b].w[0])
				tv_and(&t2, &ws.atoms[c].w[1], &ws.atoms[d].w[0])
				tv_xor(&t3, &t1, &t2)
				tv_and(&t4, &ws.atoms[a].w[2], &ws.atoms[c].w[2]) // composed guard D2(a) & D2(c)! (asymmetric -> 120 distinct)
				tv_and(&tout, &t3, &t4)
				if ht_insert(ws.tmp_ht[:], &tout) && ws.deep_comp_cnt < 120 { ws.deep_comp[ws.deep_comp_cnt] = tout; ws.deep_comp_cnt += 1 }
			}
		}
	}}
	ht_clear(ws.tmp_ht[:]); ws.deep_lit_cnt = 0
	for a in 0..<5 { for b in 0..<5 { if b == a do continue
		for c in 0..<5 { if c == a || c == b do continue
			for d in 0..<5 { if d == a || d == b || d == c do continue
				e := 10 - a - b - c - d
				tv_xor(&t1, &ws.atoms[a].w[0], &ws.atoms[b].w[0])
				tv_and(&t2, &t1, &ws.atoms[c].w[0])
				tv_and(&t3, &ws.atoms[d].w[0], &ws.atoms[e].w[0])
				tv_and(&t4, &t3, &ws.atoms[a].w[2])
				tv_xor(&tout, &t2, &t4)
				if ht_insert(ws.tmp_ht[:], &tout) && ws.deep_lit_cnt < 60 { ws.deep_lit[ws.deep_lit_cnt] = tout; ws.deep_lit_cnt += 1 }
			}
		}
	}}
}

wl_put_u32 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u32) {
	dst[off] = u8(v); dst[off+1] = u8(v>>8); dst[off+2] = u8(v>>16); dst[off+3] = u8(v>>24)
}
wl_put_u64 :: #force_inline proc "contextless" (dst: []u8, off: int, v: u64) {
	for i in 0..<8 do dst[off+i] = u8(v >> uint(i*8))
}
wl_get_u32 :: #force_inline proc "contextless" (src: []u8, off: int) -> u32 {
	return u32(src[off]) | (u32(src[off+1])<<8) | (u32(src[off+2])<<16) | (u32(src[off+3])<<24)
}
wl_get_u64 :: #force_inline proc "contextless" (src: []u8, off: int) -> u64 {
	v: u64 = 0; for i in 0..<8 do v |= u64(src[off+i]) << uint(i*8); return v
}
