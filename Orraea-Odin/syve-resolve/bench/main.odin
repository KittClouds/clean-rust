package main

// syve-resolve a022 bench driver.
//   main.exe <packet.json>
//     mode "real"  -> Gate R4-K3 emitter (k3_real.odin)
//     mode "scale" -> Gate R4-K4 generated corpus (10K / 100K / 500K, g = 8 / 32 / 128, 1% ACL)

import "core:encoding/json"
import "core:fmt"
import "core:mem"
import vmem "core:mem/virtual"
import "core:os"
import "core:strings"
import "core:time"
import win "core:sys/windows"
import sy "../../syve/src"
import sw "../../syve-weave/src"
import r "../src"

xs :: proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x << 13
	x ~= x >> 7
	x ~= x << 17
	s^ = x
	return x
}

word :: proc(b: ^strings.Builder, prefix: string, i: int) {
	strings.write_string(b, prefix)
	v := i
	for _ in 0 ..< 4 {
		strings.write_byte(b, u8('a' + v % 26))
		v /= 26
	}
	strings.write_byte(b, 'k')
}

peak_ws :: proc() -> u64 {
	pmc: win.PROCESS_MEMORY_COUNTERS
	pmc.cb = size_of(pmc)
	if win.GetProcessMemoryInfo(win.GetCurrentProcess(), &pmc, size_of(pmc)) do return u64(pmc.PeakWorkingSetSize)
	return 0
}

SCALE_VOCAB    :: 20_000
SCALE_DOC_LEN  :: 24
SCALE_NEEDLE   :: 997  // every 997th doc carries 128 unique needle words
SCALE_PLATEAU  :: 64   // identical plateau copies
SCALE_UNIQUE_W :: 128

run_scale :: proc(p: ^Real_Packet) {
	n := p.n
	arena: vmem.Arena
	assert(vmem.arena_init_growing(&arena) == nil)
	defer vmem.arena_destroy(&arena)
	ta := vmem.arena_allocator(&arena)
	rng := p.seed
	inputs := make([]r.Resolve_Corpus_Input, n)
	defer delete(inputs)
	needles := make([dynamic]int, 0, n / SCALE_NEEDLE + 2)
	defer delete(needles)
	plateau_lo := 1000 if n > 2000 else 0
	plateau_text: string
	for i in 0 ..< n {
		b := strings.builder_make(ta)
		if i >= plateau_lo && i < plateau_lo + SCALE_PLATEAU {
			if len(plateau_text) == 0 {
				for j in 0 ..< SCALE_UNIQUE_W {
					word(&b, "pl", j)
					strings.write_byte(&b, ' ')
				}
				strings.write_string(&b, "end.")
				plateau_text = strings.to_string(b)
			}
			inputs[i].fields[3] = plateau_text
		} else if i % SCALE_NEEDLE == 7 {
			for j in 0 ..< SCALE_UNIQUE_W {
				word(&b, "nd", len(needles) * SCALE_UNIQUE_W + j)
				strings.write_byte(&b, ' ')
			}
			for _ in 0 ..< 8 {
				u := f64(xs(&rng) % 1_000_000) / 1_000_000.0
				word(&b, "w", int(f64(SCALE_VOCAB) * u * u))
				strings.write_byte(&b, ' ')
			}
			strings.write_string(&b, "end.")
			inputs[i].fields[3] = strings.to_string(b)
			append(&needles, i)
		} else {
			for _ in 0 ..< SCALE_DOC_LEN {
				u := f64(xs(&rng) % 1_000_000) / 1_000_000.0
				word(&b, "w", int(f64(SCALE_VOCAB) * u * u))
				strings.write_byte(&b, ' ')
			}
			strings.write_string(&b, "end.")
			inputs[i].fields[3] = strings.to_string(b)
		}
		inputs[i].acl_mask = 3 if i % 100 == 0 else 1
		inputs[i].attachment_bytes = 2048 if i % 50 == 3 else 0
	}
	t0 := time.tick_now()
	c := new(r.Resolve_Corpus)
	defer free(c)
	assert(r.resolve_corpus_build(c, inputs, .ZF_BXQ_Plus, false))
	defer r.resolve_corpus_destroy(c)
	build_ms := time.duration_milliseconds(time.tick_since(t0))
	ws := new(r.Resolve_Workspace)
	defer free(ws)
	r.resolve_workspace_init(ws, u32(n))
	defer r.resolve_workspace_destroy(ws)
	idx := &c.span_idx.weave.core
	index_bytes := len(idx.arena) + len(idx.blocks) * size_of(sy.Posting_Block_Header)
	fmt.println("scale", n, build_ms, index_bytes, size_of(r.Resolve_Workspace), ws.alloc_bytes, len(needles))

	// Queries: S (needle prefix), P (random vocabulary), T (plateau)
	Q :: struct { text: string, kind: int, g: int }
	qs := make([dynamic]Q, 0, 64)
	defer delete(qs)
	for g in p.gs {
		for k in 0 ..< 4 {
			b := strings.builder_make(ta)
			nd := k * max(1, len(needles) / 4)
			for j in 0 ..< g {
				if j > 0 do strings.write_byte(&b, ' ')
				word(&b, "nd", nd * SCALE_UNIQUE_W + j)
			}
			append(&qs, Q{strings.to_string(b), 0, g})
		}
		for _ in 0 ..< 8 {
			b := strings.builder_make(ta)
			for j in 0 ..< g {
				if j > 0 do strings.write_byte(&b, ' ')
				u := f64(xs(&rng) % 1_000_000) / 1_000_000.0
				word(&b, "w", int(f64(SCALE_VOCAB) * u * u))
			}
			append(&qs, Q{strings.to_string(b), 1, g})
		}
		for k in 0 ..< 2 {
			b := strings.builder_make(ta)
			for j in 0 ..< g {
				if j > 0 do strings.write_byte(&b, ' ')
				word(&b, "pl", (j * 3 + k) % SCALE_UNIQUE_W)
			}
			append(&qs, Q{strings.to_string(b), 2, g})
		}
	}
	prof := r.PROFILE_R2_E_ZFBXQ_RIDF
	ring2_out := make([dynamic]sy.Scored_Hit, 0, 256)
	defer delete(ring2_out)
	ARMS :: 6 // 0 ring2@10, 1 ring2@K_P, 2 R4-D fast path, 3 R4-R, 4 R4-Full, 5 R4-A (on R4-0 ranking)
	cnt := Count{base = context.allocator}
	for rep in 0 ..< p.reps {
		for q, qi in qs {
			plan := sw.weave_compile_query(c.ctx.weave, q.text, prof.cov_cfg)
			for acl_i in 0 ..< 2 {
				acl: u64 = 1 if acl_i == 0 else 2
				for a in 0 ..< ARMS {
					arm := (a + rep + qi) % ARMS
					st: r.Resolve_Stats
					if rep > 0 && arm == 2 do context.allocator = mem.Allocator{procedure = count_proc, data = &cnt}
					t := time.tick_now()
					switch arm {
					case 0:
						_ = sw.weave_search_plan(c.ctx.weave, &ws.ring2, &plan, acl, 10, prof.scorer, prof.cov_cfg, prof.mode, &ring2_out)
					case 1:
						_ = r.resolve_pass1(&c.ctx, ws, &plan, prof, acl)
					case 2:
						_ = r.resolve_query(&c.ctx, ws, &plan, q.text, prof, acl, .R4_D, &st)
					case 3:
						_ = r.resolve_query(&c.ctx, ws, &plan, q.text, prof, acl, .R4_R, &st)
					case 4:
						_ = r.resolve_query(&c.ctx, ws, &plan, q.text, prof, acl, .R4_Full, &st)
					case 5:
						ranked := r.resolve_query(&c.ctx, ws, &plan, q.text, prof, acl, .R4_0, &st)
						t = time.tick_now() // time R4-A only
						_ = r.resolve_assemble(&c.ctx, ws, &plan, q.text, prof, ranked, r.DEFAULT_ASSEMBLY_BUDGET)
					}
					ns := time.duration_nanoseconds(time.tick_since(t))
					context.allocator = cnt.base
					if arm == 2 && rep > 0 && st.diag.state == .Sufficient {
						fmt.println("alloc", rep, qi, cnt.allocs, cnt.reallocs, cnt.bytes)
					}
					cnt.allocs, cnt.reallocs, cnt.bytes = 0, 0, 0
					fmt.println("t", rep, n, q.g, q.kind, acl_i, arm, ns, int(st.diag.state), int(st.pass2_used), int(st.tie_trigger_suppressed_plateau), st.tie_clusters, qi)
				}
			}
		}
	}
	fmt.println("peak", peak_ws(), size_of(r.Resolve_Workspace), ws.alloc_bytes)
}

Count :: struct {
	base:                   mem.Allocator,
	allocs, reallocs, bytes: int,
}

count_proc :: proc(data: rawptr, mode: mem.Allocator_Mode, size, alignment: int, old: rawptr, oldsize: int, loc := #caller_location) -> ([]byte, mem.Allocator_Error) {
	c := (^Count)(data)
	if mode == .Alloc || mode == .Alloc_Non_Zeroed {
		c.allocs += 1
		c.bytes += size
	}
	if mode == .Resize || mode == .Resize_Non_Zeroed {
		c.reallocs += 1
		c.bytes += size
	}
	return c.base.procedure(c.base.data, mode, size, alignment, old, oldsize, loc)
}

main :: proc() {
	arena: vmem.Arena
	assert(vmem.arena_init_growing(&arena) == nil)
	defer vmem.arena_destroy(&arena)
	aa := vmem.arena_allocator(&arena)
	raw, err := os.read_entire_file(os.args[1], aa)
	assert(err == nil)
	p: Real_Packet
	assert(json.unmarshal(raw, &p, allocator = aa) == nil)
	switch p.mode {
	case "real":
		run_real(&p)
	case "scale":
		run_scale(&p)
	case:
		fmt.eprintln("unknown mode", p.mode)
		os.exit(2)
	}
}
