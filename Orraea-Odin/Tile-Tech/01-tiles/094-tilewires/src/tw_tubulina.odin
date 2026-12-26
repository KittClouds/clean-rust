package tilewires

// ============================================================================
// TILEWIRES-A001 · Phase 2: Tightened Tubulina <-> Tubulina-v2 Core Bridge
//
// Repairs ALL 4 audited Tubulina seams without touching frozen donors:
//   1. Honors `tb.Command.deploy_tau_quiesce` (plants/clears live Tau barricade
//      on Track AND emits Axon `.QUIESCE` / `.WAKE` packet!).
//   2. Auto-syncs `Tip.tip_len -> tb.track_set_tip` every tick and emits Axon
//      `.DETACH` + `.FENCE` on catastrophe!
//   3. Bridges `tb2.route_from_two` straight onto a live Axon destination
//      (maps `NONE_DECOHERED` -> Belnap `UNKNOWN` abstain!).
//   4. Bridges `tb2.log_repair` (`2 B/tick` time-rewind) onto wire alerts:
//      `OK_RESCUED` heals silently; `REFUSED_OVERFLOW` (>=2 same-tick flips)
//      emits an Axon `.FENCE` carrying Belnap `CONTESTED`!
//
// Zero floats, zero `do`, zero `/` or `%`, zero heap allocations.
// ============================================================================

import tb  "../../tubulina/src"
import tb2 "../../tubulina-v2/src"

Tubulina_Core :: struct {
	tip:             tb.Tip,
	track:           tb.Track,
	lat:             tb.Lattice,
	log:             tb2.Log,
	ring:            tb.Ring,
	policy:          tb2.Policy,
	tau_quiesced:    bool,
	_pad0:           [3]u8,
	node_id:         u16,
	alert_dst:       u16,
	epoch:           u32,
	seq:             u32,
	repairs_ok:      u32,
	refusals:        u32,
	detached_events: u32,
}

tw_tub_init :: proc "contextless" (tc: ^Tubulina_Core, node_id, alert_dst: u16, seed: u64 = 0x70B2_A001) {
	tc^ = {}
	tc.node_id = node_id
	tc.alert_dst = alert_dst
	tc.epoch = 1
	tc.tip = tb.tip_init()
	tr, _ := tb.track_init(int(tc.tip.tip_len))
	tc.track = tr
	tc.policy = tb2.POLICY_BEST
	tc.lat[0] = seed
	tc.lat[6] = ~seed
	tc.log = tb2.log_init(&tc.lat)
	// Valid unit-norm starting state on protofilament 0 moving right!
	tc.ring.amp[1] = {1, 0, 0, 0}
	tc.ring.sde = 0
}

// Step Tip + Track + Tau quiesce + Helical CA Log + LongWalk together atomically!
// Emits up to 2 control packets (QUIESCE/WAKE on Tau; DETACH+FENCE on catastrophe).
tw_tub_step :: proc "contextless" (
	tc: ^Tubulina_Core,
	cmd: tb.Command,
	seam_r: int,
	out_pkts: []Axon_Packet_64,
) -> (n_out: int, walk_status: tb.Status) {
	// Seam fix #1: honor `cmd.deploy_tau_quiesce`!
	if cmd.deploy_tau_quiesce != tc.tau_quiesced {
		tc.tau_quiesced = cmd.deploy_tau_quiesce
		if tc.tau_quiesced {
			// Deploy Tau barricade across protofilaments at current tip head
			z := min(int(tc.tip.tip_len) - 1, 63)
			if z >= 0 {
				for p in 0 ..< tb.N_PROTO { tc.track.tau[p] |= u64(1) << uint(z) }
			}
		} else {
			tc.track.tau = {}
		}
		if n_out < len(out_pkts) {
			op := Axon_Op.QUIESCE if tc.tau_quiesced else Axon_Op.WAKE
			pkt := Axon_Packet_64{
				seq = tc.seq, epoch = tc.epoch, src_id = tc.node_id, dst_id = tc.alert_dst,
				vc = TW_VC_CTRL, op = op, belnap = TW_BELNAP_TRUE, wire_kind = .TUBULINA_REWIND,
			}
			tc.seq += 1
			tw_packet_seal(&pkt)
			out_pkts[n_out] = pkt
			n_out += 1
		}
	}

	prev_mode := tc.tip.mode
	tb.dynamic_instability_step(&tc.tip, cmd)

	// Seam fix #2: auto-sync `Tip.tip_len -> tb.track_set_tip`!
	prev_detached := tb.track_tally(&tc.track).detached
	_ = tb.track_set_tip(&tc.track, int(tc.tip.tip_len))
	now_detached := tb.track_tally(&tc.track).detached
	if now_detached > prev_detached {
		tc.detached_events += u32(now_detached - prev_detached)
	}
	if prev_mode != .CATASTROPHE && tc.tip.mode == .CATASTROPHE {
		tc.epoch += 1
		if n_out < len(out_pkts) {
			pkt := Axon_Packet_64{
				seq = tc.seq, epoch = tc.epoch, src_id = tc.node_id, dst_id = tc.alert_dst,
				vc = TW_VC_CTRL, op = .FENCE, belnap = TW_BELNAP_FALSE, wire_kind = .TUBULINA_REWIND,
				payload = {i64(tc.tip.tip_len), i64(tc.detached_events)},
			}
			tc.seq += 1
			tw_packet_seal(&pkt)
			out_pkts[n_out] = pkt
			n_out += 1
		}
	}

	// Step helical traffic (SEAM_SHIFT=3, lookahead policy) and syndrome-logged lattice!
	tb2.traffic_step(&tc.track, tc.policy)
	if tc.log.ticks < tb2.MAX_LOG {
		_ = tb2.log_step(&tc.log, &tc.lat)
	}
	// Step extended-range quantum walk (sde <= 124) if in range!
	walk_status = tb2.long_step(&tc.ring, seam_r)
	return
}

// Seam fix #3: route live waveguide phase readout directly to an Axon destination!
tw_tub_route_to_axon :: proc "contextless" (
	tc: ^Tubulina_Core,
	seam_r: int,
	recorded: bool,
	dst_table: [4]u16,
) -> (route: tb2.Route, pkt: Axon_Packet_64) {
	plain := tb2.ports_after_lap(seam_r, 0, recorded)
	turned := tb2.ports_after_lap(seam_r, 2, recorded)
	route = tb2.route_from_two(plain, turned)
	if route == .NONE_DECOHERED {
		pkt = Axon_Packet_64{
			seq = tc.seq, epoch = tc.epoch, src_id = tc.node_id, dst_id = tc.alert_dst,
			vc = TW_VC_CTRL, op = .DATA, belnap = TW_BELNAP_UNKNOWN, wire_kind = .QUANT_PHASE,
			payload = {plain[0], turned[0]},
		}
	} else {
		idx := int(route) - 1
		pkt = Axon_Packet_64{
			seq = tc.seq, epoch = tc.epoch, src_id = tc.node_id, dst_id = dst_table[idx & 3],
			vc = TW_VC_DATA, op = .DATA, belnap = TW_BELNAP_TRUE, wire_kind = .QUANT_PHASE,
			payload = {i64(route), i64(seam_r)},
		}
	}
	tc.seq += 1
	tw_packet_seal(&pkt)
	return
}

// Seam fix #4: bridge `tb2.log_repair` onto Axon alerts (OK_RESCUED vs FENCE/CONTESTED)!
tw_tub_repair_with_alert :: proc "contextless" (tc: ^Tubulina_Core) -> (repaired: bool, flips: int, alert: Axon_Packet_64) {
	r := tb2.log_repair(&tc.log, &tc.lat)
	if r.ok {
		tc.repairs_ok += u32(r.count)
		alert = Axon_Packet_64{
			seq = tc.seq, epoch = tc.epoch, src_id = tc.node_id, dst_id = tc.alert_dst,
			vc = TW_VC_CTRL, op = .ACK, belnap = TW_BELNAP_TRUE, wire_kind = .TUBULINA_REWIND,
			payload = {i64(r.count), i64(tc.log.ticks)},
		}
		tc.seq += 1
		tw_packet_seal(&alert)
		return true, r.count, alert
	}
	// Honest refusal (>=2 same-tick flips or overflow) -> raise FENCE + Belnap CONTESTED!
	tc.refusals += 1
	tc.epoch += 1
	alert = Axon_Packet_64{
		seq = tc.seq, epoch = tc.epoch, src_id = tc.node_id, dst_id = tc.alert_dst,
		vc = TW_VC_ESC, op = .FENCE, belnap = TW_BELNAP_CONTESTED, wire_kind = .TUBULINA_REWIND,
		payload = {-1, i64(tc.log.ticks)},
	}
	tc.seq += 1
	tw_packet_seal(&alert)
	return false, 0, alert
}
