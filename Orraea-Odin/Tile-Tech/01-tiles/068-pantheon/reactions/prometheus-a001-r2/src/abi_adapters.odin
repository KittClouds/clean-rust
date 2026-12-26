package prometheus_r2

// ============================================================================
// PANTHEON-PROMETHEUS-a001-R2 · Layer I · The Living Wire
// Explicit Field-Level ABI Adapters, Integrity Checks, Config & Accounting
//
// Zero float, zero `do`, zero hardware division in hot kernels.
// Zero `transmute` between `axon_tile.Axon_Event_64` and `dendrite_axon.Axon_Event_64`.
// ============================================================================

import axt "../../../../axon_tile/src"
import da  "../../../../dendrite_axon/src"
import qst "../../../../qst-v3/src"

// ---- Compile-Time Layout Verification of BOTH 64 B Donor Event Structs ----
#assert(size_of(axt.Axon_Event_64) == 64 && align_of(axt.Axon_Event_64) == 64)
#assert(offset_of(axt.Axon_Event_64, seq) == 0)
#assert(offset_of(axt.Axon_Event_64, epoch) == 4)
#assert(offset_of(axt.Axon_Event_64, root_mask) == 8)
#assert(offset_of(axt.Axon_Event_64, payload) == 16)
#assert(offset_of(axt.Axon_Event_64, src_id) == 32)
#assert(offset_of(axt.Axon_Event_64, dst_id) == 34)
#assert(offset_of(axt.Axon_Event_64, vc) == 36)
#assert(offset_of(axt.Axon_Event_64, op) == 37)
#assert(offset_of(axt.Axon_Event_64, belnap) == 38)
#assert(offset_of(axt.Axon_Event_64, hops) == 39)
#assert(offset_of(axt.Axon_Event_64, flags) == 40)
#assert(offset_of(axt.Axon_Event_64, reserved0) == 42)
#assert(offset_of(axt.Axon_Event_64, crc32) == 44)
#assert(offset_of(axt.Axon_Event_64, tag_u64) == 48)
#assert(offset_of(axt.Axon_Event_64, lin_epoch) == 56)
#assert(offset_of(axt.Axon_Event_64, lin_flags) == 60)
#assert(offset_of(axt.Axon_Event_64, reserved1) == 62)

#assert(size_of(da.Axon_Event_64) == 64 && align_of(da.Axon_Event_64) == 64)
#assert(offset_of(da.Axon_Event_64, magic_ver) == 0)
#assert(offset_of(da.Axon_Event_64, signal) == 4)
#assert(offset_of(da.Axon_Event_64, vc_and_flags) == 5)
#assert(offset_of(da.Axon_Event_64, src_tile) == 6)
#assert(offset_of(da.Axon_Event_64, belnap) == 7)
#assert(offset_of(da.Axon_Event_64, seq_u32) == 8)
#assert(offset_of(da.Axon_Event_64, src_gen_u32) == 12)
#assert(offset_of(da.Axon_Event_64, tick_t) == 16)
#assert(offset_of(da.Axon_Event_64, payload_a) == 24)
#assert(offset_of(da.Axon_Event_64, payload_b) == 32)
#assert(offset_of(da.Axon_Event_64, lineage_mask) == 40)
#assert(offset_of(da.Axon_Event_64, lineage_epoch) == 48)
#assert(offset_of(da.Axon_Event_64, lineage_flags) == 52)
#assert(offset_of(da.Axon_Event_64, ref_count) == 54)
#assert(offset_of(da.Axon_Event_64, custody_tag) == 56)

// Adapter-reserved bit in axt.lin_flags for DA_LF_RETRACTED (avoids colliding with AXT_LF_* bits 0..3)
ADAPTER_AXT_LF_RETRACTED :: u16(1 << 4)
// Adapter sideband bits inside da.vc_and_flags (bits 0..1 = vc, bit 2 = quiesced, bit 3 = fenced)
ADAPTER_DA_VCF_QUIESCED  :: u8(1 << 2)
ADAPTER_DA_VCF_FENCED    :: u8(1 << 3)

ABI_Sidecar :: struct {
	dst_id:    u16,
	hops:      u8,
	flags:     u16,
	tick_t:    u64,
	ref_count: u16,
}

// ---- Deterministic SplitMix64 (local campaign utility) ----
R2_Rng :: struct {
	s: u64,
}

r2_rng_seed :: #force_inline proc "contextless" (seed: u64) -> R2_Rng {
	return R2_Rng{s = seed * 0x9E37_79B9_7F4A_7C15 + 0xBF58_476D_1CE4_E5B9}
}

r2_rng_u64 :: #force_inline proc "contextless" (r: ^R2_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

r2_mix64 :: #force_inline proc "contextless" (h, x: u64) -> u64 {
	z := h ~ (x + 0x9E37_79B9_7F4A_7C15 + (h << 6) + (h >> 2))
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

// ---- Explicit Adapter Full-Frame Unkeyed Integrity Digest (NOT cryptographic auth) ----
adapter_compute_tag :: proc "contextless" (ev: ^axt.Axon_Event_64) -> u64 {
	h := u64(0x5052_4F4D_5232_0001) // "PROMR2\0\1"
	h = r2_mix64(h, u64(ev.seq) | (u64(ev.epoch) << 32))
	h = r2_mix64(h, ev.root_mask)
	h = r2_mix64(h, u64(ev.payload[0]))
	h = r2_mix64(h, u64(ev.payload[1]))
	meta := u64(ev.src_id) | (u64(ev.dst_id) << 16) | (u64(ev.vc) << 32) |
		(u64(ev.op) << 40) | (u64(ev.belnap) << 48) | (u64(ev.hops) << 56)
	h = r2_mix64(h, meta)
	tail := u64(ev.flags) | (u64(ev.reserved0) << 16) | (u64(ev.crc32) << 32)
	h = r2_mix64(h, tail)
	lin := u64(ev.lin_epoch) | (u64(ev.lin_flags) << 32) | (u64(ev.reserved1) << 48)
	return r2_mix64(h, lin)
}

adapter_seal_full :: proc "contextless" (ev: ^axt.Axon_Event_64) {
	axt.axt_seal_event(ev)
	ev.tag_u64 = adapter_compute_tag(ev)
}

adapter_verify_full :: proc "contextless" (ev: ^axt.Axon_Event_64) -> (crc_ok: bool, tag_ok: bool) {
	crc_ok = axt.axt_verify_event(ev)
	tag_ok = (ev.tag_u64 == adapter_compute_tag(ev))
	return crc_ok, tag_ok
}

// ---- Explicit Field-Level Conversion: axon_tile.Axon_Event_64 -> dendrite_axon.Axon_Event_64 ----
abi_op_axt_to_da :: proc "contextless" (op: axt.Axon_Op_Kind) -> (sig: u8, ok: bool) {
	switch op {
	case .Data:    return da.DA_SIG_PULSE, true
	case .Graft:   return da.DA_SIG_GRAFT, true
	case .Detach:  return da.DA_SIG_DETACH, true
	case .Quiesce: return da.DA_SIG_QUIESCE, true
	case .Wake:    return da.DA_SIG_WAKE, true
	case .Fence:   return da.DA_SIG_FENCE, true
	}
	return 0, false
}

abi_op_da_to_axt :: proc "contextless" (sig: u8) -> (op: axt.Axon_Op_Kind, ok: bool) {
	switch sig {
	case da.DA_SIG_PULSE:   return .Data, true
	case da.DA_SIG_GRAFT:   return .Graft, true
	case da.DA_SIG_DETACH:  return .Detach, true
	case da.DA_SIG_QUIESCE: return .Quiesce, true
	case da.DA_SIG_WAKE:    return .Wake, true
	case da.DA_SIG_FENCE:   return .Fence, true
	}
	return .Data, false
}

// Explicit bit-by-bit lineage flag mapping (AXT_LF_CYCLE_HIT=bit1 <-> DA_LF_CYCLE_HIT=bit2!)
abi_lin_flags_axt_to_da :: proc "contextless" (af: u16, bad_abi_fault: bool) -> (df: u16, vcf_extra: u8) {
	if bad_abi_fault {
		// Deliberate negative-control defect (PF17): raw copy without remapping bit 1 vs bit 2!
		return af, 0
	}
	if (af & axt.AXT_LF_AMBIGUOUS) != 0  { df |= da.DA_LF_AMBIGUOUS }
	if (af & axt.AXT_LF_CYCLE_HIT) != 0  { df |= da.DA_LF_CYCLE_HIT }
	if (af & ADAPTER_AXT_LF_RETRACTED) != 0 { df |= da.DA_LF_RETRACTED }
	if (af & axt.AXT_LF_QUIESCED) != 0   { vcf_extra |= ADAPTER_DA_VCF_QUIESCED }
	if (af & axt.AXT_LF_FENCED) != 0     { vcf_extra |= ADAPTER_DA_VCF_FENCED }
	return df, vcf_extra
}

abi_lin_flags_da_to_axt :: proc "contextless" (df: u16, vcf_extra: u8, bad_abi_fault: bool) -> (af: u16) {
	if bad_abi_fault {
		return df
	}
	if (df & da.DA_LF_AMBIGUOUS) != 0  { af |= axt.AXT_LF_AMBIGUOUS }
	if (df & da.DA_LF_CYCLE_HIT) != 0  { af |= axt.AXT_LF_CYCLE_HIT }
	if (df & da.DA_LF_RETRACTED) != 0  { af |= ADAPTER_AXT_LF_RETRACTED }
	if (vcf_extra & ADAPTER_DA_VCF_QUIESCED) != 0 { af |= axt.AXT_LF_QUIESCED }
	if (vcf_extra & ADAPTER_DA_VCF_FENCED) != 0   { af |= axt.AXT_LF_FENCED }
	return af
}

abi_axt_to_da :: proc "contextless" (
	src: axt.Axon_Event_64,
	tick_t: u64,
	ref_count: u16,
	bad_abi_fault := false,
) -> (dst: da.Axon_Event_64, side: ABI_Sidecar, ok: bool) {
	if src.src_id > 255 || src.vc >= axt.AXT_NUM_VC || src.belnap > axt.AXT_BELNAP_CONTESTED {
		return {}, {}, false
	}
	sig, sig_ok := abi_op_axt_to_da(src.op)
	if !sig_ok { return {}, {}, false }

	df, vcf_extra := abi_lin_flags_axt_to_da(src.lin_flags, bad_abi_fault)
	dst = da.Axon_Event_64{
		magic_ver     = da.DA_BUS_MAGIC,
		signal        = sig,
		vc_and_flags  = (src.vc & 0x03) | vcf_extra,
		src_tile      = u8(src.src_id),
		belnap        = src.belnap,
		seq_u32       = src.seq,
		src_gen_u32   = src.epoch,
		tick_t        = tick_t,
		payload_a     = u64(src.payload[0]),
		payload_b     = u64(src.payload[1]),
		lineage_mask  = src.root_mask,
		lineage_epoch = src.lin_epoch,
		lineage_flags = df,
		ref_count     = ref_count,
		custody_tag   = src.tag_u64,
	}
	if bad_abi_fault {
		// Deliberate negative-control defect (PF17): swap payload_a and payload_b!
		dst.payload_a, dst.payload_b = dst.payload_b, dst.payload_a
	}
	side = ABI_Sidecar{
		dst_id    = src.dst_id,
		hops      = src.hops,
		flags     = src.flags,
		tick_t    = tick_t,
		ref_count = ref_count,
	}
	return dst, side, true
}

abi_da_to_axt :: proc "contextless" (
	src: da.Axon_Event_64,
	side: ABI_Sidecar,
	bad_abi_fault := false,
) -> (dst: axt.Axon_Event_64, ok: bool) {
	if src.magic_ver != da.DA_BUS_MAGIC { return {}, false }
	vc := src.vc_and_flags & 0x03
	if vc >= axt.AXT_NUM_VC || src.belnap > da.DA_BELNAP_CONTESTED { return {}, false }
	op, op_ok := abi_op_da_to_axt(src.signal)
	if !op_ok { return {}, false }

	af := abi_lin_flags_da_to_axt(src.lineage_flags, src.vc_and_flags & ~u8(0x03), bad_abi_fault)
	dst = axt.Axon_Event_64{
		seq       = src.seq_u32,
		epoch     = src.src_gen_u32,
		root_mask = src.lineage_mask,
		payload   = {i64(src.payload_a), i64(src.payload_b)},
		src_id    = u16(src.src_tile),
		dst_id    = side.dst_id,
		vc        = vc,
		op        = op,
		belnap    = src.belnap,
		hops      = side.hops,
		flags     = side.flags,
		reserved0 = 0,
		crc32     = 0,
		tag_u64   = src.custody_tag,
		lin_epoch = src.lineage_epoch,
		lin_flags = af,
		reserved1 = 0,
	}
	axt.axt_seal_event(&dst)
	return dst, true
}

// ---- Payload Packing / Unpacking (Explicit Bit Layout) ----
Obs_Kind :: enum u8 {
	QST_V3    = 0,
	WALSHVEIL = 1,
	COMBINED  = 2,
}

Decoded_Payload :: struct {
	key:              u8,
	is_turned:        bool,
	obs_valid:        bool,
	obs_changed:      bool,
	obs_kind:         Obs_Kind,
	evidence_top:     i16,
	noise_level_q16:  u16,
	need_or_blocks:   u16,
	emit_tick:        u32,
	profile_16:       u16,
	ev_flags:         u8,
	schema_ver:       u8,
}

pack_payload :: proc "contextless" (dp: Decoded_Payload) -> (p: [2]i64) {
	w0 := u64(dp.key)
	if dp.is_turned   { w0 |= u64(1) << 8 }
	if dp.obs_valid   { w0 |= u64(1) << 9 }
	if dp.obs_changed { w0 |= u64(1) << 10 }
	w0 |= u64(u8(dp.obs_kind) & 3) << 11
	w0 |= u64(u16(dp.evidence_top)) << 16
	w0 |= u64(dp.noise_level_q16) << 32
	w0 |= u64(dp.need_or_blocks) << 48

	w1 := u64(dp.emit_tick)
	w1 |= u64(dp.profile_16) << 32
	w1 |= u64(dp.ev_flags) << 48
	w1 |= u64(dp.schema_ver) << 56

	return {i64(w0), i64(w1)}
}

unpack_payload :: proc "contextless" (p: [2]i64) -> (dp: Decoded_Payload) {
	w0 := u64(p[0])
	w1 := u64(p[1])
	dp.key             = u8(w0 & 0xFF)
	dp.is_turned       = ((w0 >> 8) & 1) != 0
	dp.obs_valid       = ((w0 >> 9) & 1) != 0
	dp.obs_changed     = ((w0 >> 10) & 1) != 0
	dp.obs_kind        = Obs_Kind((w0 >> 11) & 3)
	dp.evidence_top    = i16(u16((w0 >> 16) & 0xFFFF))
	dp.noise_level_q16 = u16((w0 >> 32) & 0xFFFF)
	dp.need_or_blocks  = u16((w0 >> 48) & 0xFFFF)
	dp.emit_tick       = u32(w1 & 0xFFFF_FFFF)
	dp.profile_16      = u16((w1 >> 32) & 0xFFFF)
	dp.ev_flags        = u8((w1 >> 48) & 0xFF)
	dp.schema_ver      = u8((w1 >> 56) & 0xFF)
	return dp
}

// ---- Core Enums: Reactions, Arms, Comm Policies, Habitats, Evidence State ----

Reaction_Id :: enum u8 {
	R01_LIVING_WIRE   = 0,
	R02_DUAL_OBS      = 1,
	R03_COMP_MEMORY   = 2,
	R04_LINEAGE_CONTR = 3,
	R05_ADAPTIVE_WIRE = 4,
}

REACTION_NAMES := [5]string{
	"R01_Living_Wire",
	"R02_Dual_Observation",
	"R03_Competitive_Memory",
	"R04_Lineage_Contradiction",
	"R05_Adaptive_Living_Wire",
}

Comm_Policy :: enum u8 {
	C0_CONTINUOUS  = 0,
	C1_SAMPLE_HOLD = 1,
	C2_EVENT_ONLY  = 2,
}

COMM_NAMES := [3]string{"C0_Continuous", "C1_SampleHold", "C2_EventOnly"}

Transport_Mode :: enum u8 {
	XBAR_3VC    = 0,
	SPSC_RING   = 1,
	DIRECT_CALL = 2, // Explicitly labeled non-transport control arm
}

TRANSPORT_NAMES := [3]string{"AXON_3VC_XBar", "AXON_SPSC_Ring", "Direct_Call_Ctrl"}

Topology_Mode :: enum u8 {
	STATIC        = 0,
	PREDETERMINED = 1, // Labeled non-adaptive control schedule
	ADAPTIVE      = 2, // Driven strictly by observed Receiver/Dendrite state
}

TOPO_NAMES := [3]string{"Static", "Predetermined_Ctrl", "Adaptive"}

Arm_Kind :: enum u8 {
	FULL_DENDRITE_AXON = 0,
	QST_ALONE          = 1,
	WV_ALONE           = 2,
	DIRECT_FUSION      = 3,
	DIRECT_CALL        = 4,
	NO_FEEDBACK        = 5,
	STATIC_TOPO        = 6,
	PREDET_TOPO        = 7,
	OBS_A_REMOVED      = 8,
	OBS_B_REMOVED      = 9,
	NO_LINEAGE         = 10,
	NO_RETRACT_EXPIRE  = 11,
	QST_ONEHOT_CTRL    = 12,
	SPSC_TRANSPORT     = 13,
	AXON_C0            = 14,
	AXON_C1            = 15,
	AXON_C2            = 16,
}

ARM_NAMES := [17]string{
	"Full_Dendrite_AXON",
	"QST_V3_Alone",
	"WALSHVEIL_Alone",
	"Direct_Fusion",
	"Direct_Call_Equiv",
	"No_Feedback",
	"Static_Topology",
	"Predetermined_Topology",
	"Obs_A_Removed",
	"Obs_B_Removed",
	"Lineage_Disabled",
	"Retract_Expire_Disabled",
	"QST_OneHot_Control",
	"AXON_SPSC_Arm",
	"AXON_C0_Continuous",
	"AXON_C1_SampleHold",
	"AXON_C2_EventOnly",
}

Evidence_State :: enum u8 {
	NONE      = 0,
	NEW       = 1,
	HELD      = 2,
	REPEATED  = 3,
	DELAYED   = 4,
	EXPIRED   = 5,
	RETRACTED = 6,
	CONTESTED = 7,
}

Habitat_Id :: enum u8 {
	H00_CLEAN_STATIONARY = 0,
	H01_ABRUPT_REVERSAL  = 1,
	H02_GRADUAL_TRANS    = 2,
	H03_RAPID_CHANGES    = 3,
	H04_INDEP_NOISE      = 4,
	H05_SHARED_CORR      = 5,
	H06_BURSTY_NOISE     = 6,
	H07_COMPLEMENTARY    = 7,
	H08_OBSERVER_DISAGREE= 8,
	H09_OBSERVER_OUTAGE  = 9,
	H10_DELAYED_DELIVERY = 10,
	H11_REORDERED        = 11,
	H12_DUPLICATE        = 12,
	H13_QUEUE_PRESSURE   = 13,
	H14_TEMP_DISCONNECT  = 14,
	H15_RECURRING        = 15,
}

HABITAT_NAMES := [16]string{
	"H00_Clean_Stationary",
	"H01_Abrupt_Reversal",
	"H02_Gradual_Transition",
	"H03_Rapid_Changes",
	"H04_Independent_Noise",
	"H05_Shared_Correlated_Noise",
	"H06_Bursty_Markov_Noise",
	"H07_Complementary_Observers",
	"H08_Observer_Disagreement",
	"H09_Observer_Outage",
	"H10_Delayed_Delivery",
	"H11_Reordered_Delivery",
	"H12_Duplicate_Delivery",
	"H13_Queue_Pressure",
	"H14_Temporary_Disconnection",
	"H15_Recurring_Regimes",
}

// ---- Reaction Configuration (Canonicalizable) ----
Reaction_Config :: struct {
	reaction:        Reaction_Id,
	arm:             Arm_Kind,
	qst_k:           u16,       // 16, 64, or 256
	qst_sign:        qst.Sign,  // EITHER or KNOWN
	qst_eager:       bool,
	use_onehot_ctrl: bool,
	wv_label_odd:    bool,      // false = STANDARD (m=2, 4 probes), true = ODD_PARITY (m=3, 8 probes)
	enable_obs_a:    bool,
	enable_obs_b:    bool,
	use_dendrite:    bool,      // true = native DENDRITE (GS i128 + Dendrite_Slot_32), false = direct fusion
	use_gs_weight:   bool,      // true = exact DA_GS_Basis orthogonal novelty gating
	use_feedback:    bool,      // true = strictly 1-tick delayed causal feedback to da_slot_learn
	use_lineage:     bool,      // true = axt_lin_* & da_lin_* provenance & cycle dedup
	use_retract_exp: bool,      // true = retraction & expiration active
	transport:       Transport_Mode,
	comm_policy:     Comm_Policy,
	topo_mode:       Topology_Mode,
	heartbeat_ticks: u16,       // e.g. 0 (none), 8, 16, 32
	expire_ttl:      u16,       // e.g. 12, 24, 48, 255
	drain_cap:       u8,        // max pops per tick from AXON (1..8)
	adapt_err_thr:   u8,        // adaptive topology error trigger (3..7 of 16)
	adapt_conf_thr:  u8,        // adaptive conflict trigger (2..6)
	slot_switch_thr: u8,        // dendritic slot race switch margin (2..5)
}

config_canonical_id :: proc "contextless" (c: Reaction_Config) -> u64 {
	h := u64(0xC0FF_EE20_2612_2401)
	w0 := u64(c.reaction) | (u64(c.arm) << 8) | (u64(c.qst_k) << 16) | (u64(c.qst_sign) << 32) |
		(u64(c.qst_eager) << 40) | (u64(c.use_onehot_ctrl) << 41) | (u64(c.wv_label_odd) << 42) |
		(u64(c.enable_obs_a) << 43) | (u64(c.enable_obs_b) << 44) | (u64(c.use_dendrite) << 45) |
		(u64(c.use_gs_weight) << 46) | (u64(c.use_feedback) << 47) | (u64(c.use_lineage) << 48) |
		(u64(c.use_retract_exp) << 49)
	h = r2_mix64(h, w0)
	w1 := u64(c.transport) | (u64(c.comm_policy) << 8) | (u64(c.topo_mode) << 16) |
		(u64(c.heartbeat_ticks) << 24) | (u64(c.expire_ttl) << 40)
	h = r2_mix64(h, w1)
	w2 := u64(c.drain_cap) | (u64(c.adapt_err_thr) << 8) | (u64(c.adapt_conf_thr) << 16) | (u64(c.slot_switch_thr) << 24)
	return r2_mix64(h, w2)
}

// ---- Test-Only Fault Injection (ALL FALSE in clean build & principal reactor) ----
Fault_Config :: struct {
	inject_receiver_bypass:  bool, // PF17: bypass AXON, read sender directly
	inject_ignore_qst:       bool, // PF00/PF17: zero QST-V3 output
	inject_ignore_wv:        bool, // PF00/PF10/PF17: zero WALSHVEIL output
	inject_ignore_dendrite:  bool, // PF00/PF09/PF17: bypass DENDRITE computation
	inject_ignore_axon:      bool, // PF00/PF17: bypass AXON transport
	inject_disable_delay:    bool, // PF17: force delivery delay to 0
	inject_bad_abi:          bool, // PF17: break field-level ABI conversion
	inject_unmatched_replay: bool, // PF17: perturb history seed between paired arms
	inject_dup_inflation:    bool, // PF17: bypass window/lineage dedup
}

// ---- Exact Measurement Accounting (Section 15) ----
Run_Counters :: struct {
	trials:                   u64,
	env_ticks:                u64,
	qst_calls:                u64,
	qst_transforms:           u64,
	qst_skips:                u64,
	wv_calls:                 u64,
	wv_probes:                u64,
	wv_parseval_ok:           u64,
	dendrite_slot_preds:      u64,
	dendrite_slot_learns:     u64,
	dendrite_gs_adds:         u64,
	dendrite_gs_projs:        u64,
	dendrite_dup_prunes:      u64,
	axon_send_attempts:       u64,
	axon_accepted_ops:        u64,
	axon_ctrl_ops:            u64,
	axon_actual_enqueues:     u64,
	axon_actual_deliveries:   u64,
	axon_pending_at_end:      u64,
	axon_discarded_queued:    u64,
	axon_wire_dups_injected:  u64,
	suppressed_observations:  u64,
	dropped_messages:         u64,
	dormant_suppressed:       u64,
	dup_rejects:              u64,
	seq_rejects:              u64,
	epoch_rejects:            u64,
	integrity_rejects:        u64,
	lineage_cycle_hits:       u64,
	lineage_ambig_contested:  u64,
	lineage_retract_hits:     u64,
	feedback_events:          u64,
	topo_changes:             u64,
	abi_axt_to_da_calls:      u64,
	abi_da_to_axt_calls:      u64,
	adapter_overhead_ns:      u64,
	evid_counts:              [8]u64, // indexed by Evidence_State
	conservation_violations:  u64,
	// Exact rational scoring numerators/denominators (never truncated!)
	correct_num:              u64,
	correct_den:              u64,
	post_shift_num:           u64,
	post_shift_den:           u64,
	conflict_handled_num:     u64,
	conflict_handled_den:     u64,
	retained_return_num:      u64,
	retained_return_den:      u64,
	obsolete_interf_num:      u64,
	obsolete_interf_den:      u64,
	outage_survive_num:       u64,
	outage_survive_den:       u64,
	wire_bytes:               u64,
	trajectory_digest:        u64,
}

counters_add :: proc "contextless" (dst: ^Run_Counters, src: ^Run_Counters) {
	dst.trials                  += src.trials
	dst.env_ticks               += src.env_ticks
	dst.qst_calls               += src.qst_calls
	dst.qst_transforms          += src.qst_transforms
	dst.qst_skips               += src.qst_skips
	dst.wv_calls                += src.wv_calls
	dst.wv_probes               += src.wv_probes
	dst.wv_parseval_ok          += src.wv_parseval_ok
	dst.dendrite_slot_preds     += src.dendrite_slot_preds
	dst.dendrite_slot_learns    += src.dendrite_slot_learns
	dst.dendrite_gs_adds        += src.dendrite_gs_adds
	dst.dendrite_gs_projs       += src.dendrite_gs_projs
	dst.dendrite_dup_prunes     += src.dendrite_dup_prunes
	dst.axon_send_attempts      += src.axon_send_attempts
	dst.axon_accepted_ops       += src.axon_accepted_ops
	dst.axon_ctrl_ops           += src.axon_ctrl_ops
	dst.axon_actual_enqueues    += src.axon_actual_enqueues
	dst.axon_actual_deliveries  += src.axon_actual_deliveries
	dst.axon_pending_at_end     += src.axon_pending_at_end
	dst.axon_discarded_queued   += src.axon_discarded_queued
	dst.axon_wire_dups_injected += src.axon_wire_dups_injected
	dst.suppressed_observations += src.suppressed_observations
	dst.dropped_messages        += src.dropped_messages
	dst.dormant_suppressed      += src.dormant_suppressed
	dst.dup_rejects             += src.dup_rejects
	dst.seq_rejects             += src.seq_rejects
	dst.epoch_rejects           += src.epoch_rejects
	dst.integrity_rejects       += src.integrity_rejects
	dst.lineage_cycle_hits      += src.lineage_cycle_hits
	dst.lineage_ambig_contested += src.lineage_ambig_contested
	dst.lineage_retract_hits    += src.lineage_retract_hits
	dst.feedback_events         += src.feedback_events
	dst.topo_changes            += src.topo_changes
	dst.abi_axt_to_da_calls     += src.abi_axt_to_da_calls
	dst.abi_da_to_axt_calls     += src.abi_da_to_axt_calls
	dst.adapter_overhead_ns     += src.adapter_overhead_ns
	for i in 0 ..< 8 { dst.evid_counts[i] += src.evid_counts[i] }
	dst.conservation_violations += src.conservation_violations
	dst.correct_num             += src.correct_num
	dst.correct_den             += src.correct_den
	dst.post_shift_num          += src.post_shift_num
	dst.post_shift_den          += src.post_shift_den
	dst.conflict_handled_num    += src.conflict_handled_num
	dst.conflict_handled_den    += src.conflict_handled_den
	dst.retained_return_num     += src.retained_return_num
	dst.retained_return_den     += src.retained_return_den
	dst.obsolete_interf_num     += src.obsolete_interf_num
	dst.obsolete_interf_den     += src.obsolete_interf_den
	dst.outage_survive_num      += src.outage_survive_num
	dst.outage_survive_den      += src.outage_survive_den
	dst.wire_bytes              += src.wire_bytes
}
