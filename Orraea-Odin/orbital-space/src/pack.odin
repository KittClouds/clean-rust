package orbital_space

import "core:os"
import ph "../../pharos-substrate/src"

// ORBP01 v1 serializes every field explicitly in little endian order; native struct padding
// is never part of the wire format. The prose dispatch's 64-byte header/stamp sizes conflict
// with its own field widths (header=68, stamp=68 before alignment). We use an 80-byte header
// and 72-byte stamp block, preserving every stated field, explicit bundle/sheaf counts, and
// zero reserved tails. This is a version-1 implementation extension; see README.
ORBP_HEADER_BYTES :: 80
ORBP_STAMP_BYTES  :: 72
ORBP_DIGEST_OFFSET :: 36
ORBP_STAMP_OFFSET :: ORBP_HEADER_BYTES
ORBP_PAYLOAD_OFFSET :: ORBP_HEADER_BYTES + ORBP_STAMP_BYTES

bundle_pack_bytes :: proc(bundle: ^Orbital_Bundle) -> ([]u8, Lookup_Status) {
	if bundle == nil || u64(len(bundle.anchors)) > u64(max(u32)) || u64(len(bundle.fibers)) > u64(max(u32)) ||
		u64(len(bundle.edges)) > u64(max(u32)) || u64(len(bundle.sheaves)) > u64(max(u32)) {
		return nil, .Invalid_State
	}
	buf: [dynamic]u8
	for _ in 0 ..< ORBP_HEADER_BYTES + ORBP_STAMP_BYTES do append(&buf, u8(0))
	copy_bytes(buf[:], 0, transmute([]u8)string("ORBP01\x00\x00"))
	put_u16(buf[:], 8, 1)
	put_u16(buf[:], 10, 64)
	put_u32(buf[:], 12, 0)
	put_u32(buf[:], 16, u32(len(bundle.anchors)))
	put_u32(buf[:], 20, u32(len(bundle.fibers)))
	put_u32(buf[:], 24, u32(len(bundle.edges)))
	put_u64(buf[:], 28, 0)
	put_u32(buf[:], 68, u32(len(bundle.sheaves)))
	put_u32(buf[:], 72, u32(bundle.id))
	o := ORBP_STAMP_OFFSET
	put_u64(buf[:], o+0, bundle.stamp.evidence_baseline_rev)
	put_u64(buf[:], o+8, bundle.stamp.bound_transport_rev)
	put_u64(buf[:], o+16, bundle.stamp.query_cert_rev)
	put_u64(buf[:], o+24, bundle.stamp.gauge_rev)
	copy_bytes(buf[:], o+32, bundle.stamp.dependency_digest[:])
	put_u32(buf[:], o+64, bundle.stamp.score_contract_id)
	for a in bundle.anchors {
		append_u64(&buf, u64(a.entity)); append_u32(&buf, u32(a.bundle)); append_u32(&buf, a.dim)
		for x in a.base do append_f64(&buf, x)
	}
	for f in bundle.fibers {
		append_u64(&buf, u64(f.id)); append_u64(&buf, u64(f.entity)); append_u32(&buf, u32(f.bundle))
		append_quat(&buf, f.z); append(&buf, u8(f.kind)); append_f64(&buf, f.strength)
		append_f64(&buf, f.confidence); append_u32(&buf, f.source_count)
	}
	for e in bundle.edges {
		append_u32(&buf, u32(e.src)); append_u32(&buf, u32(e.dst)); append_u32(&buf, u32(e.relation))
		append_quat(&buf, e.rotor); append_f64(&buf, e.strength); append_u32(&buf, e.evidence_count)
		append_f64(&buf, e.traversal_cost); append_u32(&buf, e.reverse_index)
	}
	for e in bundle.sheaves {
		append_u32(&buf, u32(e.src)); append_u32(&buf, u32(e.dst)); append_u32(&buf, e.dim)
		for row in 0 ..< 4 { for col in 0 ..< 4 { append_f64(&buf, e.a[row][col]) } }
		for row in 0 ..< 4 { for col in 0 ..< 4 { append_f64(&buf, e.b[row][col]) } }
	}
	// The header digest is computed with its own 32-byte field zeroed.
	digest := ph.blake3_hash(buf[:])
	copy_bytes(buf[:], ORBP_DIGEST_OFFSET, digest[:])
	return buf[:], .Present
}

bundle_write_verified :: proc(bundle: ^Orbital_Bundle, path: string) -> Lookup_Status {
	bytes, st := bundle_pack_bytes(bundle)
	if st != .Present do return st
	defer delete(bytes)
	if os.write_entire_file(path, bytes) != nil do return .Invalid_State
	return .Present
}

bundle_open_verified :: proc(data: []u8, out: ^Orbital_Bundle) -> Lookup_Status {
	if out == nil || len(data) < ORBP_PAYLOAD_OFFSET ||
		!bytes_equal(data[:8], transmute([]u8)string("ORBP01\x00\x00")) {
		return .Invalid_State
	}
	if read_u16(data, 8) != 1 || read_u16(data, 10) != 64 || read_u32(data, 12) != 0 || read_u64(data, 28) != 0 do return .Invalid_State
	ac, fc, ec, sc := read_u32(data, 16), read_u32(data, 20), read_u32(data, 24), read_u32(data, 68)
	bundle_id := read_u32(data, 72)
	// Exact size is checked before allocations or record exposure.
	expected := u64(ORBP_PAYLOAD_OFFSET) + u64(ac)*528 + u64(fc)*73 + u64(ec)*68 + u64(sc)*268
	if expected != u64(len(data)) do return .Invalid_State
	copy_data := make([]u8, len(data), context.allocator)
	defer delete(copy_data)
	copy(copy_data, data)
	stored := [32]u8{}
	copy(stored[:], copy_data[ORBP_DIGEST_OFFSET:ORBP_DIGEST_OFFSET+32])
	for i in ORBP_DIGEST_OFFSET ..< ORBP_DIGEST_OFFSET+32 do copy_data[i] = 0
	if stored != ph.blake3_hash(copy_data) do return .Invalid_State
	// Required reserved bytes in header and stamp must remain zero.
	for i in 76 ..< 80 { if data[i] != 0 do return .Invalid_State }
	for i in ORBP_STAMP_OFFSET+68 ..< ORBP_PAYLOAD_OFFSET { if data[i] != 0 do return .Invalid_State }
	stamp := Three_Cursor_Stamp{
		evidence_baseline_rev=read_u64(data, ORBP_STAMP_OFFSET),
		bound_transport_rev=read_u64(data, ORBP_STAMP_OFFSET+8),
		query_cert_rev=read_u64(data, ORBP_STAMP_OFFSET+16),
		gauge_rev=read_u64(data, ORBP_STAMP_OFFSET+24),
		score_contract_id=read_u32(data, ORBP_STAMP_OFFSET+64),
	}
	copy(stamp.dependency_digest[:], data[ORBP_STAMP_OFFSET+32:ORBP_STAMP_OFFSET+64])
	clear_bundle(out)
	out.id = Bundle_ID(bundle_id)
	out.stamp = stamp
	o := ORBP_PAYLOAD_OFFSET
	for _ in 0 ..< ac {
		entity, bundle, dim := read_u64(data,o), read_u32(data,o+8), read_u32(data,o+12); o += 16
		a := Hopf_Anchor{entity=Entity_ID(entity), bundle=Bundle_ID(bundle), dim=dim}
		for i in 0 ..< 64 { a.base[i] = read_f64(data,o); o += 8 }
		if dim == 0 || dim > 64 || bundle != u32(out.id) do return .Invalid_State
		for i in 0 ..< dim { if !is_finite_f64(a.base[i]) do return .Invalid_State }
		append(&out.anchors, a)
	}
	for _ in 0 ..< fc {
		f := Hopf_Fiber{}
		f.id = Fiber_ID(read_u64(data,o)); f.entity = Entity_ID(read_u64(data,o+8)); f.bundle = Bundle_ID(read_u32(data,o+16)); o += 20
		f.z = read_quat(data, &o); f.kind = Fiber_Kind(data[o]); o += 1
		f.strength = read_f64(data,o); f.confidence = read_f64(data,o+8); f.source_count = read_u32(data,o+16); o += 20
		if f.bundle != out.id || !quat_valid_ball(f.z) || !is_finite_f64(f.strength) || !is_finite_f64(f.confidence) || u8(f.kind) > u8(Fiber_Kind.Operational) do return .Invalid_State
		append(&out.fibers, f)
	}
	for _ in 0 ..< ec {
		e := Hopf_Fiber_Edge{}
		e.src = Node_ID(read_u32(data,o)); e.dst = Node_ID(read_u32(data,o+4)); e.relation = Relation_ID(read_u32(data,o+8)); o += 12
		e.rotor = read_quat(data, &o); e.strength = read_f64(data,o); e.evidence_count = read_u32(data,o+8)
		e.traversal_cost = read_f64(data,o+12); e.reverse_index = read_u32(data,o+20); o += 24
		if u64(e.src) >= u64(ac) || u64(e.dst) >= u64(ac) || !quat_unit_valid(e.rotor) || !is_finite_f64(e.strength) || !is_finite_f64(e.traversal_cost) do return .Invalid_State
		append(&out.edges, e)
	}
	for _ in 0 ..< sc {
		e := Sheaf_Edge{src=Node_ID(read_u32(data,o)), dst=Node_ID(read_u32(data,o+4)), dim=read_u32(data,o+8)}; o += 12
		for row in 0 ..< 4 { for col in 0 ..< 4 { e.a[row][col] = read_f64(data,o); o += 8 } }
		for row in 0 ..< 4 { for col in 0 ..< 4 { e.b[row][col] = read_f64(data,o); o += 8 } }
		if u64(e.src) >= u64(ac) || u64(e.dst) >= u64(ac) || e.dim == 0 || e.dim > 4 do return .Invalid_State
		for row in 0 ..< 4 { for col in 0 ..< 4 {
			if !is_finite_f64(e.a[row][col]) || !is_finite_f64(e.b[row][col]) do return .Invalid_State
		} }
		append(&out.sheaves, e)
	}
	return .Present
}

@(private = "file")
clear_bundle :: proc(out: ^Orbital_Bundle) {
	delete(out.anchors); delete(out.fibers); delete(out.edges); delete(out.sheaves)
	out.anchors, out.fibers, out.edges, out.sheaves = nil, nil, nil, nil
}

quat_unit_valid :: proc "contextless" (q: Quat) -> bool {
	return quat_is_finite(q) && math_abs(quat_norm_sq(q)-1) <= 1.0e-10
}

append_u32 :: proc(b: ^[dynamic]u8, x: u32) { for i in 0 ..< 4 do append(b, u8(x >> u32(8*i))) }
append_u64 :: proc(b: ^[dynamic]u8, x: u64) { for i in 0 ..< 8 do append(b, u8(x >> u32(8*i))) }
append_f64 :: proc(b: ^[dynamic]u8, x: f64) { append_u64(b, transmute(u64)x) }
append_quat :: proc(b: ^[dynamic]u8, q: Quat) { append_f64(b,q.w); append_f64(b,q.x); append_f64(b,q.y); append_f64(b,q.u) }
append_u8 :: proc(b: ^[dynamic]u8, x: u8) { append(b, x) }
append_u16 :: proc(b: ^[dynamic]u8, x: u16) { append(b,u8(x)); append(b,u8(x>>8)) }

put_u16 :: proc(b: []u8, o: int, x: u16) { b[o]=u8(x); b[o+1]=u8(x>>8) }
put_u32 :: proc(b: []u8, o: int, x: u32) { for i in 0 ..< 4 do b[o+i]=u8(x>>(u32(8*i))) }
put_u64 :: proc(b: []u8, o: int, x: u64) { for i in 0 ..< 8 do b[o+i]=u8(x>>(u32(8*i))) }
put_f64 :: proc(b: []u8, o: int, x: f64) { put_u64(b,o,transmute(u64)x) }
copy_bytes :: proc(dst: []u8, o: int, src: []u8) { copy(dst[o:o+len(src)], src) }
bytes_equal :: proc(a,b: []u8) -> bool { if len(a)!=len(b) do return false; for i in 0..<len(a) { if a[i]!=b[i] do return false }; return true }

read_u16 :: proc(b: []u8, o: int) -> u16 { return u16(b[o]) | (u16(b[o+1])<<8) }
read_u32 :: proc(b: []u8, o: int) -> u32 { x:u32=0; for i in 0..<4 do x |= u32(b[o+i])<<(u32(8*i)); return x }
read_u64 :: proc(b: []u8, o: int) -> u64 { x:u64=0; for i in 0..<8 do x |= u64(b[o+i])<<(u32(8*i)); return x }
read_f64 :: proc(b: []u8, o: int) -> f64 { return transmute(f64)read_u64(b,o) }
read_quat :: proc(b: []u8, o: ^int) -> Quat { q:=Quat{read_f64(b,o^),read_f64(b,o^+8),read_f64(b,o^+16),read_f64(b,o^+24)}; o^ += 32; return q }

