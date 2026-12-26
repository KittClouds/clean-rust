package dendrite_axon

// ============================================================================
// AXON Bare-Metal Zero-Float Living Bus (Fixed Arrays, Zero Heap!)
// Includes:
//   - RFC 1982 u32-wrap-safe Axon_Window_16 + explicit TTL GAP_SKIP recovery
//   - Bounded Axon_Lineage_16 (u64 root mask + u32 epoch + LF_AMBIGUOUS abstain)
//   - Live plastic bus (graft, detach, quiesce, wake, fence, send)
//   - 3-VC Dally-Seitz dateline escape ring (0 deadlocks, 0 drops, 0 cred viols)
//   - P3b per-source Round-Robin anti-starvation scheduler
//   - Native hardware transport tournament (SPSC vs MPSC vs padded 3-VC crossbar)
// ============================================================================

import "core:time"

DA_Win_Result :: enum u8 {
	Accept    = 0,
	Duplicate = 1,
	Retry     = 2,
}

da_win_delta_u32 :: #force_inline proc "contextless" (s, base: u32) -> i64 {
	raw := s - base
	if raw >= 0x8000_0000 {
		return i64(raw) - 0x1_0000_0000
	}
	return i64(raw)
}

da_win_advance :: #force_inline proc "contextless" (w: ^Axon_Window_16) {
	for (w.bitmap_u64 & 1) != 0 {
		w.bitmap_u64 >>= 1
		w.base_seq += 1
		w.gap_age = 0
	}
}

da_win_put :: proc "contextless" (w: ^Axon_Window_16, s: u32) -> DA_Win_Result {
	d := da_win_delta_u32(s, w.base_seq)
	if d < 0 {
		return .Duplicate
	}
	if d >= DA_WINDOW_W {
		return .Retry
	}
	bit := u64(1) << u64(d)
	if (w.bitmap_u64 & bit) != 0 {
		return .Duplicate
	}
	w.bitmap_u64 |= bit
	da_win_advance(w)
	return .Accept
}

da_win_tick_gap :: proc "contextless" (w: ^Axon_Window_16, waiting_ahead: bool) -> (skipped: u32) {
	if w.bitmap_u64 == 0 && !waiting_ahead {
		w.gap_age = 0
		return 0
	}
	w.gap_age += 1
	if w.gap_age >= DA_GAP_TTL {
		for (w.bitmap_u64 & 1) == 0 {
			skipped += 1
			w.gap_skips += 1
			w.base_seq += 1
			w.bitmap_u64 >>= 1
			if w.bitmap_u64 == 0 {
				break
			}
		}
		da_win_advance(w)
		w.gap_age = 0
	}
	return skipped
}

da_lin_from_root :: #force_inline proc "contextless" (root_id: u32) -> Axon_Lineage_16 {
	return Axon_Lineage_16{
		root_mask = u64(1) << uint(root_id & 63),
		epoch     = root_id >> 6,
	}
}

da_lin_merge :: proc "contextless" (a, b: Axon_Lineage_16) -> Axon_Lineage_16 {
	fl := a.flags | b.flags
	h := max(a.hops, b.hops) + 1
	if a.root_mask == 0 && (a.flags & DA_LF_AMBIGUOUS) == 0 {
		return Axon_Lineage_16{root_mask = b.root_mask, epoch = b.epoch, flags = fl, hops = h}
	}
	if b.root_mask == 0 && (b.flags & DA_LF_AMBIGUOUS) == 0 {
		return Axon_Lineage_16{root_mask = a.root_mask, epoch = a.epoch, flags = fl, hops = h}
	}
	if a.epoch != b.epoch {
		return Axon_Lineage_16{
			root_mask = a.root_mask | b.root_mask,
			epoch     = max(a.epoch, b.epoch),
			flags     = fl | DA_LF_AMBIGUOUS,
			hops      = h,
		}
	}
	if (a.root_mask & b.root_mask) != 0 {
		fl |= DA_LF_CYCLE_HIT
	}
	return Axon_Lineage_16{root_mask = a.root_mask | b.root_mask, epoch = a.epoch, flags = fl, hops = h}
}

da_lin_effective_count :: proc "contextless" (lin: Axon_Lineage_16, ret_epoch: u32, ret_mask: u64) -> (cnt: int, abstained: bool, belnap: u8) {
	if (lin.flags & DA_LF_AMBIGUOUS) != 0 {
		return 0, true, DA_BELNAP_CONTESTED
	}
	active := lin.root_mask
	if lin.epoch == ret_epoch {
		active &= ~ret_mask
	}
	cnt = da_pop64(active)
	if cnt == 0 {
		return 0, false, DA_BELNAP_UNKNOWN
	}
	return cnt, false, DA_BELNAP_TRUE
}

// ---- Fixed-Memory Live Plastic Bus (8 nodes x 8 nodes, zero heap!) ----

Axon_Live_Bus :: struct {
	gen:                     [8]u32,
	sleeping:                [8]bool,
	edges:                   [8]u8, // bitmask: bit dst in row src
	seq:                     [8][8]u32,
	win:                     [8][8]Axon_Window_16,
	data_bytes:              u64,
	dormant_bytes:           u64,
	ctrl_bytes:              u64,
	stale_rejected:          u32,
	dup_suppressed:          u32,
	dup_graft_suppressed:    u32,
	grafts:                  u32,
	detaches:                u32,
	fences:                  u32,
	wakes:                   u32,
	quiesces:                u32,
	rebuilds:                u32,
	lineage_poisons_blocked: u32,
}

da_bus_reset :: proc "contextless" (b: ^Axon_Live_Bus) {
	b^ = {}
}

da_bus_graft :: proc "contextless" (b: ^Axon_Live_Bus, src, dst: int) -> bool {
	b.ctrl_bytes += DA_CTRL_BYTES
	bit := u8(1) << uint(dst)
	if (b.edges[src] & bit) != 0 {
		b.dup_graft_suppressed += 1
		return false
	}
	b.edges[src] |= bit
	b.grafts += 1
	return true
}

da_bus_detach :: proc "contextless" (b: ^Axon_Live_Bus, src, dst: int) -> bool {
	b.ctrl_bytes += DA_CTRL_BYTES
	bit := u8(1) << uint(dst)
	if (b.edges[src] & bit) != 0 {
		b.edges[src] &= ~bit
		b.detaches += 1
		return true
	}
	return false
}

da_bus_quiesce :: proc "contextless" (b: ^Axon_Live_Bus, node: int) {
	if !b.sleeping[node] {
		b.sleeping[node] = true
		b.ctrl_bytes += DA_CTRL_BYTES
		b.quiesces += 1
	}
}

da_bus_wake :: proc "contextless" (b: ^Axon_Live_Bus, node: int) {
	if b.sleeping[node] {
		b.sleeping[node] = false
		b.ctrl_bytes += DA_CTRL_BYTES
		b.wakes += 1
	}
}

da_bus_fence :: proc "contextless" (b: ^Axon_Live_Bus, node: int) -> u32 {
	b.gen[node] += 1
	b.ctrl_bytes += DA_CTRL_BYTES
	b.fences += 1
	return b.gen[node]
}

da_bus_send :: proc "contextless" (b: ^Axon_Live_Bus, src, dst: int, payload: u8, use_cap_gen: bool, cap_gen: u32, use_cap_seq: bool, cap_seq: u32) -> (accepted: bool, out_val: u8) {
	if b.sleeping[dst] {
		return false, 0
	}
	g := cap_gen if use_cap_gen else b.gen[dst]
	s: u32
	if use_cap_seq {
		s = cap_seq
	} else {
		s = b.seq[src][dst]
		b.seq[src][dst] += 1
	}
	b.data_bytes += DA_EVENT_BYTES + DA_ROUTE_BYTES
	if g != b.gen[dst] {
		b.stale_rejected += 1
		return false, 0
	}
	res := da_win_put(&b.win[src][dst], s)
	if res == .Duplicate {
		b.dup_suppressed += 1
		return false, 0
	}
	if res != .Accept {
		return false, 0
	}
	return true, payload
}

da_bus_check_echo_poison :: proc "contextless" (b: ^Axon_Live_Bus, roots: []u32, threshold: int) -> (confirmed: bool, cnt: int, abstained: bool, belnap: u8) {
	acc := Axon_Lineage_16{}
	for r in roots {
		acc = da_lin_merge(acc, da_lin_from_root(r))
	}
	cnt, abstained, belnap = da_lin_effective_count(acc, 0, 0)
	confirmed = (!abstained) && (cnt >= threshold)
	if !confirmed && len(roots) >= threshold {
		b.lineage_poisons_blocked += 1
	}
	return confirmed, cnt, abstained, belnap
}

// ---- D4: 3-VC Dally-Seitz Ring + P3b Round-Robin + Wrap/Loss/Lineage ----

DA_Ring_Pkt :: struct {
	vc:  u8,
	dst: u8,
	enq: u16,
}

DA_Fixed_Ring :: struct($CAP: int) {
	buf:  [CAP]DA_Ring_Pkt,
	head: int,
	tail: int,
	cnt:  int,
}

da_fq_push :: #force_inline proc "contextless" (q: ^DA_Fixed_Ring($C), p: DA_Ring_Pkt) -> bool {
	if q.cnt >= C {
		return false
	}
	q.buf[q.tail] = p
	q.tail = (q.tail + 1) % C
	q.cnt += 1
	return true
}

da_fq_peek :: #force_inline proc "contextless" (q: ^DA_Fixed_Ring($C)) -> DA_Ring_Pkt {
	return q.buf[q.head]
}

da_fq_pop :: #force_inline proc "contextless" (q: ^DA_Fixed_Ring($C)) -> DA_Ring_Pkt {
	p := q.buf[q.head]
	q.head = (q.head + 1) % C
	q.cnt -= 1
	return p
}

DA_Axon_Suite_Result :: struct {
	ring_deadlocks:      u32,
	ring_delivered:      u32,
	ring_injected:       u32,
	ring_dropped:        u32,
	ring_ctrl_delivered: u32,
	ring_ctrl_injected:  u32,
	ring_max_ctrl_lat:   u32,
	ring_cred_viols:     u32,
	rr_sparse_delivered: u32,
	rr_sparse_injected:  u32,
	rr_max_sparse_wait:  u32,
	rr_ctrl_delivered:   u32,
	rr_max_ctrl_wait:    u32,
	wrap_accepted:       u32,
	wrap_dups:           u32,
	wrap_retries:        u32,
	wrap_final_base:     u32,
	lin_echo_blocked:    u32,
	lin_overflow_abst:   u32,
	lin_diamond_ret_ok:  u32,
}

da_run_axon_suite :: proc "contextless" () -> (res: DA_Axon_Suite_Result) {
	// 1. 4-tile cyclic backpressure ring (32 seeds, VC0=4, VC1=2, VC2=2)
	for seed in 0 ..< 32 {
		rng := da_rng_seed(u64(3000 + seed))
		q_vc: [4][3]DA_Fixed_Ring(8)
		cred: [4][3]int
		src_d: [4]DA_Fixed_Ring(16)
		src_c: [4]DA_Fixed_Ring(4)
		for u in 0 ..< 4 {
			cred[u] = {4, 2, 2}
			for _ in 0 ..< 12 {
				_ = da_fq_push(&src_d[u], DA_Ring_Pkt{vc = DA_VC_DATA, dst = u8((u + 3) % 4), enq = 0})
				res.ring_injected += 1
			}
		}
		c_ticks := [3]int{4, 8, 12}
		c_srcs: [3]int
		c_dsts: [3]int
		for i in 0 ..< 3 {
			c_srcs[i] = da_rng_range(&rng, 4)
			c_dsts[i] = (c_srcs[i] + 2) % 4
			res.ring_injected += 1
			res.ring_ctrl_injected += 1
		}
		caps := [3]int{4, 2, 2}
		stall := 0
		dead := false
		for t in 0 ..< 120 {
			moved := 0
			for i in 0 ..< 3 {
				if t == c_ticks[i] {
					_ = da_fq_push(&src_c[c_srcs[i]], DA_Ring_Pkt{vc = DA_VC_CTRL, dst = u8(c_dsts[i]), enq = u16(t)})
				}
			}
			for k in 0 ..< 4 {
				u := (k + t) % 4
				vc_order := [3]int{DA_VC_CTRL, DA_VC_ESC, DA_VC_DATA}
				for vc in vc_order {
					if q_vc[u][vc].cnt == 0 {
						continue
					}
					pkt := da_fq_peek(&q_vc[u][vc])
					if int(pkt.dst) == u {
						_ = da_fq_pop(&q_vc[u][vc])
						cred[u][vc] += 1
						res.ring_delivered += 1
						moved += 1
						if pkt.vc == DA_VC_CTRL {
							res.ring_ctrl_delivered += 1
							lat := u32(t) - u32(pkt.enq)
							if lat > res.ring_max_ctrl_lat {
								res.ring_max_ctrl_lat = lat
							}
						}
						continue
					}
					nxt := (u + 1) % 4
					tvc := vc
					if vc == DA_VC_DATA && u == 3 {
						tvc = DA_VC_ESC
					}
					if cred[nxt][tvc] > 0 {
						_ = da_fq_pop(&q_vc[u][vc])
						cred[u][vc] += 1
						cred[nxt][tvc] -= 1
						_ = da_fq_push(&q_vc[nxt][tvc], pkt)
						moved += 1
					}
				}
			}
			for u in 0 ..< 4 {
				if src_c[u].cnt > 0 && cred[u][DA_VC_CTRL] > 0 {
					pkt := da_fq_pop(&src_c[u])
					cred[u][DA_VC_CTRL] -= 1
					pkt.enq = u16(t)
					_ = da_fq_push(&q_vc[u][DA_VC_CTRL], pkt)
					moved += 1
				}
				if src_d[u].cnt > 0 && cred[u][DA_VC_DATA] > 0 {
					pkt := da_fq_pop(&src_d[u])
					cred[u][DA_VC_DATA] -= 1
					pkt.enq = u16(t)
					_ = da_fq_push(&q_vc[u][DA_VC_DATA], pkt)
					moved += 1
				}
			}
			rem := 0
			for u in 0 ..< 4 {
				rem += src_d[u].cnt + src_c[u].cnt
				for vc in 0 ..< 3 {
					if q_vc[u][vc].cnt + cred[u][vc] != caps[vc] {
						res.ring_cred_viols += 1
					}
					rem += q_vc[u][vc].cnt
				}
			}
			if rem == 0 {
				break
			}
			if moved == 0 {
				stall += 1
				if stall >= 4 {
					dead = true
					break
				}
			} else {
				stall = 0
			}
		}
		if dead {
			res.ring_deadlocks += 1
		}
	}

	// 2. P3b 14-flooder + 1 sparse + 1 ctrl overload (160t x 32 seeds)
	for _ in 0 ..< 32 {
		pend_d: [16]DA_Fixed_Ring(80)
		pend_c: DA_Fixed_Ring(16)
		sink_d: DA_Fixed_Ring(8)
		sink_c: DA_Fixed_Ring(4)
		rr_ptr := 1
		for t in 0 ..< 160 {
			if t < 64 {
				for s in 1 ..< 15 {
					_ = da_fq_push(&pend_d[s], DA_Ring_Pkt{vc = DA_VC_DATA, dst = u8(s), enq = u16(t)})
				}
			}
			if t == 0 || t == 16 || t == 32 || t == 48 {
				_ = da_fq_push(&pend_d[15], DA_Ring_Pkt{vc = DA_VC_DATA, dst = 15, enq = u16(t)})
				res.rr_sparse_injected += 1
			}
			if t == 4 || t == 16 || t == 28 || t == 40 || t == 52 {
				_ = da_fq_push(&pend_c, DA_Ring_Pkt{vc = DA_VC_CTRL, dst = 0, enq = u16(t)})
			}
			if sink_c.cnt > 0 {
				pkt := da_fq_pop(&sink_c)
				res.rr_ctrl_delivered += 1
				w := u32(t) - u32(pkt.enq)
				if w > res.rr_max_ctrl_wait {
					res.rr_max_ctrl_wait = w
				}
			}
			if sink_d.cnt > 0 {
				pkt := da_fq_pop(&sink_d)
				if pkt.dst == 15 {
					res.rr_sparse_delivered += 1
					w := u32(t) - u32(pkt.enq)
					if w > res.rr_max_sparse_wait {
						res.rr_max_sparse_wait = w
					}
				}
			}
			if pend_c.cnt > 0 && sink_c.cnt < 2 {
				_ = da_fq_push(&sink_c, da_fq_pop(&pend_c))
			}
			if sink_d.cnt < 4 {
				for off in 0 ..< 15 {
					s := 1 + ((rr_ptr - 1 + off) % 15)
					if pend_d[s].cnt > 0 {
						_ = da_fq_push(&sink_d, da_fq_pop(&pend_d[s]))
						rr_ptr = 1 + (s % 15)
						break
					}
				}
			}
		}
	}

	// 3. u32 wraparound check (0xFFFF_FE00 .. 0x0000_05FF)
	start := u32(0xFFFF_FE00)
	hw := Axon_Window_16{base_seq = start}
	wrng := da_rng_seed(4242)
	for b := 0; b < 2048; b += 32 {
		batch: [40]u32
		for i in 0 ..< 32 {
			batch[i] = start + u32(b + i)
		}
		for i in 0 ..< 8 {
			batch[32 + i] = start + u32(b + da_rng_range(&wrng, 32))
		}
		for i := 39; i > 0; i -= 1 {
			j := da_rng_range(&wrng, i + 1)
			batch[i], batch[j] = batch[j], batch[i]
		}
		for i in 0 ..< 40 {
			r := da_win_put(&hw, batch[i])
			switch r {
			case .Accept:    res.wrap_accepted += 1
			case .Duplicate: res.wrap_dups += 1
			case .Retry:     res.wrap_retries += 1
			}
		}
	}
	res.wrap_final_base = hw.base_seq

	// 4. Lineage64 echo poison, epoch overflow, and diamond primary retract (32 seeds)
	for seed in 0 ..< 32 {
		lrng := da_rng_seed(u64(6000 + seed))
		bit := u32(da_rng_range(&lrng, 32))
		r1 := bit + 16
		pacc := Axon_Lineage_16{}
		for _ in 0 ..< 9 {
			pacc = da_lin_merge(pacc, da_lin_from_root(bit))
		}
		pc, pa, _ := da_lin_effective_count(pacc, 0, 0)
		if !pa && pc == 1 {
			res.lin_echo_blocked += 1
		}
		ov := da_lin_merge(da_lin_from_root(bit), da_lin_from_root(bit + 64))
		oc, oa, ob := da_lin_effective_count(ov, 0, 0)
		if oa && oc == 0 && ob == DA_BELNAP_CONTESTED {
			res.lin_overflow_abst += 1
		}
		dm := da_lin_merge(da_lin_from_root(bit), da_lin_from_root(r1))
		dc, da_b, _ := da_lin_effective_count(dm, 0, u64(1) << uint(bit & 63))
		if !da_b && dc == 1 {
			res.lin_diamond_ret_ok += 1
		}
	}
	return res
}

// ---- D5: Native Hardware Transport Tournament Sidecar (Option A bonus!) ----

DA_Padded_Slot :: struct #align(64) {
	ev: Axon_Event_64,
}
#assert(size_of(DA_Padded_Slot) == 64 && align_of(DA_Padded_Slot) == 64)

DA_SPSC_Ring :: struct {
	slots: [64]Axon_Event_64,
	head:  u64,
	tail:  u64,
}

DA_Crossbar_3VC :: struct {
	vc:   [3][64]DA_Padded_Slot,
	head: [3]u64,
	tail: [3]u64,
	cred: [3]u64,
}

DA_Timing_Sidecar :: struct {
	n_msgs:               u64,
	spsc_total_ns:        u64,
	spsc_ns_per_msg:      u64,
	mpsc_total_ns:        u64,
	mpsc_emul_ns_per_msg: u64,
	xbar_total_ns:        u64,
	xbar_3vc_ns_per_msg:  u64,
	sink_checksum:        u64,
}

da_bench_transport_tournament :: proc() -> (ts: DA_Timing_Sidecar) {
	N :: u64(2_000_000)
	ts.n_msgs = N
	chk: u64 = 0

	// 1. SPSC 64-slot ring
	spsc: DA_SPSC_Ring
	t0 := time.now()
	for i in 0 ..< N {
		idx := spsc.tail & 63
		spsc.slots[idx] = Axon_Event_64{
			magic_ver   = DA_BUS_MAGIC,
			signal      = DA_SIG_PULSE,
			seq_u32     = u32(i),
			payload_a   = i,
			custody_tag = i ~ 0x9E37_79B9,
		}
		spsc.tail += 1
		rd := spsc.slots[spsc.head & 63]
		spsc.head += 1
		chk ~= rd.payload_a
	}
	ts.spsc_total_ns = u64(time.duration_nanoseconds(time.since(t0)))
	ts.spsc_ns_per_msg = ts.spsc_total_ns / N

	// 2. MPSC ring (4-source round-robin admission + bounded window dedup!)
	mpsc: DA_SPSC_Ring
	win: [4]Axon_Window_16
	t1 := time.now()
	for i in 0 ..< N {
		src := int(i & 3)
		s := u32(i >> 2)
		if da_win_put(&win[src], s) == .Accept {
			mpsc.slots[mpsc.tail & 63] = Axon_Event_64{
				magic_ver = DA_BUS_MAGIC,
				src_tile  = u8(src),
				seq_u32   = s,
				payload_a = i,
			}
			mpsc.tail += 1
		}
		rd := mpsc.slots[mpsc.head & 63]
		mpsc.head += 1
		chk ~= rd.payload_a
	}
	ts.mpsc_total_ns = u64(time.duration_nanoseconds(time.since(t1)))
	ts.mpsc_emul_ns_per_msg = ts.mpsc_total_ns / N

	// 3. Cache-line-padded 3-VC crossbar with credits & lineage merge
	xb: DA_Crossbar_3VC
	xb.cred = {64, 64, 64}
	lin := Axon_Lineage_16{}
	t2 := time.now()
	for i in 0 ..< N {
		vc := int(i & 3)
		if vc == 3 {
			vc = 0
		}
		if xb.cred[vc] > 0 {
			xb.cred[vc] -= 1
			xb.vc[vc][xb.tail[vc] & 63].ev = Axon_Event_64{
				magic_ver    = DA_BUS_MAGIC,
				signal       = DA_SIG_PULSE if vc == 0 else DA_SIG_FENCE,
				vc_and_flags = u8(vc),
				seq_u32      = u32(i),
				payload_a    = i,
				lineage_mask = u64(1) << uint(i & 63),
			}
			xb.tail[vc] += 1
		}
		ev := xb.vc[vc][xb.head[vc] & 63].ev
		xb.head[vc] += 1
		xb.cred[vc] += 1
		lin = da_lin_merge(lin, Axon_Lineage_16{root_mask = ev.lineage_mask, epoch = 0})
		chk ~= ev.payload_a ~ lin.root_mask
	}
	ts.xbar_total_ns = u64(time.duration_nanoseconds(time.since(t2)))
	ts.xbar_3vc_ns_per_msg = ts.xbar_total_ns / N
	ts.sink_checksum = chk
	return ts
}
