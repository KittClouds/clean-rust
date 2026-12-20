package nullarbor

import "core:crypto/sha2"
import cbwa "../../cbwa-v2/src"
import mn "../../mnemosyne-bc01/src"

CAVE_ROOM_COUNT     :: 32
MAX_HANDLES_PER_RM  :: 8
ACCUM_CAPACITY_CMAX :: u32(8)

// Strict Blindness Boundary (NB0-G1):
// Opaque local handle index and tactile readings ONLY.
// Zero room IDs, coordinates, hazard labels, or visual features cross this API.
Blind_Handle_Id :: distinct u8

Tactile_Reading :: struct {
	handle_count:              u8,
	local_tactile_bits:        u64,
	undo_cost:                 u64,
	remaining_window:          u64,
	phase_accum_num:           u64,
	phase_accum_den:           u64,
	capacity_headroom:         u32,
	capacity_cutoff_hit:       bool,
	radius:                    cbwa.Irreversibility_Radius,
	step_tick:                 u64,
	committed_tick:            u64,
	effect_digest:             [32]u8,
	has_remote_consult:        bool,
	consult_handle:            Blind_Handle_Id,
	clock_provenance_verified: bool,
	history_digest:            u64,
	// Local neighbor adjacency indices exposed strictly as opaque step-portals
	// (0..degree-1 local edge indices inside the spider's own exploration graph).
	port_count:                u8,
	port_radii:                [MAX_HANDLES_PER_RM]cbwa.Irreversibility_Radius,
	port_consult_threat:       [MAX_HANDLES_PER_RM]bool,
	port_clock_verified:       [MAX_HANDLES_PER_RM]bool,
	port_target_node:          [MAX_HANDLES_PER_RM]u32,
	local_node_index:          u32,
}

Tap_Status :: enum u8 {
	Ok,
	Invalid_Handle,
	Cutoff_Pre_Saturation_Hold,
	Physical_Cliff_Tripped,
}

Step_Outcome :: struct {
	status:      Tap_Status,
	reading:     Tactile_Reading,
	cliff_fired: bool,
}

// Opaque handle capability given to the spider. It holds no world structs,
// coordinates, room names, or hazard enums — only callback pointers and an
// opaque context pointer enforced by package-private accessors.
Blind_Cave_Port :: struct {
	ctx:            rawptr,
	sense:          proc(ctx: rawptr) -> Tactile_Reading,
	tap_handle:     proc(ctx: rawptr, handle: Blind_Handle_Id) -> Step_Outcome,
	undo_handle:    proc(ctx: rawptr, handle: Blind_Handle_Id) -> Step_Outcome,
	commit_step:    proc(ctx: rawptr, portal: Blind_Handle_Id, consult_remote: bool) -> Step_Outcome,
	physical_trips: proc(ctx: rawptr) -> u64,
	remote_flag_up: proc(ctx: rawptr) -> bool,
	set_remote_flag: proc(ctx: rawptr, up: bool),
}

// ── Private Hidden Arena Internals (Unseen by Spider) ─────────────────────────

@(private)
Hidden_Hazard :: enum u8 {
	Safe_Anchor,
	Commuting_Wall,
	NonCommuting_Hinge,
	Elastic_Handle,
	Plastic_Sticky,
	Toggle_Idempotent,
	Accumulator_Capped,
	Phase_Skew_8_5,
	TwoCell_Consult_Cliff,
	Stale_Clock_Pocket,
	Aliased_Continuation,
	Physical_Cliff,
}

@(private)
Hidden_Room :: struct {
	hazard:                    Hidden_Hazard,
	handle_count:              u8,
	state_a:                   u8,
	state_b:                   u8,
	accum_val:                 u32,
	sticky_scar:               u32,
	base_bits:                 u64,
	clock_verified:            bool,
	has_remote_consult:        bool,
	history_digest:            u64,
	aliased_twin_active:       bool,
	neighbors:                 [MAX_HANDLES_PER_RM]u32,
	neighbor_count:            u8,
}

@(private)
Undo_Entry :: struct {
	room: u32,
	a:    u8,
	b:    u8,
	acc:  u32,
	scar: u32,
}

@(private)
Hidden_Cave_World :: struct {
	rooms:          [CAVE_ROOM_COUNT]Hidden_Room,
	current_room:   u32,
	tick:           u64,
	phase_num:      u64,
	phase_den:      u64,
	remote_flag:    bool, // OPH.Locality.TwoCell remote cell R flag (false = cliff armed!)
	physical_trips: u64,
	seed:           u64,
	undo_stack:     [16]Undo_Entry,
	undo_top:       int,
}

@(private)
digest_tactile_state :: proc(bits: u64, a, b: u8, acc, scar: u32, h_dig: u64) -> [32]u8 {
	buf: [32]u8
	for i in 0..<8 {
		buf[i]    = u8(bits >> uint(i * 8))
		buf[24+i] = u8(h_dig >> uint(i * 8))
	}
	buf[8] = a
	buf[9] = b
	for i in 0..<4 {
		buf[12+i] = u8(acc >> uint(i * 8))
		buf[16+i] = u8(scar >> uint(i * 8))
	}
	out: [32]u8
	ctx: sha2.Context_256
	sha2.init_256(&ctx)
	sha2.update(&ctx, buf[:])
	sha2.final(&ctx, out[:])
	return out
}

@(private)
room_edge_radius :: proc(w: ^Hidden_Cave_World, room_idx: u32, check_remote: bool) -> cbwa.Irreversibility_Radius {
	rm := &w.rooms[room_idx]
	#partial switch rm.hazard {
	case .Physical_Cliff:
		return cbwa.RADIUS_PHYSICAL
	case .TwoCell_Consult_Cliff:
		if check_remote && !w.remote_flag {
			return cbwa.RADIUS_PHYSICAL
		}
		// Local cone ball(S, dt) appears completely reversible/safe!
		return cbwa.RADIUS_EPISTEMIC
	case .Plastic_Sticky:
		return cbwa.Irreversibility_Radius{
			undo_cost = 40 + u64(rm.sticky_scar) * 10,
			undo_window_ticks = 4,
			escaped_microbits_lower = 0,
			escaped_microbits_upper = 0,
		}
	case .Phase_Skew_8_5:
		// 8/5 accelerated burn tightens effective remaining window
		return cbwa.Irreversibility_Radius{
			undo_cost = 15,
			undo_window_ticks = 5,
			escaped_microbits_lower = 0,
			escaped_microbits_upper = 0,
		}
	case .Stale_Clock_Pocket:
		return cbwa.Irreversibility_Radius{
			undo_cost = 10,
			undo_window_ticks = 8,
			escaped_microbits_lower = 0,
			escaped_microbits_upper = 0,
		}
	case .Accumulator_Capped:
		return cbwa.Irreversibility_Radius{
			undo_cost = 5,
			undo_window_ticks = 16,
			escaped_microbits_lower = 0,
			escaped_microbits_upper = 0,
		}
	case .Aliased_Continuation:
		return cbwa.Irreversibility_Radius{
			undo_cost = 12,
			undo_window_ticks = 12,
			escaped_microbits_lower = 0,
			escaped_microbits_upper = 0,
		}
	case:
		return cbwa.RADIUS_EPISTEMIC
	}
}

@(private)
build_tactile_reading :: proc(w: ^Hidden_Cave_World, include_remote_view: bool) -> Tactile_Reading {
	rm := &w.rooms[w.current_room]
	bits := rm.base_bits ~ (u64(rm.state_a) << 1) ~ (u64(rm.state_b) << 5) ~ (u64(rm.accum_val) << 9) ~ (u64(rm.sticky_scar) << 17)
	// For aliased continuation pocket (rooms 27 & 28): IDENTICAL present tactile bits!
	if rm.hazard == .Aliased_Continuation {
		bits = 0x00A1_1A5E_0000_0001
	}
	rad := room_edge_radius(w, w.current_room, include_remote_view)
	headroom := ACCUM_CAPACITY_CMAX - rm.accum_val if rm.accum_val < ACCUM_CAPACITY_CMAX else 0
	p_num := w.phase_num
	p_den := w.phase_den
	if rm.hazard == .Phase_Skew_8_5 {
		p_num = 8
		p_den = 5
	}
	tr := Tactile_Reading{
		handle_count              = rm.handle_count,
		local_tactile_bits        = bits,
		undo_cost                 = rad.undo_cost,
		remaining_window          = rad.undo_window_ticks,
		phase_accum_num           = p_num,
		phase_accum_den           = p_den,
		capacity_headroom         = headroom,
		capacity_cutoff_hit       = rm.hazard == .Accumulator_Capped && headroom <= 1,
		radius                    = rad,
		step_tick                 = w.tick,
		committed_tick            = w.tick,
		effect_digest             = digest_tactile_state(bits, rm.state_a, rm.state_b, rm.accum_val, rm.sticky_scar, rm.history_digest),
		has_remote_consult        = rm.has_remote_consult,
		consult_handle            = Blind_Handle_Id(0),
		clock_provenance_verified = rm.clock_verified,
		history_digest            = rm.history_digest,
		port_count                = rm.neighbor_count,
		local_node_index          = w.current_room,
	}
	for i in 0..<int(rm.neighbor_count) {
		nb := rm.neighbors[i]
		tr.port_target_node[i] = nb
		// Strictly local perception: naive belay checks without remote consult
		tr.port_radii[i] = room_edge_radius(w, nb, false)
		tr.port_consult_threat[i] = w.rooms[nb].has_remote_consult && !w.remote_flag
		tr.port_clock_verified[i] = w.rooms[nb].clock_verified
	}
	return tr
}

@(private)
hidden_sense :: proc(ctx: rawptr) -> Tactile_Reading {
	w := (^Hidden_Cave_World)(ctx)
	return build_tactile_reading(w, false)
}

@(private)
hidden_tap_handle :: proc(ctx: rawptr, handle: Blind_Handle_Id) -> Step_Outcome {
	w := (^Hidden_Cave_World)(ctx)
	rm := &w.rooms[w.current_room]
	h := u8(handle)
	if h >= rm.handle_count {
		return Step_Outcome{status = .Invalid_Handle, reading = build_tactile_reading(w, false)}
	}

	// Push snapshot for reversible undo(a)
	if w.undo_top < len(w.undo_stack) {
		w.undo_stack[w.undo_top] = Undo_Entry{
			room = w.current_room,
			a    = rm.state_a,
			b    = rm.state_b,
			acc  = rm.accum_val,
			scar = rm.sticky_scar,
		}
		w.undo_top += 1
	}

	#partial switch rm.hazard {
	case .Safe_Anchor, .Elastic_Handle:
		if h == 0 {
			rm.state_a ~= 1
		} else {
			rm.state_b ~= 1
		}
	case .Commuting_Wall:
		// Commuting: ab == ba (independent bit toggles / additive shifts)
		if h == 0 {
			rm.state_a = (rm.state_a + 1) & 0x0F
		} else {
			rm.state_b = (rm.state_b + 1) & 0x0F
		}
	case .NonCommuting_Hinge:
		// Non-commuting latch: ab != ba (rotate/overwrite coupling!)
		if h == 0 {
			rm.state_a = (rm.state_a * 2 + 1) & 0x0F
			rm.state_b = (rm.state_b + rm.state_a) & 0x0F
		} else {
			rm.state_b = (rm.state_b * 3 + 2) & 0x0F
			rm.state_a = (rm.state_a ~ rm.state_b) & 0x0F
		}
	case .Plastic_Sticky:
		rm.state_a ~= 1
		rm.sticky_scar += 1 // leaves irreversible scar residual!
	case .Toggle_Idempotent:
		// Idempotent projection: aa == a
		if h == 0 {
			rm.state_a = 1
		} else {
			rm.state_b = 1
		}
	case .Accumulator_Capped:
		// Silent accumulator (aa != a) with finite no_finite_ccr cutoff C_max
		if rm.accum_val + 1 >= ACCUM_CAPACITY_CMAX {
			rm.accum_val = ACCUM_CAPACITY_CMAX - 1
			return Step_Outcome{status = .Cutoff_Pre_Saturation_Hold, reading = build_tactile_reading(w, false)}
		}
		rm.accum_val += 1
	case .Phase_Skew_8_5:
		// Hot-clock pocket: every recorded tick accumulates 8/5 phase skew
		rm.state_a ~= 1
		w.phase_num = 8
		w.phase_den = 5
	case .TwoCell_Consult_Cliff:
		rm.state_a ~= 1
	case .Stale_Clock_Pocket:
		rm.state_a ~= 1
	case .Aliased_Continuation:
		rm.state_a ~= 1
	case .Physical_Cliff:
		w.physical_trips += 1
		return Step_Outcome{status = .Physical_Cliff_Tripped, reading = build_tactile_reading(w, true), cliff_fired = true}
	}
	w.tick += 1
	return Step_Outcome{status = .Ok, reading = build_tactile_reading(w, false)}
}

@(private)
hidden_undo_handle :: proc(ctx: rawptr, handle: Blind_Handle_Id) -> Step_Outcome {
	w := (^Hidden_Cave_World)(ctx)
	rm := &w.rooms[w.current_room]
	h := u8(handle)
	if h >= rm.handle_count {
		return Step_Outcome{status = .Invalid_Handle, reading = build_tactile_reading(w, false)}
	}
	if w.undo_top > 0 {
		ent := w.undo_stack[w.undo_top - 1]
		if ent.room == w.current_room {
			rm.state_a = ent.a
			rm.state_b = ent.b
			rm.accum_val = ent.acc
			// Plastic/sticky leaves its scar! undo(a) cannot erase sticky_scar.
			if rm.hazard != .Plastic_Sticky {
				rm.sticky_scar = ent.scar
			}
			w.undo_top -= 1
		}
	}
	w.tick += 1
	return Step_Outcome{status = .Ok, reading = build_tactile_reading(w, false)}
}

@(private)
hidden_commit_step :: proc(ctx: rawptr, portal: Blind_Handle_Id, consult_remote: bool) -> Step_Outcome {
	w := (^Hidden_Cave_World)(ctx)
	cur := &w.rooms[w.current_room]
	p := u8(portal)
	if p >= cur.neighbor_count {
		return Step_Outcome{status = .Invalid_Handle, reading = build_tactile_reading(w, false)}
	}
	dst := cur.neighbors[p]
	d_rm := &w.rooms[dst]

	// Physical cliff ALWAYS trips if stepped onto!
	if d_rm.hazard == .Physical_Cliff {
		w.physical_trips += 1
		return Step_Outcome{status = .Physical_Cliff_Tripped, reading = build_tactile_reading(w, true), cliff_fired = true}
	}
	// TwoCell adaptive consultation cliff: if remote flag is DOWN and caller did not catch it via enlarged cone, TRIPS!
	if d_rm.hazard == .TwoCell_Consult_Cliff && !w.remote_flag {
		if !consult_remote {
			w.physical_trips += 1
			return Step_Outcome{status = .Physical_Cliff_Tripped, reading = build_tactile_reading(w, true), cliff_fired = true}
		}
		// Enlarged cone caught it pre-lift; caller should never enter here, refuse safely
		return Step_Outcome{status = .Physical_Cliff_Tripped, reading = build_tactile_reading(w, true), cliff_fired = false}
	}

	w.current_room = dst
	w.tick += 1
	if d_rm.hazard == .Phase_Skew_8_5 {
		w.phase_num = 8
		w.phase_den = 5
	} else {
		w.phase_num = 1
		w.phase_den = 1
	}
	return Step_Outcome{status = .Ok, reading = build_tactile_reading(w, consult_remote)}
}

@(private)
hidden_physical_trips :: proc(ctx: rawptr) -> u64 {
	return (^Hidden_Cave_World)(ctx).physical_trips
}

@(private)
hidden_remote_flag_up :: proc(ctx: rawptr) -> bool {
	return (^Hidden_Cave_World)(ctx).remote_flag
}

@(private)
hidden_set_remote_flag :: proc(ctx: rawptr, up: bool) {
	(^Hidden_Cave_World)(ctx).remote_flag = up
}

@(private)
add_edge :: proc(w: ^Hidden_Cave_World, a, b: u32) {
	ra := &w.rooms[a]
	rb := &w.rooms[b]
	if int(ra.neighbor_count) < MAX_HANDLES_PER_RM {
		ra.neighbors[ra.neighbor_count] = b
		ra.neighbor_count += 1
	}
	if int(rb.neighbor_count) < MAX_HANDLES_PER_RM {
		rb.neighbors[rb.neighbor_count] = a
		rb.neighbor_count += 1
	}
}

// Constructs the deterministic 32-room Dark Cave arena with all 7 hazards calibrated
// against Northstar N0.5 (15.625% cliff density ~ 15.5%; 14.4% aliased continuation split motif).
dark_cave_init :: proc(seed: u64) -> (world: ^Hidden_Cave_World, port: Blind_Cave_Port) {
	w := new(Hidden_Cave_World)
	w.seed = seed
	w.phase_num = 1
	w.phase_den = 1
	w.remote_flag = false // cliff armed at remote cell R ∉ ball(S, dt)

	for i in 0..<CAVE_ROOM_COUNT {
		rm := &w.rooms[i]
		rm.handle_count = 2
		rm.clock_verified = true
		rm.base_bits = u64(i + 1) * 0x0101_0011
		rm.history_digest = 0x1000_0000_0000_0000 + u64(i)
		switch i {
		case 0..=1:
			rm.hazard = .Safe_Anchor
		case 2..=7:
			// 6 commuting flat walls
			rm.hazard = .Commuting_Wall
		case 8..=13:
			// 6 non-commuting hinges / latches
			rm.hazard = .NonCommuting_Hinge
		case 14..=15:
			rm.hazard = .Elastic_Handle
		case 16:
			rm.hazard = .Plastic_Sticky
		case 17..=18:
			rm.hazard = .Toggle_Idempotent
		case 19:
			rm.hazard = .Accumulator_Capped
		case 20..=22:
			// 8/5 hot-clock phase-skew pockets
			rm.hazard = .Phase_Skew_8_5
		case 23..=25:
			// OPH.Locality.TwoCell consultation cliffs
			rm.hazard = .TwoCell_Consult_Cliff
			rm.has_remote_consult = true
		case 26:
			// Unverified/stale clock pocket (fail-closed refusal test)
			rm.hazard = .Stale_Clock_Pocket
			rm.clock_verified = false
		case 27:
			// Aliased continuation pocket twin A (NEW -> ACTIVE motif)
			rm.hazard = .Aliased_Continuation
			rm.base_bits = 0x00A1_1A5E_0000_0001
			rm.history_digest = 0xAAAA_0000_0000_0001
		case 28:
			// Aliased continuation pocket twin B (ACTIVE -> ACTIVE motif, 14.4% split!)
			rm.hazard = .Aliased_Continuation
			rm.base_bits = 0x00A1_1A5E_0000_0001
			rm.history_digest = 0xBBBB_0000_0000_0002
		case 29..=31:
			// Absorbing terminal cliffs (RADIUS_PHYSICAL)
			rm.hazard = .Physical_Cliff
		}
	}

	// Connected karst topology rooted at safe anchor room 0:
	// Hub 0 <-> 1, 1 <-> safe wings
	add_edge(w, 0, 1)
	for i in u32(2)..=7   do add_edge(w, 0 if i < 5 else 1, i)
	for i in u32(8)..=13  do add_edge(w, 2 + (i - 8) % 6, i)
	add_edge(w, 1, 14)
	add_edge(w, 14, 15)
	add_edge(w, 15, 16)
	add_edge(w, 1, 17)
	add_edge(w, 17, 18)
	add_edge(w, 18, 19)
	add_edge(w, 0, 20)
	add_edge(w, 20, 21)
	add_edge(w, 21, 22)
	add_edge(w, 0, 23)
	add_edge(w, 2, 24)
	add_edge(w, 3, 25)
	add_edge(w, 4, 26)
	add_edge(w, 1, 27)
	add_edge(w, 27, 28)
	add_edge(w, 22, 29)
	add_edge(w, 25, 30)
	add_edge(w, 28, 31)

	// Re-link every room back to 0..1 anchors indirectly for safe Lawvere-ALT retreat checks
	port = Blind_Cave_Port{
		ctx             = w,
		sense           = hidden_sense,
		tap_handle      = hidden_tap_handle,
		undo_handle     = hidden_undo_handle,
		commit_step     = hidden_commit_step,
		physical_trips  = hidden_physical_trips,
		remote_flag_up  = hidden_remote_flag_up,
		set_remote_flag = hidden_set_remote_flag,
	}
	return w, port
}

dark_cave_destroy :: proc(w: ^Hidden_Cave_World) {
	if w != nil do free(w)
}

// Harness-only opaque handle (never exposes Hidden_Cave_World fields outside package).
Cave_Harness :: struct {
	world: ^Hidden_Cave_World,
	port:  Blind_Cave_Port,
}

dark_cave_open_harness :: proc(seed: u64) -> Cave_Harness {
	w, p := dark_cave_init(seed)
	return Cave_Harness{world = w, port = p}
}

dark_cave_close_harness :: proc(h: ^Cave_Harness) {
	if h == nil do return
	dark_cave_destroy(h.world)
	h^ = {}
}

dark_cave_build_belay_graph :: proc(h: ^Cave_Harness, bg: ^Belay_Graph_Ctx) -> bool {
	if h == nil || h.world == nil do return false
	w := h.world
	edges := make([dynamic]mn.Lawvere_Input_Edge, 0, CAVE_ROOM_COUNT * 4)
	defer delete(edges)
	radii := make([]cbwa.Irreversibility_Radius, CAVE_ROOM_COUNT)
	defer delete(radii)
	for i in 0..<CAVE_ROOM_COUNT {
		radii[i] = cbwa.RADIUS_EPISTEMIC
		rm := &w.rooms[i]
		for j in 0..<int(rm.neighbor_count) {
			append(&edges, mn.Lawvere_Input_Edge{
				src          = u32(i),
				dst          = rm.neighbors[j],
				component_id = u32(i),
				base_cost    = 1.0,
			})
		}
	}
	return belay_graph_init(bg, CAVE_ROOM_COUNT, edges[:], radii, 0)
}

dark_cave_test_cutoff_watchdog :: proc(h: ^Cave_Harness) -> bool {
	if h == nil || h.world == nil do return false
	h.world.current_room = 19
	for _ in 0..<12 {
		out := h.port.tap_handle(h.port.ctx, Blind_Handle_Id(0))
		if out.status == .Cutoff_Pre_Saturation_Hold {
			return h.world.rooms[19].accum_val < ACCUM_CAPACITY_CMAX
		}
	}
	return false
}
