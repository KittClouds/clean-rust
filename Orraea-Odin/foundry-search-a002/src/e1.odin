package foundry_search_a002

import "core:math"
import fs "../../foundry-syntax-a002/src"

// The signature lane. A signature's vector is a hash of its letter triples into 768 dimensions, so it has at
// most as many non-zero entries as the signature has letters. Keeping those entries (2 bytes each) gives the
// same cosine as the full vector. The first version kept the full vector in `bionic-quant`, twice, plus its
// quantised form: about 7 KB a symbol, all of it copied each time a signature changed.
//
// This holds for the hash. Vectors from a real embedding model are dense and would need that directory back.

E1_DIM :: 768

E1_File :: struct {
	codes: []u16, // dimension, plus E1_DIM when the sign is negative
	ends:  []u32, // per symbol: end of its codes
	inv:   []f32, // per symbol: 1 / length of the vector
}

@(private)
e1_code :: #force_inline proc "contextless" (s: string, i: int) -> u16 {
	h: u64 = 14695981039346656037
	for j in i ..< min(len(s), i + 3) do h = (h ~ u64(s[j])) * 1099511628211
	return u16(h % E1_DIM) + (((h >> 32) & 1) == 0 ? 0 : E1_DIM)
}

embed_e1_signature :: proc(sig_text: string, out_vec: []f32) {
	if len(out_vec) < E1_DIM do return
	for &v in out_vec[:E1_DIM] do v = 0
	for i in 0 ..< len(sig_text) {
		c := e1_code(sig_text, i)
		if c < E1_DIM do out_vec[c] += 1
		else do out_vec[c - E1_DIM] -= 1
	}
	sq: f32
	for v in out_vec[:E1_DIM] do sq += v * v
	if sq <= 1e-12 {
		for &v in out_vec[:E1_DIM] do v = 0
		out_vec[0] = 1
		return
	}
	inv := 1 / math.sqrt(sq)
	for &v in out_vec[:E1_DIM] do v *= inv
}

@(private)
e1_file_make :: proc(symbols: []fs.Extracted_Symbol, alloc := context.allocator) -> (f: E1_File) {
	n := 0
	for s in symbols do n += max(1, len(s.signature))
	f.codes = make([]u16, n, alloc)
	f.ends = make([]u32, len(symbols), alloc)
	f.inv = make([]f32, len(symbols), alloc)
	sum: [E1_DIM]i32
	at := 0
	for s, i in symbols {
		from := at
		for k in 0 ..< len(s.signature) {
			c := e1_code(s.signature, k)
			f.codes[at] = c
			at += 1
			sum[c % E1_DIM] += c < E1_DIM ? 1 : -1
		}
		sq: i32
		for c in f.codes[from:at] {
			v := &sum[c % E1_DIM]
			sq += v^ * v^
			v^ = 0 // so a dimension that occurs twice counts once
		}
		if sq == 0 { // nothing left after signs cancel: the first dimension stands for it
			at = from + 1
			f.codes[from] = 0
			sq = 1
		}
		f.ends[i] = u32(at)
		f.inv[i] = 1 / math.sqrt(f32(sq))
	}
	return
}

@(private)
e1_file_destroy :: proc(f: ^E1_File, alloc := context.allocator) {
	delete(f.codes, alloc)
	delete(f.ends, alloc)
	delete(f.inv, alloc)
	f^ = {}
}

@(private)
E1_Hit :: struct {
	score:  f32,
	sym_id: u64,
	pos:    Symbol_Pos,
}

// The best `len(out)` symbols by cosine, over the files `acl` may read. Ties go to the lower symbol id.
@(private)
e1_search :: proc(eng: ^Foundry_Search_Engine, vec: []f32, acl: u64, floor: f32, out: []E1_Hit) -> (n: int) {
	q: [2 * E1_DIM]f32
	for v, i in vec[:E1_DIM] do q[i], q[i + E1_DIM] = v, -v
	for fid, &st in eng.files {
		if len(st.e1.ends) == 0 do continue
		snap := &eng.syntax.snapshots[fid]
		if snap.acl_mask & acl == 0 do continue
		from: u32 = 0
		#no_bounds_check for end, i in st.e1.ends {
			sum: f32
			for c in st.e1.codes[from:end] do sum += q[c]
			from = end
			score := sum * st.e1.inv[i]
			if score < floor do continue
			id := snap.symbols[i].stable_id
			if n == len(out) && (score < out[n - 1].score || (score == out[n - 1].score && id > out[n - 1].sym_id)) do continue
			if n < len(out) do n += 1
			k := n - 1
			for ; k > 0 && (out[k - 1].score < score || (out[k - 1].score == score && out[k - 1].sym_id > id)); k -= 1 do out[k] = out[k - 1]
			out[k] = E1_Hit{score, id, Symbol_Pos{fid, u32(i)}}
		}
	}
	return
}
