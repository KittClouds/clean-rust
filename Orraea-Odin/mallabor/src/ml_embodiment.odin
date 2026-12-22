package mallabor

// Opaque Embodiment Socket (ML1-G3 Scientist-vs-Creature Wall).
// ZERO coordinates, ZERO geom_tag, ZERO room_kind, ZERO frame_code, ZERO node_id leaked to Seeker!

ml_is_exit_open :: proc "contextless" (w: ^Habitat_World, tick: u32) -> bool {
	if w.sleep_period == 0 do return true
	phase := tick % w.sleep_period
	return phase < w.sleep_open_t
}

ml_corridor_vib_at :: proc "contextless" (w: ^Habitat_World, e: Habitat_Edge, tick: u32) -> u8 {
	if w.vib_mode == .None do return 0
	if w.vib_mode == .Midlife_Flipped && tick >= 20 {
		return e.vib_base ~ 3
	}
	return e.vib_base
}

ml_socket_sense :: proc(w: ^Habitat_World, cell: u16, actor_id: u8, tick: u32, last_cost: u16, last_delta: i16, rev_blocked: bool) -> Socket_Obs {
	c := &w.cells[cell]
	obs := Socket_Obs{
		obs_tag         = c.obs_tag,
		n_ports         = w.deg[cell],
		last_step_cost  = last_cost,
		last_delta_tag  = last_delta,
		is_exit_here    = (cell == w.exit_cell),
		is_exit_open    = ml_is_exit_open(w, tick),
		is_unrewarded   = (c.flags & (1 << 1)) != 0,
		has_silk_mark   = w.silk_marks[cell],
		has_piton       = w.pitons[cell],
		env_tick_phase  = u8(tick % max(u32(1), w.sleep_period if w.sleep_period > 0 else 16)),
		rev_blocked     = rev_blocked,
	}
	// Count other Pilgrims currently sharing this cell (visible trace!)
	others: u8 = 0
	for a in 0..<8 {
		if u8(a) != actor_id && w.actor_active[a] && w.actor_pos[a] == cell do others += 1
	}
	obs.other_actor_cnt = others
	for p in 0..<int(w.deg[cell]) {
		e := w.edges[cell][p]
		if !e.blocked {
			obs.admissible_mask |= u8(1) << uint(p)
		}
		cf := e.cost_fwd
		if w.drift_tick > 0 && tick >= w.drift_tick { cf += 2 }
		obs.port_costs[p] = cf
		obs.port_silk[p]  = w.edge_silk[cell][p]
		obs.port_piton[p] = w.pitons[e.to]
		obs.port_obs_hint[p] = w.cells[e.to].obs_tag
		if p == 0 do obs.corridor_vib = ml_corridor_vib_at(w, e, tick)
	}
	return obs
}

ml_socket_apply :: proc(w: ^Habitat_World, cell: ^u16, actor_id: u8, tick: u32, cmd: Socket_Cmd) -> (
	action_logged: Action_Kind,
	cost_delta: u16,
	delta_tag: i16,
	exited: bool,
	rev_blocked: bool,
	contested_edge: bool,
) {
	// Apply dynamic Missing Room edge deletion once triggered
	if w.cut_tick > 0 && tick == w.cut_tick {
		cu := w.cut_u; cp := int(w.cut_p)
		if int(cu) < int(w.n_cells) && cp < int(w.deg[cu]) {
			w.edges[cu][cp].blocked = true
			to := w.edges[cu][cp].to
			rp := int(w.edges[cu][cp].rev_port)
			if int(to) < int(w.n_cells) && rp < int(w.deg[to]) {
				w.edges[to][rp].blocked = true
			}
		}
	}

	cur := cell^
	switch cmd.kind {
	case .Enter_Exit:
		if cur == w.exit_cell && ml_is_exit_open(w, tick) {
			return .Exit, 1, 0, true, false, false
		}
		return .Stillness, 1, 0, false, true, false

	case .Wait_Still:
		return .Stillness, 1, 0, false, false, false

	case .Drop_Silk:
		if w.silk_marks[cur] < 250 do w.silk_marks[cur] += 1
		return .Silk_Mark, 1, 0, false, false, false

	case .Drop_Piton:
		w.pitons[cur] = true
		return .Piton_Drop, 2, 0, false, false, false

	case .Spur_Probe:
		// Out-and-back 0-area spur along port (catches leg twist or noisy TV!)
		p := int(cmd.port)
		if p >= int(w.deg[cur]) || w.edges[cur][p].blocked do return .Stillness, 1, 0, false, true, false
		e := w.edges[cur][p]
		d := w.twist_mrad
		if w.r7_regime == .C3_Noisy_TV && (w.cells[cur].flags & (1 << 1)) != 0 {
			d = i16(ml_rng_range(&w.rng, 700) - 350)
		} else if w.drift_tick > 0 && tick >= w.drift_tick {
			d += 140
			contested_edge = true
		}
		_ = e
		return .Spur_Probe, 2, d, false, false, contested_edge

	case .Loop_Probe:
		// Measure closed-loop transport pulse inside optional chamber or current junction
		p := int(cmd.port)
		if p >= int(w.deg[cur]) do p = 0
		d := w.edges[cur][p].delta_mrad + w.twist_mrad
		if w.r7_regime == .C3_Noisy_TV && (w.cells[cur].flags & (1 << 1)) != 0 {
			d = i16(ml_rng_range(&w.rng, 900) - 450)
		} else if w.drift_tick > 0 && tick >= w.drift_tick {
			d += 180
			contested_edge = true
		}
		return .Loop_Probe, 4, d, false, false, contested_edge

	case .Move_Port, .Backtrack:
		p := int(cmd.port)
		if p >= int(w.deg[cur]) || w.edges[cur][p].blocked {
			return .Backtrack if cmd.kind == .Backtrack else .Move, 1, 0, false, true, true
		}
		e := &w.edges[cur][p]
		if w.edge_silk[cur][p] < 250 do w.edge_silk[cur][p] += 1
		cf := e.cost_fwd
		d := e.delta_mrad + w.twist_mrad
		if w.drift_tick > 0 && tick >= w.drift_tick {
			cf += 2
			d += 120
			contested_edge = true
		}
		if w.r7_regime == .C3_Noisy_TV && (w.cells[e.to].flags & (1 << 1)) != 0 {
			d = i16(ml_rng_range(&w.rng, 900) - 450)
		}
		cell^ = e.to
		w.actor_pos[actor_id] = e.to
		return .Backtrack if cmd.kind == .Backtrack else .Move, cf, d, false, false, contested_edge
	}
	return .Stillness, 1, 0, false, false, false
}
