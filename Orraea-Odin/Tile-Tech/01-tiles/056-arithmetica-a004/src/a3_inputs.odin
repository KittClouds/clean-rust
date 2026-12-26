package arithmetica_a004

// ARITHMETICA-a003 · read-only inputs: a001 question-seed records and the frozen AR2-DEPENDENCY-INDEX.json

import "core:encoding/json"
import "core:fmt"
import "core:os"

// Load the flagged question-seed records of arithmetica-a001 (read only, file order a1..a6).
a3_load_hist :: proc(dir: string) -> (hist: []D_Hist, sha_hex: [6][64]u8, ok: bool) {
	out := make([dynamic]D_Hist)
	for bi in 1 ..= 6 {
		path := fmt.tprintf("%s/ar1_a%d.bin", dir, bi)
		d, e := os.read_entire_file(path, context.allocator)
		if e != nil || len(d) < 64 || (len(d) & 63) != 0 {
			if e == nil { delete(d) }
			delete(out)
			return nil, sha_hex, false
		}
		sha_hex[bi - 1] = a3_hex32(a3_sha256_bytes(d))
		n := len(d) >> 6
		for r in 0 ..< n {
			off := r << 6
			flags := u16(d[off + 6]) | (u16(d[off + 7]) << 8)
			if (flags & 8) == 0 { continue }
			append(&out, D_Hist{
				block = d[off + 0], world = d[off + 1], policy = d[off + 2], aux = d[off + 3],
				status = d[off + 4], verdict = d[off + 5], flags = flags,
				seed_id = a3_get_u32(d, off + 8),
				ma = a3_get_i32(d, off + 20), mb = a3_get_i32(d, off + 24), mc = a3_get_i32(d, off + 28),
				md = a3_get_i32(d, off + 32), me = a3_get_i32(d, off + 36),
				cap_dig = a3_get_u64(d, off + 40),
			})
		}
		delete(d)
	}
	return out[:], sha_hex, true
}

// Ingest the frozen dependency index: (block, world, policy) -> tag bitmask. Counts are kept for audit.
a3_load_index :: proc(path: string) -> (entries: []D_IndexEntry, total: u32, sha_hex: [64]u8, ok: bool) {
	raw, e := os.read_entire_file(path, context.allocator)
	if e != nil { return nil, 0, sha_hex, false }
	defer delete(raw)
	sha_hex = a3_hex32(a3_sha256_bytes(raw))
	val, perr := json.parse(raw, parse_integers = true)
	if perr != .None { return nil, 0, sha_hex, false }
	defer json.destroy_value(val)
	obj, is_obj := val.(json.Object)
	if !is_obj { return nil, 0, sha_hex, false }
	groups, g_ok := obj["groups"].(json.Array)
	if !g_ok { return nil, 0, sha_hex, false }
	out := make([dynamic]D_IndexEntry)
	for gv in groups {
		g, go_ := gv.(json.Object)
		if !go_ { continue }
		bname, _ := g["block"].(json.String)
		wv, _ := g["world_id"].(json.Integer)
		pv, _ := g["policy_id"].(json.Integer)
		cv, _ := g["count"].(json.Integer)
		tags, _ := g["dep_tags"].(json.Array)
		mask: u8 = 0
		for tv in tags {
			ts, _ := tv.(json.String)
			switch ts {
			case "missing_operator":    mask |= TAG_OPERATOR
			case "missing_clock":       mask |= TAG_CLOCK
			case "missing_obs":         mask |= TAG_OBS
			case "missing_distinction": mask |= TAG_DISTINCTION
			case "missing_aperture":    mask |= TAG_APERTURE
			}
		}
		blk: u8 = 255
		switch bname {
		case "a1": blk = 0
		case "a2": blk = 1
		case "a3": blk = 2
		case "a4": blk = 3
		case "a5": blk = 4
		case "a6": blk = 5
		}
		append(&out, D_IndexEntry{block = blk, world = u8(wv), policy = u8(pv), mask = mask, count = u32(cv)})
		total += u32(cv)
	}
	return out[:], total, sha_hex, true
}
