package pantheon_gw_polymer

import "core:mem"
import "core:os"

gwp_verify_chain_bytes :: proc "contextless" (data: []u8) -> (ok: bool, root: u64, count: int) {
	if len(data) < 64 || (len(data) & 63) != 0 {
		return false, 0, 0
	}
	count = len(data) >> 6
	prev: u64 = 0
	for i in 0 ..< count {
		rec: Gw_Poly_Receipt_64
		mem.copy(&rec, &data[i * 64], 64)
		if rec.tick_u64 != u64(i + 1) { return false, prev, i }
		if gwp_receipt_root(prev, &rec) != rec.origin_root { return false, prev, i }
		prev = rec.origin_root
	}
	return true, prev, count
}

gwp_verify_chain_file :: proc(path: string) -> (ok: bool, root: u64, count: int) {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil { return false, 0, 0 }
	defer delete(data)
	return gwp_verify_chain_bytes(data)
}
