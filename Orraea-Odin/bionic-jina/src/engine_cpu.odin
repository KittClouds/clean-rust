package bionic_jina

import "core:math"
import "core:mem"
import "core:simd"
import "core:simd/x86"
import "core:sync"
import "core:thread"
import "core:time"
import bq "../../bionic-quant/src"

CPU_DEFAULT_THREADS :: 8
CPU_MAX_WORKERS     :: 16

Cpu_Slab_Data :: struct {
	out_dim:    int,
	in_dim:     int,
	ng:         int,
	codes:      []u8,  // [out_dim * ng * 128]
	scales_f32: []f32, // [out_dim * ng]
}

Cpu_Layer_Data :: struct {
	in_norm:   [HIDDEN_SIZE]f32,
	post_norm: [HIDDEN_SIZE]f32,
	slabs:     [4]Cpu_Slab_Data, // QKV, O, GateUp, Down
}

Cpu_Task_Proc :: #type proc(ctx: rawptr, worker_id, num_workers: int)

Cpu_Pool :: struct {
	num_threads: int,
	threads:     [CPU_MAX_WORKERS]^thread.Thread,
	task_fn:     Cpu_Task_Proc,
	task_ctx:    rawptr,
	epoch:       u64,
	stop:        bool,
	start_semas: [CPU_MAX_WORKERS]sync.Sema,
	done_sema:   sync.Sema,
}

Cpu_Scratch :: struct {
	max_tokens: int,
	residual:   []f32, // [T, 768]
	normed_rot: []f32, // [T, 768]
	qkv:        []f32, // [T, 2304]
	attn_out:   []f32, // [T, 768]
	gate_up:    []f32, // [T, 6144]
	mlp_mid:    []f32, // [T, 3072]
	x_i8:       []i8,  // [T, 3072]
	x_scales:   []f32, // [T, 12]
	p5_wbuf:    []f32, // [6144 * 768] reusable for P5_Proj_Cpu
	pos_ids:    []i32, // [T]
	seq_of_tok: []i32, // [T]
	cu_seqlens: []i32, // [B + 1]
}

Cpu_Engine :: struct {
	allocator:      mem.Allocator,
	profile:        Jina_Profile,
	num_threads:    int,
	pool:           Cpu_Pool,
	centroids_f32:  [16]f32,
	centroids_i8:   [16]i8,
	i8_cent_scale:  f32,
	signs_768:      [HIDDEN_SIZE]f32,
	signs_3072:     [INTERMEDIATE_SIZE]f32,
	cos_cache:      []f32, // [8192 * 32]
	sin_cache:      []f32, // [8192 * 32]
	final_norm:     [HIDDEN_SIZE]f32,
	layers:         [NUM_LAYERS]Cpu_Layer_Data,
	all_codes:      []u8,
	all_scales:     []f32,
	ram_bytes:      u64,
	scratch:        Cpu_Scratch,
	telemetry:      Engine_Telemetry,
}

@(private)
f16_bits_to_f32 :: #force_inline proc "contextless" (bits: u16) -> f32 {
	sign := u32(bits & 0x8000) << 16
	exp  := u32((bits >> 10) & 0x1F)
	mant := u32(bits & 0x03FF)
	if exp == 0 {
		if mant == 0 do return transmute(f32)sign
		for (mant & 0x0400) == 0 {
			mant <<= 1
			exp -= 1
		}
		exp += 1
		mant &= ~u32(0x0400)
		return transmute(f32)(sign | ((exp + 112) << 23) | (mant << 13))
	} else if exp == 31 {
		return transmute(f32)(sign | u32(0x7F80_0000) | (mant << 13))
	}
	return transmute(f32)(sign | ((exp + 112) << 23) | (mant << 13))
}

@(private)
round_f16_f32 :: #force_inline proc "contextless" (v: f32) -> f32 {
	return f32(f16(v))
}

@(private)
cpu_worker_entry :: proc(t: ^thread.Thread) {
	pool := (^Cpu_Pool)(t.data)
	wid := t.user_index
	for {
		sync.wait(&pool.start_semas[wid])
		if sync.atomic_load_explicit(&pool.stop, .Acquire) {
			return
		}
		fn := pool.task_fn
		ctx := pool.task_ctx
		if fn != nil {
			fn(ctx, wid, pool.num_threads)
		}
		sync.post(&pool.done_sema, 1)
	}
}

@(private)
cpu_pool_init :: proc(pool: ^Cpu_Pool, num_threads: int) {
	n := clamp(num_threads, 1, CPU_MAX_WORKERS)
	pool.num_threads = n
	pool.stop = false
	for w in 1..<n {
		th := thread.create(cpu_worker_entry)
		th.data = pool
		th.user_index = w
		pool.threads[w] = th
		thread.start(th)
	}
}

@(private)
cpu_pool_destroy :: proc(pool: ^Cpu_Pool) {
	if pool.num_threads <= 1 do return
	sync.atomic_store_explicit(&pool.stop, true, .Release)
	for w in 1..<pool.num_threads {
		sync.post(&pool.start_semas[w], 1)
	}
	for w in 1..<pool.num_threads {
		if pool.threads[w] != nil {
			thread.join(pool.threads[w])
			thread.destroy(pool.threads[w])
			pool.threads[w] = nil
		}
	}
	pool.num_threads = 0
}

@(private)
cpu_pool_run :: proc(pool: ^Cpu_Pool, fn: Cpu_Task_Proc, ctx: rawptr) {
	if pool.num_threads <= 1 {
		fn(ctx, 0, 1)
		return
	}
	pool.task_fn = fn
	pool.task_ctx = ctx
	for w in 1..<pool.num_threads {
		sync.post(&pool.start_semas[w], 1)
	}
	fn(ctx, 0, pool.num_threads)
	for _ in 1..<pool.num_threads {
		sync.wait(&pool.done_sema)
	}
	pool.task_fn = nil
	pool.task_ctx = nil
}

@(private)
unpack_frag_to_cpu_slab :: proc(src_frag: []u8, src_sc: []u16, out_dim, in_dim: int, dst_codes: []u8, dst_sc: []f32) {
	ng := in_dim / ROTATION_BLOCK_SIZE
	ntiles := out_dim / 8
	// Inverse map: for q in 0..4, j in 0..32 -> dst_byte = 8*(j>>1) + 4*(j&1) + q
	#no_bounds_check for n in 0..<out_dim {
		nt := n / 8
		nloc := n % 8
		for g in 0..<ng {
			dst_sc[n * ng + g] = f16_bits_to_f32(src_sc[g * out_dim + n])
			dst_base := (n * ng + g) * 128
			for q in 0..<4 {
				lane := 4 * nloc + q
				frag_base := ((g * ntiles + nt) * 32 + lane) * 32
				for j in 0..<32 {
					db := 8 * (j >> 1) + 4 * (j & 1) + q
					dst_codes[dst_base + db] = src_frag[frag_base + j]
				}
			}
		}
	}
}

cpu_scratch_init :: proc(s: ^Cpu_Scratch, max_tokens: int, is_p5: bool, allocator := context.allocator) {
	s.max_tokens = max_tokens
	s.residual   = make([]f32, max_tokens * HIDDEN_SIZE, allocator)
	s.normed_rot = make([]f32, max_tokens * HIDDEN_SIZE, allocator)
	s.qkv        = make([]f32, max_tokens * HIDDEN_SIZE * 3, allocator)
	s.attn_out   = make([]f32, max_tokens * HIDDEN_SIZE, allocator)
	s.gate_up    = make([]f32, max_tokens * INTERMEDIATE_SIZE * 2, allocator)
	s.mlp_mid    = make([]f32, max_tokens * INTERMEDIATE_SIZE, allocator)
	s.x_i8       = make([]i8,  max_tokens * INTERMEDIATE_SIZE, allocator)
	s.x_scales   = make([]f32, max_tokens * (INTERMEDIATE_SIZE / ROTATION_BLOCK_SIZE), allocator)
	if is_p5 {
		s.p5_wbuf = make([]f32, (INTERMEDIATE_SIZE * 2) * HIDDEN_SIZE, allocator)
	}
	s.pos_ids    = make([]i32, max_tokens, allocator)
	s.seq_of_tok = make([]i32, max_tokens, allocator)
	s.cu_seqlens = make([]i32, 257, allocator)
}

cpu_scratch_destroy :: proc(s: ^Cpu_Scratch, allocator := context.allocator) {
	delete(s.residual, allocator)
	delete(s.normed_rot, allocator)
	delete(s.qkv, allocator)
	delete(s.attn_out, allocator)
	delete(s.gate_up, allocator)
	delete(s.mlp_mid, allocator)
	delete(s.x_i8, allocator)
	delete(s.x_scales, allocator)
	if len(s.p5_wbuf) > 0 do delete(s.p5_wbuf, allocator)
	delete(s.pos_ids, allocator)
	delete(s.seq_of_tok, allocator)
	delete(s.cu_seqlens, allocator)
	s^ = {}
}

cpu_engine_init :: proc(
	e: ^Cpu_Engine,
	c: ^Crystal,
	profile := Jina_Profile.P3_Packed_Cpu,
	num_threads := CPU_DEFAULT_THREADS,
	max_tokens := DEFAULT_GPU_MICROBATCH_TOKENS,
	allocator := context.allocator,
) -> bool {
	if len(c.cos_cache) == 0 || len(c.final_norm) == 0 do return false
	t0 := time.tick_now()

	eff_prof := profile if (profile == .P3_Packed_Cpu || profile == .P5_Proj_Cpu) else Jina_Profile.P3_Packed_Cpu
	e^ = Cpu_Engine{
		allocator   = allocator,
		profile     = eff_prof,
		num_threads = clamp(num_threads, 1, CPU_MAX_WORKERS),
	}

	e.centroids_f32 = c.centroids_f32
	max_c := f32(1e-6)
	for v in e.centroids_f32 {
		if abs(v) > max_c do max_c = abs(v)
	}
	e.i8_cent_scale = max_c / 127.0
	for i in 0..<16 {
		e.centroids_i8[i] = i8(clamp(math.round(e.centroids_f32[i] / e.i8_cent_scale), -127.0, 127.0))
	}

	copy(e.signs_768[:], c.signs_768)
	copy(e.signs_3072[:], c.signs_3072)

	e.cos_cache = make([]f32, len(c.cos_cache), allocator)
	e.sin_cache = make([]f32, len(c.sin_cache), allocator)
	for i in 0..<len(c.cos_cache) {
		e.cos_cache[i] = f16_bits_to_f32(c.cos_cache[i])
		e.sin_cache[i] = f16_bits_to_f32(c.sin_cache[i])
	}
	for i in 0..<HIDDEN_SIZE {
		e.final_norm[i] = f16_bits_to_f32(c.final_norm[i])
	}

	total_codes := 0
	total_scales := 0
	for l in 0..<NUM_LAYERS {
		for si in 0..<4 {
			sv := c.c6b_slabs[l][si]
			ng := sv.in_dim / ROTATION_BLOCK_SIZE
			total_codes += sv.out_dim * ng * 128
			total_scales += sv.out_dim * ng
		}
	}
	e.all_codes = make([]u8, total_codes, allocator)
	e.all_scales = make([]f32, total_scales, allocator)

	c_off := 0
	s_off := 0
	for l in 0..<NUM_LAYERS {
		for i in 0..<HIDDEN_SIZE {
			e.layers[l].in_norm[i] = f16_bits_to_f32(c.in_norms[l][i])
			e.layers[l].post_norm[i] = f16_bits_to_f32(c.post_norms[l][i])
		}
		for si in 0..<4 {
			sv := c.c6b_slabs[l][si]
			ng := sv.in_dim / ROTATION_BLOCK_SIZE
			clen := sv.out_dim * ng * 128
			slen := sv.out_dim * ng
			cdst := e.all_codes[c_off : c_off + clen]
			sdst := e.all_scales[s_off : s_off + slen]
			unpack_frag_to_cpu_slab(sv.frag_bytes, sv.scales_f16, sv.out_dim, sv.in_dim, cdst, sdst)
			e.layers[l].slabs[si] = Cpu_Slab_Data{
				out_dim    = sv.out_dim,
				in_dim     = sv.in_dim,
				ng         = ng,
				codes      = cdst,
				scales_f32 = sdst,
			}
			c_off += clen
			s_off += slen
		}
	}

	cpu_scratch_init(&e.scratch, max_tokens, eff_prof == .P5_Proj_Cpu, allocator)
	cpu_pool_init(&e.pool, e.num_threads)

	e.ram_bytes = u64(total_codes + total_scales * 4 + len(e.cos_cache) * 8)
	e.telemetry = Engine_Telemetry{
		profile      = eff_prof,
		vocab_format = c.vocab_format,
		lifecycle    = .Warm,
		load_count   = 1,
		last_load_ms = time.duration_milliseconds(time.tick_since(t0)),
	}
	return true
}

cpu_engine_destroy :: proc(e: ^Cpu_Engine) {
	a := e.allocator
	cpu_pool_destroy(&e.pool)
	cpu_scratch_destroy(&e.scratch, a)
	if len(e.all_codes) > 0 do delete(e.all_codes, a)
	if len(e.all_scales) > 0 do delete(e.all_scales, a)
	if len(e.cos_cache) > 0 do delete(e.cos_cache, a)
	if len(e.sin_cache) > 0 do delete(e.sin_cache, a)
	e^ = {}
}

// ── AVX2 int8 P3_Packed_Cpu Kernels ────────────────────────────────────────────────────────

@(private, enable_target_feature="sse2,ssse3,avx,avx2")
hsum_i32x8 :: #force_inline proc "contextless" (v: x86.__m256i) -> i32 {
	lo := x86._mm256_castsi256_si128(v)
	hi := x86._mm256_extracti128_si256(v, 1)
	s1 := x86._mm_add_epi32(lo, hi)
	s2 := x86._mm_hadd_epi32(s1, s1)
	s3 := x86._mm_hadd_epi32(s2, s2)
	return x86._mm_cvtsi128_si32(s3)
}

@(private, enable_target_feature="sse2,ssse3,avx,avx2")
unpack_w64_i8 :: #force_inline proc "contextless" (
	p: rawptr,
	lut_256: x86.__m256i,
	low_nib: x86.__m256i,
) -> (wa, wb, waa, wba: x86.__m256i) {
	p32 := x86._mm256_loadu_si256(cast(^x86.__m256i)p)
	we := x86._mm256_shuffle_epi8(lut_256, x86._mm256_and_si256(p32, low_nib))
	wo := x86._mm256_shuffle_epi8(lut_256, x86._mm256_and_si256(x86._mm256_srli_epi16(p32, 4), low_nib))
	wl := x86._mm256_unpacklo_epi8(we, wo)
	wh := x86._mm256_unpackhi_epi8(we, wo)
	wa = x86._mm256_permute2x128_si256(wl, wh, 0x20)
	wb = x86._mm256_permute2x128_si256(wl, wh, 0x31)
	waa = x86._mm256_abs_epi8(wa)
	wba = x86._mm256_abs_epi8(wb)
	return wa, wb, waa, wba
}

@(private, enable_target_feature="sse2,ssse3,avx,avx2")
cpu_i8_m4n2 :: proc "contextless" (
	codes: [^]u8, scales: [^]f32, cents_i8: ^[16]i8,
	ng, in_dim, out_dim, n, t: int,
	xi: [^]i8, xs: [^]f32, out: [^]f32,
) {
	#no_bounds_check {
		c_m128 := (cast(^x86.__m128i)cents_i8)^
		lut_256 := x86._mm256_broadcastsi128_si256(c_m128)
		low_nib := transmute(x86.__m256i)(#simd[32]i8)(0x0F)
		ones := transmute(x86.__m256i)(#simd[16]i16)(1)
		s: [8]f32
		for g in 0..<ng {
			c0 := &codes[(n * ng + g) * 128]
			c1 := &codes[((n + 1) * ng + g) * 128]
			p0 := &xi[t * in_dim + g * 256]
			p1 := mem.ptr_offset(p0, in_dim)
			p2 := mem.ptr_offset(p1, in_dim)
			p3 := mem.ptr_offset(p2, in_dim)
			a: [8]x86.__m256i
			for k := 0; k + 64 <= 256; k += 64 {
				wa0, wb0, waa0, wba0 := unpack_w64_i8(mem.ptr_offset(c0, k >> 1), lut_256, low_nib)
				wa1, wb1, waa1, wba1 := unpack_w64_i8(mem.ptr_offset(c1, k >> 1), lut_256, low_nib)
				ptrs := [4]^i8{p0, p1, p2, p3}
				for m in 0..<4 {
					xa := x86._mm256_loadu_si256(cast(^x86.__m256i)mem.ptr_offset(ptrs[m], k))
					xb := x86._mm256_loadu_si256(cast(^x86.__m256i)mem.ptr_offset(ptrs[m], k + 32))
					a[m*2] = x86._mm256_add_epi32(a[m*2], x86._mm256_add_epi32(
						x86._mm256_madd_epi16(x86._mm256_maddubs_epi16(waa0, x86._mm256_sign_epi8(xa, wa0)), ones),
						x86._mm256_madd_epi16(x86._mm256_maddubs_epi16(wba0, x86._mm256_sign_epi8(xb, wb0)), ones),
					))
					a[m*2+1] = x86._mm256_add_epi32(a[m*2+1], x86._mm256_add_epi32(
						x86._mm256_madd_epi16(x86._mm256_maddubs_epi16(waa1, x86._mm256_sign_epi8(xa, wa1)), ones),
						x86._mm256_madd_epi16(x86._mm256_maddubs_epi16(wba1, x86._mm256_sign_epi8(xb, wb1)), ones),
					))
				}
			}
			ws0 := scales[n * ng + g]
			ws1 := scales[(n + 1) * ng + g]
			for m in 0..<4 {
				xsm := xs[(t + m) * ng + g]
				s[m*2]   += f32(hsum_i32x8(a[m*2])) * ws0 * xsm
				s[m*2+1] += f32(hsum_i32x8(a[m*2+1])) * ws1 * xsm
			}
		}
		for m in 0..<4 {
			out[(t + m) * out_dim + n]     = s[m*2]
			out[(t + m) * out_dim + n + 1] = s[m*2+1]
		}
	}
}

@(private, enable_target_feature="sse2,ssse3,avx,avx2")
cpu_i8_m1n1 :: proc "contextless" (
	codes: [^]u8, scales: [^]f32, cents_i8: ^[16]i8,
	ng, in_dim, out_dim, n, t: int,
	xi: [^]i8, xs: [^]f32, out: [^]f32,
) {
	#no_bounds_check {
		c_m128 := (cast(^x86.__m128i)cents_i8)^
		lut_256 := x86._mm256_broadcastsi128_si256(c_m128)
		low_nib := transmute(x86.__m256i)(#simd[32]i8)(0x0F)
		ones := transmute(x86.__m256i)(#simd[16]i16)(1)
		sum := f32(0)
		for g in 0..<ng {
			cp := &codes[(n * ng + g) * 128]
			xp := &xi[t * in_dim + g * 256]
			a: x86.__m256i
			for k := 0; k + 64 <= 256; k += 64 {
				wa, wb, waa, wba := unpack_w64_i8(mem.ptr_offset(cp, k >> 1), lut_256, low_nib)
				xa := x86._mm256_loadu_si256(cast(^x86.__m256i)mem.ptr_offset(xp, k))
				xb := x86._mm256_loadu_si256(cast(^x86.__m256i)mem.ptr_offset(xp, k + 32))
				a = x86._mm256_add_epi32(a, x86._mm256_add_epi32(
					x86._mm256_madd_epi16(x86._mm256_maddubs_epi16(waa, x86._mm256_sign_epi8(xa, wa)), ones),
					x86._mm256_madd_epi16(x86._mm256_maddubs_epi16(wba, x86._mm256_sign_epi8(xb, wb)), ones),
				))
			}
			sum += f32(hsum_i32x8(a)) * scales[n * ng + g] * xs[t * ng + g]
		}
		out[t * out_dim + n] = sum
	}
}

@(private)
quantize_x_i8_worker :: proc(ctx: rawptr, worker_id, num_workers: int) {
	c := (^struct{
		x:        [^]f32,
		xi:       [^]i8,
		xs:       [^]f32,
		t_rows:   int,
		in_dim:   int,
		ng:       int,
		cent_sc:  f32,
	})(ctx)
	t0 := (c.t_rows * worker_id) / num_workers
	t1 := (c.t_rows * (worker_id + 1)) / num_workers
	#no_bounds_check for t in t0..<t1 {
		for g in 0..<c.ng {
			src := c.x[t * c.in_dim + g * 256 : t * c.in_dim + (g + 1) * 256]
			dst := c.xi[t * c.in_dim + g * 256 : t * c.in_dim + (g + 1) * 256]
			m := f32(0)
			for v in src {
				av := abs(v)
				if av > m do m = av
			}
			sc := m / 127.0 if m > 1e-12 else f32(0)
			c.xs[t * c.ng + g] = sc * c.cent_sc
			if sc > 0 {
				inv := 1.0 / sc
				for k in 0..<256 {
					dst[k] = i8(clamp(math.round(src[k] * inv), -127.0, 127.0))
				}
			} else {
				mem.zero(raw_data(dst), 256)
			}
		}
	}
}

@(private)
p3_matmul_worker :: proc(ctx: rawptr, worker_id, num_workers: int) {
	c := (^struct{
		codes:    [^]u8,
		scales:   [^]f32,
		cents_i8: ^[16]i8,
		ng:       int,
		in_dim:   int,
		out_dim:  int,
		t_rows:   int,
		n_blocks: int,
		xi:       [^]i8,
		xs:       [^]f32,
		out:      [^]f32,
	})(ctx)
	b0 := (c.n_blocks * worker_id) / num_workers
	b1 := (c.n_blocks * (worker_id + 1)) / num_workers
	#no_bounds_check for nb in b0..<b1 {
		n := nb * 2
		t := 0
		for t + 4 <= c.t_rows {
			cpu_i8_m4n2(c.codes, c.scales, c.cents_i8, c.ng, c.in_dim, c.out_dim, n, t, c.xi, c.xs, c.out)
			t += 4
		}
		for t < c.t_rows {
			cpu_i8_m1n1(c.codes, c.scales, c.cents_i8, c.ng, c.in_dim, c.out_dim, n, t, c.xi, c.xs, c.out)
			cpu_i8_m1n1(c.codes, c.scales, c.cents_i8, c.ng, c.in_dim, c.out_dim, n + 1, t, c.xi, c.xs, c.out)
			t += 1
		}
	}
}

@(private)
p5_decode_worker :: proc(ctx: rawptr, worker_id, num_workers: int) {
	c := (^struct{
		codes:   [^]u8,
		scales:  [^]f32,
		cents:   ^[16]f32,
		wbuf:    [^]f32,
		out_dim: int,
		in_dim:  int,
		ng:      int,
	})(ctx)
	r0 := (c.out_dim * worker_id) / num_workers
	r1 := (c.out_dim * (worker_id + 1)) / num_workers
	#no_bounds_check for r in r0..<r1 {
		for g in 0..<c.ng {
			sc := c.scales[r * c.ng + g]
			src := ([^]u8)(&c.codes[(r * c.ng + g) * 128])
			dst := ([^]f32)(&c.wbuf[r * c.in_dim + g * 256])
			for j in 0..<128 {
				b := src[j]
				dst[j*2]   = sc * c.cents[b & 0x0F]
				dst[j*2+1] = sc * c.cents[b >> 4]
			}
		}
	}
}

@(private, enable_target_feature="avx2,fma")
p5_sgemm_worker :: proc(ctx: rawptr, worker_id, num_workers: int) {
	c := (^struct{
		wbuf:    [^]f32,
		x:       [^]f32,
		out:     [^]f32,
		t_rows:  int,
		out_dim: int,
		in_dim:  int,
	})(ctx)
	r0 := (c.out_dim * worker_id) / num_workers
	r1 := (c.out_dim * (worker_id + 1)) / num_workers
	#no_bounds_check for t in 0..<c.t_rows {
		xp := ([^]f32)(&c.x[t * c.in_dim])
		for n in r0..<r1 {
			wp := ([^]f32)(&c.wbuf[n * c.in_dim])
			acc := (#simd[8]f32)(0)
			for k := 0; k < c.in_dim; k += 8 {
				xv := (cast(^#simd[8]f32)&xp[k])^
				wv := (cast(^#simd[8]f32)&wp[k])^
				acc += xv * wv
			}
			c.out[t * c.out_dim + n] = simd.reduce_add_ordered(acc)
		}
	}
}

@(private)
cpu_linear :: proc(e: ^Cpu_Engine, slab: Cpu_Slab_Data, x: []f32, y: []f32, t_rows: int) {
	if e.profile == .P5_Proj_Cpu {
		d_ctx := struct{
			codes:   [^]u8,
			scales:  [^]f32,
			cents:   ^[16]f32,
			wbuf:    [^]f32,
			out_dim: int,
			in_dim:  int,
			ng:      int,
		}{raw_data(slab.codes), raw_data(slab.scales_f32), &e.centroids_f32, raw_data(e.scratch.p5_wbuf), slab.out_dim, slab.in_dim, slab.ng}
		cpu_pool_run(&e.pool, p5_decode_worker, &d_ctx)
		m_ctx := struct{
			wbuf:    [^]f32,
			x:       [^]f32,
			out:     [^]f32,
			t_rows:  int,
			out_dim: int,
			in_dim:  int,
		}{raw_data(e.scratch.p5_wbuf), raw_data(x), raw_data(y), t_rows, slab.out_dim, slab.in_dim}
		cpu_pool_run(&e.pool, p5_sgemm_worker, rawptr(&m_ctx))
		return
	}

	q_ctx := struct{
		x:       [^]f32,
		xi:      [^]i8,
		xs:      [^]f32,
		t_rows:  int,
		in_dim:  int,
		ng:      int,
		cent_sc: f32,
	}{raw_data(x), raw_data(e.scratch.x_i8), raw_data(e.scratch.x_scales), t_rows, slab.in_dim, slab.ng, e.i8_cent_scale}
	cpu_pool_run(&e.pool, quantize_x_i8_worker, &q_ctx)

	m_ctx := struct{
		codes:    [^]u8,
		scales:   [^]f32,
		cents_i8: ^[16]i8,
		ng:       int,
		in_dim:   int,
		out_dim:  int,
		t_rows:   int,
		n_blocks: int,
		xi:       [^]i8,
		xs:       [^]f32,
		out:      [^]f32,
	}{
		raw_data(slab.codes), raw_data(slab.scales_f32), &e.centroids_i8,
		slab.ng, slab.in_dim, slab.out_dim, t_rows, slab.out_dim / 2,
		raw_data(e.scratch.x_i8), raw_data(e.scratch.x_scales), raw_data(y),
	}
	cpu_pool_run(&e.pool, p3_matmul_worker, rawptr(&m_ctx))
}

@(private)
cpu_rmsnorm_fwht :: proc(x: []f32, weight: []f32, signs: []f32, out_rot: []f32, t_rows: int) {
	#no_bounds_check for t in 0..<t_rows {
		xr := x[t * HIDDEN_SIZE : (t + 1) * HIDDEN_SIZE]
		dr := out_rot[t * HIDDEN_SIZE : (t + 1) * HIDDEN_SIZE]
		sq := f32(0)
		for i in 0..<HIDDEN_SIZE {
			v := xr[i]
			sq += v * v
		}
		inv := 1.0 / math.sqrt(sq / f32(HIDDEN_SIZE) + RMS_EPS)
		for i in 0..<HIDDEN_SIZE {
			dr[i] = xr[i] * inv * weight[i] * signs[i]
		}
		for blk in 0..<3 {
			bq.fwht_256(dr[blk * 256 : (blk + 1) * 256])
		}
		for i in 0..<HIDDEN_SIZE {
			dr[i] = round_f16_f32(dr[i])
		}
	}
}

cpu_embed_tokens :: proc(
	e: ^Cpu_Engine,
	c: ^Crystal,
	seqs: [][]i32,
	target_dim := HIDDEN_SIZE,
	out_f32: []f32 = nil,
) -> bool {
	if target_dim <= 0 || target_dim > HIDDEN_SIZE do return false
	b_len := len(seqs)
	if b_len == 0 || len(out_f32) < b_len * target_dim do return false
	tot := 0
	for s in seqs { tot += max(1, len(s)) }
	if tot > e.scratch.max_tokens || b_len > 256 do return false

	sc := &e.scratch
	sc.cu_seqlens[0] = 0
	cur := 0
	#no_bounds_check for s, b in seqs {
		slen := max(1, len(s))
		for pos in 0..<slen {
			tok := s[pos] if len(s) > 0 else EOS_TOKEN_ID
			if tok < 0 || int(tok) >= VOCAB_SIZE do tok = 0
			sc.pos_ids[cur] = i32(pos)
			sc.seq_of_tok[cur] = i32(b)
			dst := sc.residual[cur * HIDDEN_SIZE : (cur + 1) * HIDDEN_SIZE]
			if c.vocab_format == .Q8_Row {
				row_off := int(tok) * HIDDEN_SIZE
				scale := f16_bits_to_f32(c.vocab_q8_scales[tok])
				for i in 0..<HIDDEN_SIZE {
					dst[i] = round_f16_f32(f32(c.vocab_q8[row_off + i]) * scale)
				}
			} else {
				row_off := int(tok) * HIDDEN_SIZE
				for i in 0..<HIDDEN_SIZE {
					dst[i] = f16_bits_to_f32(c.vocab_f16[row_off + i])
				}
			}
			cur += 1
		}
		sc.cu_seqlens[b + 1] = i32(cur)
	}

	cpu_rmsnorm_fwht(sc.residual, e.layers[0].in_norm[:], e.signs_768[:], sc.normed_rot, tot)

	for l in 0..<NUM_LAYERS {
		// 1. QKV
		cpu_linear(e, e.layers[l].slabs[0], sc.normed_rot, sc.qkv, tot)
		// 2. RoPE inplace
		#no_bounds_check for t in 0..<tot {
			pos := int(sc.pos_ids[t])
			rp := pos * HALF_HEAD_DIM
			row := sc.qkv[t * 2304:]
			for is_k in 0..<2 {
				k_off := is_k * 768
				for h in 0..<NUM_HEADS {
					hb := k_off + h * HEAD_DIM
					for i in 0..<HALF_HEAD_DIM {
						cc := e.cos_cache[rp + i]
						ss := e.sin_cache[rp + i]
						x0 := row[hb + i]
						x1 := row[hb + 32 + i]
						row[hb + i]      = round_f16_f32(x0 * cc - x1 * ss)
						row[hb + 32 + i] = round_f16_f32(x0 * ss + x1 * cc)
					}
				}
			}
		}
		// 3. Varlen Attention (parallelized across sequence tokens)
		attn_ctx := struct{
			qkv:        [^]f32,
			seq_of_tok: [^]i32,
			cu_seqlens: [^]i32,
			attn_out:   [^]f32,
			tot:        int,
		}{raw_data(sc.qkv), raw_data(sc.seq_of_tok), raw_data(sc.cu_seqlens), raw_data(sc.attn_out), tot}
		attn_worker :: proc(ctx: rawptr, worker_id, num_workers: int) {
			a := (^struct{
				qkv:        [^]f32,
				seq_of_tok: [^]i32,
				cu_seqlens: [^]i32,
				attn_out:   [^]f32,
				tot:        int,
			})(ctx)
			t0 := (a.tot * worker_id) / num_workers
			t1 := (a.tot * (worker_id + 1)) / num_workers
			scores: [MAX_SEQ_LEN]f32
			#no_bounds_check for t in t0..<t1 {
				si := int(a.seq_of_tok[t])
				s_start := int(a.cu_seqlens[si])
				s_end := int(a.cu_seqlens[si + 1])
				qb_row := ([^]f32)(&a.qkv[t * 2304])
				ob_row := ([^]f32)(&a.attn_out[t * 768])
				for h in 0..<NUM_HEADS {
					qh := ([^]f32)(mem.ptr_offset(qb_row, h * 64))
					m_val := f32(-1e30)
					slen := s_end - s_start
					for k_idx in 0..<slen {
						kt := s_start + k_idx
						kh := ([^]f32)(&a.qkv[kt * 2304 + 768 + h * 64])
						dot := f32(0)
						for d in 0..<64 {
							dot += qh[d] * kh[d]
						}
						scv := dot * ATTN_SCALE
						scores[k_idx] = scv
						if scv > m_val do m_val = scv
					}
					sum_e := f32(0)
					for k_idx in 0..<slen {
						e_val := math.exp(scores[k_idx] - m_val)
						scores[k_idx] = e_val
						sum_e += e_val
					}
					inv_e := 1.0 / sum_e if sum_e > 0 else f32(0)
					oh := ([^]f32)(mem.ptr_offset(ob_row, h * 64))
					mem.zero(oh, 64 * 4)
					for k_idx in 0..<slen {
						w := scores[k_idx] * inv_e
						vh := ([^]f32)(&a.qkv[(s_start + k_idx) * 2304 + 1536 + h * 64])
						for d in 0..<64 {
							oh[d] += w * vh[d]
						}
					}
					for d in 0..<64 {
						oh[d] = round_f16_f32(oh[d])
					}
				}
			}
		}
		cpu_pool_run(&e.pool, attn_worker, &attn_ctx)

		// 4. FWHT-256 attn_out -> normed_rot
		#no_bounds_check for t in 0..<tot {
			src := sc.attn_out[t * 768 : (t + 1) * 768]
			dst := sc.normed_rot[t * 768 : (t + 1) * 768]
			for i in 0..<768 { dst[i] = src[i] * e.signs_768[i] }
			for blk in 0..<3 { bq.fwht_256(dst[blk*256 : (blk+1)*256]) }
			for i in 0..<768 { dst[i] = round_f16_f32(dst[i]) }
		}

		// 5. O proj -> sc.qkv[:tot*768]
		cpu_linear(e, e.layers[l].slabs[1], sc.normed_rot, sc.qkv[:tot*768], tot)

		// 6. Skip + post_norm + FWHT
		#no_bounds_check for t in 0..<tot {
			b := t * 768
			for i in 0..<768 {
				sc.residual[b + i] = round_f16_f32(sc.residual[b + i] + sc.qkv[b + i])
			}
		}
		cpu_rmsnorm_fwht(sc.residual, e.layers[l].post_norm[:], e.signs_768[:], sc.normed_rot, tot)

		// 7. GateUp
		cpu_linear(e, e.layers[l].slabs[2], sc.normed_rot, sc.gate_up, tot)

		// 8. SwiGLU + FWHT-256 -> sc.mlp_mid
		#no_bounds_check for t in 0..<tot {
			gu := sc.gate_up[t * 6144:]
			mm := sc.mlp_mid[t * 3072 : (t + 1) * 3072]
			for j in 0..<3072 {
				g := gu[j]
				u := gu[3072 + j]
				v := (g / (1.0 + math.exp(-g))) * u
				mm[j] = v * e.signs_3072[j]
			}
			for blk in 0..<12 { bq.fwht_256(mm[blk*256 : (blk+1)*256]) }
			for j in 0..<3072 { mm[j] = round_f16_f32(mm[j]) }
		}

		// 9. Down -> sc.qkv[:tot*768]
		cpu_linear(e, e.layers[l].slabs[3], sc.mlp_mid, sc.qkv[:tot*768], tot)

		if l + 1 < NUM_LAYERS {
			#no_bounds_check for t in 0..<tot {
				b := t * 768
				for i in 0..<768 {
					sc.residual[b + i] = round_f16_f32(sc.residual[b + i] + sc.qkv[b + i])
				}
			}
			cpu_rmsnorm_fwht(sc.residual, e.layers[l + 1].in_norm[:], e.signs_768[:], sc.normed_rot, tot)
		} else {
			// Final pool at cu_seqlens[b+1]-1
			#no_bounds_check for b in 0..<b_len {
				last_t := int(sc.cu_seqlens[b + 1]) - 1
				rb := last_t * 768
				tmp: [HIDDEN_SIZE]f32
				sq := f32(0)
				for i in 0..<HIDDEN_SIZE {
					v := round_f16_f32(sc.residual[rb + i] + sc.qkv[rb + i])
					tmp[i] = v
					sq += v * v
				}
				inv := 1.0 / math.sqrt(sq / f32(HIDDEN_SIZE) + RMS_EPS)
				mrl_sq := f64(0)
				for i in 0..<target_dim {
					v := round_f16_f32(tmp[i] * inv * e.final_norm[i])
					tmp[i] = v
					mrl_sq += f64(v) * f64(v)
				}
				inv_l2 := f32(1.0 / math.sqrt(max(mrl_sq, 1e-24)))
				dst := out_f32[b * target_dim : (b + 1) * target_dim]
				for i in 0..<target_dim {
					dst[i] = tmp[i] * inv_l2
				}
			}
		}
	}
	return true
}
