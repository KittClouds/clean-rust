package ch_vs_holo

import "core:os"
import "core:testing"
import mn   "../../mnemosyne-bc01/src"
import hl   "../../holo/src"

@(test)
test_ch_receipt_and_pack_roundtrip :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(ColdH_vs_Holo_Receipt_64), 64)
	testing.expect_value(t, align_of(ColdH_vs_Holo_Receipt_64), 64)
	rng := hl.holo_rng_seed(0xA11CE)
	k := hl.holo_rng_vec(&rng)
	v := hl.holo_rng_vec(&rng)
	// Set all-ones exponent bytes in both key and val to prove NaN guard never trips!
	k[0] = 0xFFFF_FFFF_FFFF_FFFF
	v[15] = 0x7FF8_0000_0000_0001
	rec: mn.A006_V2_Record
	ch_pack_pair_record(&rec, 0, 7, k, v)
	buf: [600]u8
	n, st := mn.a006_v2_encode_record(&rec, buf[:])
	testing.expect_value(t, st, mn.A006_V2_Wire_Status.Ok)
	testing.expect_value(t, n, CH_REC_WIRE_BYTES)
	dec, dn, dst := mn.a006_v2_decode_record(buf[:n])
	testing.expect_value(t, dst, mn.A006_V2_Wire_Status.Ok)
	testing.expect_value(t, dn, CH_REC_WIRE_BYTES)
	rk, rv, ok := ch_unpack_pair_record(&dec)
	testing.expect(t, ok, "roundtrip unpack ok")
	testing.expect(t, hl.holo_vec_eq(k, rk), "key exact")
	testing.expect(t, hl.holo_vec_eq(v, rv), "val exact")
}

@(test)
test_ch_cold_tamper_and_zero_reopen_scan :: proc(t: ^testing.T) {
	dir := "C:\\orraea-odin-target\\cold-h-vs-holo-a001\\unit_tmp"
	if os.exists(dir) { _ = os.remove_all(dir) }
	defer { if os.exists(dir) { _ = os.remove_all(dir) } }

	rng := hl.holo_rng_seed(0xB0B)
	recs: [4]mn.A006_V2_Record
	k0: hl.Holo_Vec; v0: hl.Holo_Vec
	for i in 0 ..< 4 {
		k := hl.holo_rng_vec(&rng); v := hl.holo_rng_vec(&rng)
		if i == 0 { k0 = k; v0 = v }
		ch_pack_pair_record(&recs[i], u64(i), u16(i), k, v)
	}
	cst := ch_cold_write_records(dir, recs[:])
	testing.expect(t, cst.ok, "cold write ok")

	r: mn.A007_Paged_Reader
	testing.expect_value(t, mn.a007_paged_open(&r, dir, 4, .Buffered_OS_Cached, context.allocator), mn.A007_Paged_Error.None)
	testing.expect_value(t, r.telemetry.reopen_payload_bytes, u64(0))
	testing.expect_value(t, r.telemetry.reopen_payload_sha_checks, u64(0))
	sc: [4]mn.A006_V2_Record
	f, rv, _, _, _, e := ch_cold_query(&r, 0, k0, true, 1024, sc[:])
	testing.expect(t, e == .None && f && hl.holo_vec_eq(rv, v0), "cold exact query")
	mn.a007_paged_close(&r)

	// Flip 1 bit in payload -> reader MUST refuse chunk!
	bp := "C:\\orraea-odin-target\\cold-h-vs-holo-a001\\unit_tmp\\gen_0000.cold_H.bin"
	bytes, rerr := os.read_entire_file(bp, context.allocator)
	testing.expect_value(t, rerr, nil)
	defer delete(bytes)
	bytes[144 + 160 + 64 + 32] ~= 0x01
	testing.expect_value(t, os.write_entire_file(bp, bytes), nil)
	rt: mn.A007_Paged_Reader
	testing.expect_value(t, mn.a007_paged_open(&rt, dir, 0, .Buffered_OS_Cached, context.allocator), mn.A007_Paged_Error.None)
	_, cerr := mn.a007_paged_read_chunk(&rt, 0, 0)
	testing.expect(t, cerr != .None, "flipped payload bit must be refused")
	mn.a007_paged_close(&rt)
}
