package mallabor_a003

// ============================================================================
// Deterministic Multi-Thread Runner (1T == 16T Bit-Exact!).
// Partitions work strictly by contiguous index ranges [lo, hi) over pre-allocated
// []ML3_Episode_Rec_64. Zero mutexes on hot paths, zero shared RNG state.
// ============================================================================

import "core:thread"

ML3_Range_Fn :: proc(out: []ML3_Episode_Rec_64, lo, hi: int, ctx: rawptr)

ML3_Worker_Arg :: struct {
	out : []ML3_Episode_Rec_64,
	lo  : int,
	hi  : int,
	ctx : rawptr,
	fn  : ML3_Range_Fn,
}

@(private)
ml3_worker_proc :: proc(t: ^thread.Thread) {
	arg := (^ML3_Worker_Arg)(t.data)
	arg.fn(arg.out, arg.lo, arg.hi, arg.ctx)
}

ml3_run_parallel :: proc(out: []ML3_Episode_Rec_64, n_threads: int, ctx: rawptr, fn: ML3_Range_Fn) {
	total := len(out)
	if total <= 0 {
		return
	}
	nt := n_threads
	if nt < 1 {
		nt = 1
	}
	if nt > 64 {
		nt = 64
	}
	if nt > total {
		nt = total
	}
	if nt == 1 {
		fn(out, 0, total, ctx)
		return
	}

	args: [64]ML3_Worker_Arg
	threads: [64]^thread.Thread
	base := total / nt
	rem := total % nt
	cur := 0
	for i in 0 ..< nt {
		chunk := base + (1 if i < rem else 0)
		args[i] = ML3_Worker_Arg{
			out = out,
			lo  = cur,
			hi  = cur + chunk,
			ctx = ctx,
			fn  = fn,
		}
		cur += chunk
		threads[i] = thread.create(ml3_worker_proc)
		threads[i].data = &args[i]
		thread.start(threads[i])
	}
	for i in 0 ..< nt {
		thread.join(threads[i])
		thread.destroy(threads[i])
	}
}
