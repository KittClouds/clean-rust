package eye_quantum_mind

import "core:crypto/hash"

EQM_MAGIC        :: u32(0x4551_4D31) // "EQM1"
EQM_ABI_VERSION  :: u32(0x0002_0500)
EQM_OCELLUS_KIND :: u8(10)           // ocellus_abi_v2.Ocellus_Kind.Quantum_Mind

EQM_BELNAP_UNKNOWN   :: u8(0)
EQM_BELNAP_TRUE      :: u8(1)
EQM_BELNAP_FALSE     :: u8(2)
EQM_BELNAP_CONTESTED :: u8(3)

EQM_FLAG_IMPOSS_OK    :: u32(1 << 0)
EQM_FLAG_CAUSAL_OK    :: u32(1 << 1)
EQM_FLAG_SIGNAL_OK    :: u32(1 << 2)
EQM_FLAG_HISTORY_OK   :: u32(1 << 3)
EQM_FLAG_CONTROLS_OK  :: u32(1 << 4)
EQM_FLAG_V2_CLIFF_OK  :: u32(1 << 5)
EQM_FLAG_V2_TAB_OK    :: u32(1 << 6)
EQM_FLAG_V2_HYBRID_OK :: u32(1 << 7)
EQM_FLAG_ABI_RECEIPT  :: u32(1 << 8)
EQM_FLAG_REFUSAL_OK   :: u32(1 << 9)

Eqm_Mother_64 :: struct #align(64) {
	magic:               u32,
	abi_version:         u32,
	flags:               u32,
	ocellus_slots_added: u32, // MUST remain 0!
	ocellus_kind:        u8,  // 10 = .Quantum_Mind
	triage_verdicts_cnt: u8,  // 4 mandatory verdicts
	clifford_circuits:   u8,
	tableau_trials:      u8,
	pm_contexts:         u16,
	coupled_contexts:    u16,
	seed_root:           u64,
	donor_tag:           u64,
	reserved0:           [24]u8,
}
#assert(size_of(Eqm_Mother_64) == 64)
#assert(align_of(Eqm_Mother_64) == 64)

Eqm_Receipt_64 :: struct #align(64) {
	magic_ver:           u32,
	belnap:              u8,
	ocellus_kind:        u8,
	abi_receipt_ok:      u8,
	refusal_ok:          u8,
	// Exact emitted Triage_Verdict + ABI Belnap_Val + Identity_Status for all 4 mandatory fixtures!
	v_imposs_verdict:    u8,
	v_imposs_belnap:     u8,
	v_causal_verdict:    u8,
	v_causal_belnap:     u8,
	v_signal_verdict:    u8,
	v_signal_belnap:     u8,
	v_history_verdict:   u8,
	v_history_belnap:    u8,
	clifford_2q_ok:      u8,
	clifford_3q_ok:      u8,
	tab_pm_ok:           u8,
	tab_ghz_ok:          u8,
	hybrid_comps:        u8,
	hybrid_splits:       u8,
	pure_splits:         u8,
	betti1_12ctx:        u8,
	pm_cf_dual_x1e6:     u32,
	pm_dual_mask:        u64,
	lossy_refused:       u8,
	inf_refused:         u8,
	classical_belnap:    u8,
	noisy_belnap:        u8,
	abi_receipt_size:    u8,
	specker_nolift_ok:   u8,
	reserved1:           u16,
	checksum_crc32:      u32, // offset 48..52
	reserved0:           [12]u8,
}
#assert(size_of(Eqm_Receipt_64) == 64)
#assert(align_of(Eqm_Receipt_64) == 64)
#assert(offset_of(Eqm_Receipt_64, checksum_crc32) == 48)

Eqm_State_64 :: struct #align(64) {
	step_clk:            u64,
	wit_imposs:          u64,
	wit_causal:          u64,
	wit_signal:          u64,
	wit_history:         u64,
	flags:               u32,
	ghz_xor_det:         u32,
	pm_row0_xor_det:     u32,
	pm_col2_xor_det:     u32,
	reserved0:           [8]u8,
}
#assert(size_of(Eqm_State_64) == 64)
#assert(align_of(Eqm_State_64) == 64)

eqm_crc32_bytes :: proc "contextless" (data: []u8) -> u32 {
	crc := u32(0xFFFF_FFFF)
	for b in data {
		crc ~= u32(b)
		for _ in 0 ..< 8 {
			m := -(crc & 1)
			crc = (crc >> 1) ~ (0xEDB8_8320 & m)
		}
	}
	return ~crc
}

eqm_sha256_bytes :: proc(data: []u8) -> (out: [32]u8) {
	d := hash.hash_bytes(.SHA256, data)
	defer delete(d)
	copy(out[:], d)
	return out
}

eqm_hex32 :: proc "contextless" (d: [32]u8) -> (out: [64]u8) {
	HEX := [16]u8{'0','1','2','3','4','5','6','7','8','9','a','b','c','d','e','f'}
	for i in 0 ..< 32 {
		out[i * 2] = HEX[d[i] >> 4]
		out[i * 2 + 1] = HEX[d[i] & 0x0F]
	}
	return out
}

eqm_make_mother :: proc "contextless" (flags: u32) -> Eqm_Mother_64 {
	return Eqm_Mother_64{
		magic               = EQM_MAGIC,
		abi_version         = EQM_ABI_VERSION,
		flags               = flags,
		ocellus_slots_added = 0,
		ocellus_kind        = EQM_OCELLUS_KIND,
		triage_verdicts_cnt = 4,
		clifford_circuits   = 5,
		tableau_trials      = 25,
		pm_contexts         = 6,
		coupled_contexts    = 12,
		seed_root           = 0x4551_4D5F_3230_3236,
		donor_tag           = 0x5155_414E_5455_4D32,
	}
}
