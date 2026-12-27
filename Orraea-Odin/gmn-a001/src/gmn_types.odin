package gmn_a001

// ============================================================================
// GMN-A001 · GOO Mesh Network (Fault-Tolerant, Autoscaling 2D/3D Hybrid Goo
//            with Embedded Live CAP Ex-Nihilo & TileWires-Style Custom API)
//
// Obeys all proven physical & architectural laws:
//   - MYCELIUM-SIGNAL-A001: Ceiling-packing (IMPULSE_CEIL / STEALTH_FLAT 252),
//     w=1 K=2 fiber-optic cladding, adaptive cold->warm relays (r=6->r=3) with
//     honest E_relay_in billing, active echo flush, HYBRID (PHYSIS->TERO).
//   - CAP-EX-NIHILO-GOO-SWEEP-A001: Live unmodified CAP Ex-Nihilo (G0..G5,
//     C=G+E, 0 drift), >=62.5% density snapshots, full C=G+E rehydration for
//     w=1 wires (zero 1-edge-break), stealth-boosted residuals, conserved 3D
//     Z-bridge, mandatory counterfactual lifecycle (reversals + wakes).
//   - TILEWIRES-A001/A002: Declarative wiring DSL, Axon_Packet_64 CRC seals,
//     static DRC, Belnap quarantine, Fano PG(2,2) topology helper.
//
// Zero floats, zero `do`, zero hardware `/` or `%` inside src/*.odin.
// Authority: proposed · Qualification: HOLD · Review: ai_only_self_audit
// ============================================================================

import tw "../../tilewires/src"
import ex "../../cap-hildi-ex-nihilo-a001/src"

GMN_MAGIC        :: u32(0x474D_4E31) // "GMN1"
GMN_MAX_POOLS    :: 8
GMN_MAX_NODES    :: 32
GMN_MAX_WIRES    :: 64
GMN_MAX_2D_CELLS :: 256 // up to 16x16
GMN_MAX_3D_CELLS :: 64  // 4x4x4 CFL-safe deg=6 (s_k=10)
GMN_MAX_1D_CELLS :: 64  // up to 64-hop relay trunk (s_k=8)
GMN_STEALTH_CAP  :: u32(252) // strictly < theta_write = 256 (0 active scars!)
GMN_THETA_STEALTH :: u32(256)

Pool_Dim :: enum u8 {
	DIM_1D_TRUNK = 0, // 1D long-range adaptive relay trunk (up to 64 hops, s_k=8)
	DIM_2D       = 1, // 2D sheet (8x8 -> 12x12 -> 16x16 autoscaling, s_k=9)
	DIM_3D       = 2, // 3D cube (4x4x4, deg=6, s_k=10)
}

Goo_Chemistry :: enum u8 {
	FROZEN = 0,
	PHYSIS = 1, // gradient-driven
	TERO   = 2, // flux-driven
	HYBRID = 3, // PHYSIS ignite (K < 24) -> TERO hold (K >= 24)
}

Gmn_Wire_Kind :: enum u8 {
	GOO_CLAD_LANE   = 0, // w=1 K=104 core flanked by K=2 cladding (zero crosstalk!)
	GOO_RELAY_TRUNK = 1, // Long-range 1D trunk with cold(r=6)->warm(r=3) autoscaling relays
	CAP_Z_BRIDGE    = 2, // Conserved 3D cross-layer CAP bridge (zero drift, 0 energy loss)
	AXON_CRC_DIRECT = 3, // Direct TileWires CRC-sealed Axon_Packet_64 link
}

Drive_Mode :: enum u8 {
	IMPULSE_CEIL = 0, // Unconstrained ceiling punch (max raw speed/efficiency)
	STEALTH_FLAT = 1, // Dirichlet flat-top <= 252 < theta_write=256 (0 active scars!)
	RESID_BOOST  = 2, // Predictive-coding: CAP carries G, GOO sends stealth-boosted residual E!
}

Gmn_Port_Kind :: enum u8 {
	SCALAR_PRED   = 0,
	RESIDUAL_ERR  = 1,
	CRYSTAL_LAW   = 2,
	CONTROL_FENCE = 3,
}

Gmn_Drc_Code :: enum u8 {
	OK                     = 0,
	ERR_INVALID_POOL       = 1,
	ERR_INVALID_NODE       = 2,
	ERR_OUT_OF_BOUNDS      = 3,
	ERR_BAD_WIDTH          = 4,
	ERR_DUPLICATE_WIRE     = 5,
	ERR_SELF_LOOP          = 6,
	ERR_ZBRIDGE_NEEDS_3D   = 7,
	ERR_STEALTH_AMP_UNSAFE = 8,
	ERR_PORT_MISMATCH      = 9,
	ERR_CAPACITY           = 10,
}

Gmn_Drc_Report :: struct {
	ok:         bool,
	errors:     u16,
	codes:      [16]Gmn_Drc_Code,
	code_count: u8,
	digest:     u64,
}

// Exact integer energy conservation ledger (zero double-counting, zero hidden relay power!)
Gmn_Energy_Ledger :: struct {
	e_tx_in:      u64,
	e_relay_in:   u64,
	e_rx:         u64,
	e_damp_lin:   u64,
	e_damp_floor: u64,
	e_resid:      u64,
	e_outside:    u64,
	e_flushed:    u64,
	d_meas_write: u64,
	neg_clamps:   u32,
	ops:          u64,
}

gmn_lerr :: #force_inline proc "contextless" (l: ^Gmn_Energy_Ledger) -> i64 {
	lhs := i64(l.e_tx_in + l.e_relay_in)
	rhs := i64(l.e_rx + l.e_damp_lin + l.e_damp_floor + l.e_resid + l.e_outside + l.e_flushed)
	return lhs - rhs
}

@(private)
iabs32 :: #force_inline proc "contextless" (x: i32) -> u32 {
	return u32(-x if x < 0 else x)
}

Gmn_Pool_Id :: u16
Gmn_Node_Id :: u16
Gmn_Wire_Id :: u16

// Adaptable 1D / 2D / 3D Hybrid Goo Pool with autoscaling geometry & embedded CAP blueprint!
Gmn_Pool :: struct {
	id:              Gmn_Pool_Id,
	active:          bool,
	dim:             Pool_Dim,
	chem:            Goo_Chemistry,
	nx:              u8, // 1D: len (<=64); 2D: W (8/12/16); 3D: 4
	ny:              u8, // 2D: H (8/12/16); 3D: 4
	nz:              u8, // 3D: 4; else 1
	s_u:             u32,
	k_min:           u32,
	k_max:           u32,
	relax_mask:      u32,
	theta_write:     u32,
	theta_q:         u32,
	k_hybrid:        u32,

	// Wave state & permeability arrays (static zero-heap, covers 1D 64, 2D 16x16, 3D 4x4x4)
	u:               [GMN_MAX_2D_CELLS]u32,
	kh:              [GMN_MAX_2D_CELLS]u32, // 1D edges / 2D horiz / 3D X edges
	kv:              [GMN_MAX_2D_CELLS]u32, // 2D vert / 3D Y edges
	kz:              [64]u32,               // 3D Z edges

	// Adaptive relay state for 1D trunks (cold r=6 -> warm r=3 autoscaling + fault bypass!)
	relay_spacing:   u8,
	relay_thr:       u8,
	relay_cool_cfg:  u8,
	relay_warm_mode: bool,
	relay_cool:      [GMN_MAX_1D_CELLS]u8,
	relay_dead:      [GMN_MAX_1D_CELLS]bool, // injected relay faults!
	relay_fires:     u32,
	relay_autoscales: u32,

	// Pool autoscaling telemetry (8x8 -> 12x12 -> 16x16 or 2D -> 3D promotion!)
	autoscale_count: u32,
	lanes_allocated: u8,
	has_crossing:    bool,

	// Embedded LIVE CAP Ex-Nihilo state pointer (owned by mesh pool bank so zero heap!)
	cap_snapshot_ok: bool,
	cap_births:      u64,
	cap_drifts:      u64,
	cap_reversals:   u64,
	cap_wakes:       u64,
	ledger:          Gmn_Energy_Ledger,
}

Gmn_Node :: struct {
	id:           Gmn_Node_Id,
	pool_id:      Gmn_Pool_Id,
	x, y, z:      u8,
	port_emit:    Gmn_Port_Kind,
	port_accept:  u8, // bitmask of accepted Gmn_Port_Kind
	epoch:        u32,
	quiesced:     bool,
	used:         bool,
	tx_packets:   u32,
	rx_packets:   u32,
	rx_refused:   u32,
	last_val:     i32,
}

Gmn_Wire :: struct {
	id:               Gmn_Wire_Id,
	src:              Gmn_Node_Id,
	dst:              Gmn_Node_Id,
	kind:             Gmn_Wire_Kind,
	drive:            Drive_Mode,
	width:            u8,  // optimal w=1 for clad lanes; >=2 for unclad self-carve
	amp_cap:          u32, // max voltage ceiling (<=252 enforced by DRC for STEALTH_FLAT!)
	has_backup:       bool,
	on_backup:        bool, // flipped true automatically on primary wire cut!
	backup_y:         u8,   // parallel backup row (sep=2, zero crosstalk!)
	primary_severed:  bool, // injected fault indicator (observed ONLY via health failure, never oracle!)
	failover_count:   u32,
	heal_count:       u32,
	delivered_e:      u64,
	delivered_pkts:   u32,
	dropped_pkts:     u32,
	used:             bool,
}

Gmn_Mesh :: struct {
	name:            string,
	pools:           [GMN_MAX_POOLS]Gmn_Pool,
	n_pools:         u16,
	nodes:           [GMN_MAX_NODES]Gmn_Node,
	n_nodes:         u16,
	wires:           [GMN_MAX_WIRES]Gmn_Wire,
	n_wires:         u16,
	drc:             Gmn_Drc_Report,
	compiled:        bool,
	tick:            u64,
	seq_gen:         u32,

	// Embedded LIVE CAP Ex-Nihilo engine (1 shared canonical state + workspace per mesh; zero heap!)
	cap_st:          ex.Ex_Canonical_State,
	cap_ws:          ex.Ex_Workspace,
	cap_diag:        ex.Ex_Diag,
	cap_genome:      ex.Ex_Genome,

	// Security & Fault Tolerance Telemetry
	crc_delivered:   u32,
	crc_refused:     u32,
	belnap_quarant:  u32,
	cap_false_births: u64,
	total_failovers: u32,
	total_heals:     u32,
	total_autoscales: u32,
	total_rehyds:    u32,
	root:            u64,
}

// Keep unused import check satisfied cleanly via type alias
Gmn_Packet_64 :: tw.Axon_Packet_64

gmn_make_packet :: #force_inline proc "contextless" (
	seq, epoch: u32, src, dst: u16, p0, p1: i64, belnap: u8 = tw.TW_BELNAP_TRUE,
) -> Gmn_Packet_64 {
	pkt := Gmn_Packet_64{
		seq       = seq,
		epoch     = epoch,
		src_id    = src,
		dst_id    = dst,
		vc        = tw.TW_VC_DATA,
		op        = .DATA,
		belnap    = belnap,
		wire_kind = .AXON_CRC,
		payload   = {p0, p1},
	}
	tw.tw_packet_seal(&pkt)
	return pkt
}

gmn_verify_packet :: #force_inline proc "contextless" (pkt: ^Gmn_Packet_64) -> bool {
	return tw.tw_packet_verify(pkt)
}
