package via_invicta

import "core:os"

// Cold-H / CbWA exact state continuation capsule (Section 15).
// Preserves ALL mutable state: Mother, Agent arm/cfg/memory/skills/laws, pending echoes,
// Court pending dispute & hypothesis mask, lineage, RNG, cost vector, current node & tick,
// plus dynamic maze flags (proteus_done, subgoal_done).
// Verifies SHA-256 over the full body and refuses corrupted capsules!
// ZERO floats. ZERO inline `do`.

VI_COLDH_MAGIC :: u32(0x4348_5631) // "CHV1"
VI_COLDH_ABI   :: u32(0x0002_0500)

ColdH_Snapshot :: struct {
	magic:            u32,
	abi_version:      u32,
	checkpoint_kind:  u8, // 0=ordinary, 1=court_dispute, 2=partial_echo, 3=dynamic_transition, 4=inheritance_tx
	pad:              [3]u8,
	cur_node:         u32,
	prev_node:        u32,
	tick:             u32,
	proteus_done:     bool,
	subgoal_done:     bool,
	rev_blocked:      bool,
	pad2:             u8,
	agent:            Agent_State,
	sha256_digest:    [32]u8,
}

coldh_compute_body_sha :: proc(snap: ^ColdH_Snapshot) -> [32]u8 {
	body_len := int(offset_of(ColdH_Snapshot, sha256_digest))
	raw := ([^]u8)(snap)[:body_len]
	return vi_sha256_bytes(raw)
}

coldh_write :: proc(path: string, snap: ^ColdH_Snapshot) -> (ok: bool) {
	snap.magic = VI_COLDH_MAGIC
	snap.abi_version = VI_COLDH_ABI
	snap.sha256_digest = coldh_compute_body_sha(snap)
	raw := ([^]u8)(snap)[:size_of(ColdH_Snapshot)]
	err := os.write_entire_file(path, raw)
	return err == nil
}

coldh_read_verify :: proc(path: string) -> (snap: ColdH_Snapshot, ok: bool, reason: string) {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil {
		return {}, false, "file_read_error"
	}
	defer delete(data)
	if len(data) != size_of(ColdH_Snapshot) {
		return {}, false, "size_mismatch"
	}
	dst := ([^]u8)(&snap)[:size_of(ColdH_Snapshot)]
	for i in 0..<size_of(ColdH_Snapshot) {
		dst[i] = data[i]
	}
	if snap.magic != VI_COLDH_MAGIC || snap.abi_version != VI_COLDH_ABI {
		return {}, false, "magic_or_abi_mismatch"
	}
	calc := coldh_compute_body_sha(&snap)
	if calc != snap.sha256_digest {
		return {}, false, "sha256_corrupt"
	}
	// Verify immutable Mother anchor
	m := vi_make_mother()
	if vi_mother_sha256(&snap.agent.mother) != vi_mother_sha256(&m) {
		return {}, false, "mother_tampered"
	}
	return snap, true, "ok"
}

// Compute exact deterministic digest of an Agent_State + position for continuation equality
coldh_state_digest :: proc(st: ^Agent_State, cur_node: u32, tick: u32) -> [32]u8 {
	snap := ColdH_Snapshot{
		magic       = VI_COLDH_MAGIC,
		abi_version = VI_COLDH_ABI,
		cur_node    = cur_node,
		tick        = tick,
		agent       = st^,
	}
	return coldh_compute_body_sha(&snap)
}
